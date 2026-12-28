// Çalıştırma: node --test supabase/tests/publishers.test.mjs (ağa çıkmaz)
import assert from 'node:assert/strict';
import test from 'node:test';
import { advance, CHUNK, metaError, PublishError, refreshToken } from '../functions/publish/publishers.ts';
import { maintain, runQueue } from '../functions/publish/worker.ts';

const image = n => ({ url: `https://m.test/${n}.jpg`, kind: 'image', bytes: 100 });
const video = (bytes = 100) => ({ url: 'https://m.test/v.mp4', kind: 'video', bytes });
const job = (platform, media = [], extra = {}) => ({
  platform, externalId: 'u1', token: 'gizli', kind: 'feed', caption: 'Merhaba', title: 'Başlık', privacy: 'public', madeForKids: false, media, ...extra,
});

/** İstekleri kaydeder; `answer(istek)` yanıtı üretir. Fırlatırsa ağ hatası olur. */
function harness(answer) {
  const calls = [], saves = [];
  const fetch = async (url, init = {}) => {
    const u = new URL(url);
    const body = init.body instanceof URLSearchParams ? Object.fromEntries(init.body) : init.body;
    const call = { method: init.method ?? 'GET', host: u.host, path: u.pathname, query: Object.fromEntries(u.searchParams), body, headers: init.headers ?? {} };
    calls.push(call);
    const r = await answer(call, calls.length);
    return r instanceof Response ? r : new Response(JSON.stringify(r));
  };
  return { calls, saves, ctx: { fetch, timeLeft: () => 100_000, save: async p => { saves.push(structuredClone(p)); } } };
}
const posts = (h, end) => h.calls.filter(c => c.method === 'POST' && c.path.endsWith(end));
const fail = (status, error) => new Response(JSON.stringify({ error }), { status });

test('instagram tek görsel: kapsayıcı, bekleme, yayın, bağlantı', async () => {
  let ready = false;
  const h = harness(c => c.path.endsWith('/media') ? { id: 'k1' } : c.path.endsWith('/media_publish') ? { id: 'ig9' }
    : c.query.fields === 'permalink' ? { permalink: 'https://instagram.com/p/x' } : { status_code: ready ? 'FINISHED' : 'IN_PROGRESS' });
  const p = {};
  assert.deepEqual(await advance(job('instagram', [image(1)]), p, h.ctx), { wait: 10 });
  ready = true;
  assert.deepEqual(await advance(job('instagram', [image(1)]), p, h.ctx), { done: { remoteId: 'ig9', permalink: 'https://instagram.com/p/x' } });
  assert.equal(posts(h, '/media').length, 1, 'kapsayıcı bir kez oluşturulur');
  assert.deepEqual(posts(h, '/media')[0].body, { image_url: 'https://m.test/1.jpg', caption: 'Merhaba', access_token: 'gizli' });
});

test('instagram video Reels olur, hikâyede metin gitmez', async () => {
  const h = harness(c => c.path.endsWith('/media') ? { id: 'k' } : { status_code: 'IN_PROGRESS' });
  await advance(job('instagram', [video()]), {}, h.ctx);
  await advance(job('instagram', [image(1)], { kind: 'story' }), {}, h.ctx);
  const [reel, story] = posts(h, '/media').map(c => c.body);
  assert.equal(reel.media_type, 'REELS');
  assert.equal(story.media_type, 'STORIES');
  assert.equal(story.caption, undefined);
});

test('kaydırmalı gönderi yarıda kalırsa öğeleri yeniden oluşturmaz', async () => {
  let n = 0, broken = true;
  const h = harness(c => {
    if (c.path.endsWith('/media')) {
      if (c.body.media_type === 'CAROUSEL') return { id: 'ana' };
      if (broken && n === 1) throw new TypeError('koptu');
      return { id: `o${++n}` };
    }
    if (c.path.endsWith('/media_publish')) return { id: 'ig' };
    return { status_code: 'FINISHED' };
  });
  const p = {}, j = job('instagram', [image(1), video(), image(3)]);
  await assert.rejects(advance(j, p, h.ctx), e => e.code === 'network' && e.retry);
  broken = false;
  assert.equal((await advance(j, p, h.ctx)).done.remoteId, 'ig');
  assert.deepEqual(p.items, ['o1', 'o2', 'o3']);
  assert.equal(posts(h, '/media').at(-1).body.children, 'o1,o2,o3');
  assert.equal(posts(h, '/media')[1].body.media_type, 'VIDEO');
});

test('yayın yanıtı kaybolursa instagram iki kez yayınlamaz', async () => {
  let published = false;
  const h = harness(c => {
    if (c.path.endsWith('/media_publish')) { published = true; throw new TypeError('koptu'); }
    if (c.path.endsWith('/media')) return { id: 'k1' };
    return { status_code: published ? 'PUBLISHED' : 'FINISHED' };
  });
  const p = {}, j = job('instagram', [image(1)]);
  await assert.rejects(advance(j, p, h.ctx), e => e.ambiguous);
  assert.equal(h.saves.at(-1).phase, 'sent', 'istekten önce kaydedilir');
  assert.deepEqual(await advance(j, p, h.ctx), { done: { remoteId: 'k1', permalink: '' } });
  assert.equal(posts(h, '/media_publish').length, 1);
});

test('platform açıkça reddederse yayın denenmemiş sayılır', async () => {
  const h = harness(c => c.path.endsWith('/threads_publish') ? fail(400, { code: 100, message: 'olmaz' })
    : c.path.endsWith('/threads') ? { id: 't1' } : { status: 'FINISHED' });
  const p = {};
  await assert.rejects(advance(job('threads'), p, h.ctx), e => e.code === 'rejected' && e.message === 'olmaz' && !e.retry);
  assert.equal(p.phase, undefined);
  assert.equal(posts(h, '/threads')[0].body.media_type, 'TEXT');
});

test('platform medyayı işleyemezse nedeni döner; süresi dolan kapsayıcı yenilenir', async () => {
  let state = { status: 'ERROR', error_message: 'INVALID_DURATION' };
  const h = harness(c => c.method === 'POST' ? { id: 't1' } : state);
  await assert.rejects(advance(job('threads', [video()]), {}, h.ctx), e => e.code === 'media_rejected' && e.message === 'INVALID_DURATION');
  state = { status: 'EXPIRED' };
  const p = { creation: 'eski' };
  assert.deepEqual(await advance(job('threads', [video()]), p, h.ctx), { wait: 5 });
  assert.equal(p.creation, undefined);
});

test('facebook: metin ve bağlantı, tek görsel, çok görsel', async () => {
  let n = 0;
  const h = harness(c => c.method === 'GET' ? { permalink_url: '/p/1' } : c.path.endsWith('/photos') ? { id: `f${++n}`, post_id: 'u1_5' } : { id: 'u1_9' });
  const r = await advance(job('facebook', [], { caption: 'Bak https://ornek.com/a yeni' }), {}, h.ctx);
  assert.deepEqual(r, { done: { remoteId: 'u1_9', permalink: 'https://www.facebook.com/p/1' } });
  assert.equal(posts(h, '/feed')[0].body.link, 'https://ornek.com/a');
  assert.equal((await advance(job('facebook', [image(1)]), {}, h.ctx)).done.remoteId, 'u1_5');
  await advance(job('facebook', [image(1), image(2)]), {}, h.ctx);
  const last = posts(h, '/feed').at(-1).body;
  assert.deepEqual([last['attached_media[0]'], last['attached_media[1]']], ['{"media_fbid":"f2"}', '{"media_fbid":"f3"}']);
  assert.equal(posts(h, '/photos').at(-1).body.published, 'false');
});

test('facebook sonucu belirsizse yeniden göndermez', async () => {
  const h = harness(() => { throw new TypeError('koptu'); });
  const p = {};
  await assert.rejects(advance(job('facebook'), p, h.ctx), e => e.code === 'result_unknown' && !e.retry);
  await assert.rejects(advance(job('facebook'), p, h.ctx), e => e.code === 'result_unknown');
  assert.equal(h.calls.length, 1);
});

test('facebook reels üç adımda yayınlanır', async () => {
  const h = harness(c => c.host === 'rupload.facebook.com' ? { success: true }
    : c.method === 'GET' ? { permalink_url: '/reel/7' } : c.body.upload_phase === 'start' ? { video_id: 7 } : { success: true });
  const r = await advance(job('facebook', [video()], { kind: 'reels' }), {}, h.ctx);
  assert.deepEqual(r, { done: { remoteId: '7', permalink: 'https://www.facebook.com/reel/7' } });
  assert.equal(h.calls[1].headers.file_url, 'https://m.test/v.mp4');
  assert.equal(h.calls[2].body.video_state, 'PUBLISHED');
});

/** YouTube yükleme oturumunu taklit eder. */
function youtubeServer(size, { dropLastReply = false } = {}) {
  let received = 0, complete = false;
  return harness(c => {
    if (c.host === 'm.test') {
      const [, a, b] = c.headers.Range.match(/bytes=(\d+)-(\d+)/).map(Number);
      return new Response(new Uint8Array(b - a + 1), { status: 206 });
    }
    if (c.method === 'POST') return new Response('', { headers: { Location: 'https://up.test/s' } });
    if (!c.headers['Content-Range'].startsWith('bytes */')) {
      const [, a, b] = c.headers['Content-Range'].match(/bytes (\d+)-(\d+)/).map(Number);
      assert.equal(a, received, 'parçalar sırayla gider');
      assert.equal(c.body.length, b - a + 1);
      received = b + 1;
      if (received === size) { complete = true; if (dropLastReply) throw new TypeError('koptu'); }
    }
    return complete ? { id: 'yt1' } : new Response(null, { status: 308, headers: received ? { Range: `bytes=0-${received - 1}` } : {} });
  });
}

test('youtube videoyu parça parça yükler ve süre bitince kaldığı yerden sürer', async () => {
  const size = CHUNK * 2 + 10, h = youtubeServer(size), p = {}, j = job('youtube', [video(size)], { privacy: 'unlisted' });
  let left = 100_000;
  h.ctx.timeLeft = () => (left -= 50_000);
  assert.deepEqual(await advance(j, p, h.ctx), { wait: 1 });
  h.ctx.timeLeft = () => 100_000;
  assert.deepEqual(await advance(j, p, h.ctx), { done: { remoteId: 'yt1', permalink: 'https://www.youtube.com/watch?v=yt1' } });
  const start = h.calls.filter(c => c.method === 'POST');
  assert.equal(start.length, 1);
  assert.deepEqual(JSON.parse(start[0].body).status, { privacyStatus: 'unlisted', selfDeclaredMadeForKids: false });
});

test('youtube son yanıt kaybolursa videoyu ikinci kez yüklemez', async () => {
  const h = youtubeServer(50, { dropLastReply: true }), p = {}, j = job('youtube', [video(50)]);
  await assert.rejects(advance(j, p, h.ctx), e => e.ambiguous && e.retry);
  assert.equal((await advance(j, p, h.ctx)).done.remoteId, 'yt1');
  assert.equal(h.calls.filter(c => c.method === 'POST').length, 1);
});

test('platforma uymayan içerik istek atılmadan reddedilir', async () => {
  const h = harness(() => assert.fail('istek atılmamalı'));
  const code = async (...a) => { try { await advance(job(...a), {}, h.ctx); } catch (e) { return e.code; } };
  assert.equal(await code('instagram'), 'media_required');
  assert.equal(await code('youtube', [image(1)]), 'video_required');
  assert.equal(await code('facebook', [image(1), video()]), 'mixed_media_unsupported');
  assert.equal(await code('threads', [image(1)], { kind: 'story' }), 'kind_unsupported');
  assert.equal(await code('facebook', [], { caption: ' ' }), 'empty_post');
});

test('hata kodları doğru sınıflanır', () => {
  const c = (status, error) => { const e = metaError(status, error); return [e.code, e.retry, e.ambiguous]; };
  assert.deepEqual(c(400, { code: 190 }), ['reconnect', false, false]);
  assert.deepEqual(c(400, { code: 4 }), ['rate_limited', true, false]);
  assert.deepEqual(c(400, { code: 9, error_subcode: 2207042 }), ['daily_limit', false, false]);
  assert.deepEqual(c(403, { code: 200 }), ['permission', false, false]);
  assert.deepEqual(c(500, undefined), ['platform_busy', true, true]);
});

test('anahtar yenileme: iptal edilmiş izin yeniden bağlama ister', async () => {
  const env = () => 'x';
  await assert.rejects(refreshToken('youtube', 'r', env, async () => new Response('{"error":"invalid_grant"}', { status: 400 })), e => e.reconnect);
  const t = await refreshToken('threads', 'eski', env, async url => {
    assert.match(String(url), /grant_type=th_refresh_token/);
    return new Response('{"access_token":"yeni","expires_in":100}');
  });
  assert.equal(t.accessToken, 'yeni');
});

// MARK: İşçi

const START = Date.parse('2026-12-28T10:00:00Z');
function world(target, answer) {
  let clock = START, claimed = false;
  const settled = [], other = [];
  const h = harness(answer);
  const deps = {
    fetch: h.ctx.fetch, env: () => 'x', now: () => clock, sleep: async ms => { clock += ms; },
    sign: async paths => paths.map(p => `https://m.test/${p}`),
    rpc: async (name, args) => {
      if (name === 'claim_publish_targets') { if (claimed) return []; claimed = true; return [target]; }
      if (name === 'settle_publish_target') { settled.push(args); return true; }
      if (name === 'save_publish_progress') return target.lockLost !== true;
      other.push([name, args]);
      return null;
    },
  };
  return { deps, settled, other, calls: h.calls };
}
const target = extra => ({
  id: 't', lock_id: 'l', attempts: 0, started_at: new Date(START).toISOString(), progress: null, caption: 'Merhaba', account_id: 'a',
  platform: 'threads', external_id: 'u1', kind: 'feed', title: '', privacy: 'public', made_for_kids: false,
  expires_at: null, access_token: 'gizli', refresh_token: null, media: [], ...extra,
});

test('işçi platform işlerken bekler ve aynı çalışmada yayınlar', async () => {
  let polls = 0;
  const w = world(target(), c => c.path.endsWith('_publish') ? { id: '9' } : c.method === 'POST' ? { id: 'k' }
    : c.query.fields === 'permalink' ? { permalink: 'https://threads.com/x' } : { status: ++polls < 3 ? 'IN_PROGRESS' : 'FINISHED' });
  assert.equal(await runQueue(w.deps, 110_000), 1);
  assert.deepEqual(w.settled.map(s => [s.p_status, s.p_permalink]), [['published', 'https://threads.com/x']]);
});

test('işlenme uzarsa hedef bırakılır, bir saatte bitmezse başarısız olur', async () => {
  const busy = c => c.method === 'POST' ? { id: 'k' } : { status: 'IN_PROGRESS' };
  const w = world(target(), busy);
  await runQueue(w.deps, 110_000);
  assert.deepEqual([w.settled[0].p_status, w.settled[0].p_progress.creation], ['publishing', 'k']);
  const old = world(target({ started_at: new Date(START - 2 * 3_600_000).toISOString() }), busy);
  await runQueue(old.deps, 110_000);
  assert.deepEqual([old.settled[0].p_status, old.settled[0].p_error_code], ['failed', 'processing_timeout']);
});

test('geçici hata yeniden denenir; istek gitmiş olabilirse iptal edilemez durumda kalır', async () => {
  const early = world(target(), () => { throw new TypeError('koptu'); });
  await runQueue(early.deps, 110_000);
  assert.deepEqual([early.settled[0].p_status, early.settled[0].p_attempts, early.settled[0].p_retry_in], ['queued', 1, 60]);
  const late = answer => world(target({ attempts: answer }), c => {
    if (c.path.endsWith('_publish')) throw new TypeError('koptu');
    return c.method === 'POST' ? { id: 'k' } : { status: 'FINISHED' };
  });
  const sent = late(0), last = late(5);
  await runQueue(sent.deps, 110_000);
  assert.equal(sent.settled[0].p_status, 'publishing');
  await runQueue(last.deps, 110_000);
  assert.deepEqual([last.settled[0].p_status, last.settled[0].p_error_code], ['failed', 'result_unknown']);
});

test('geçersiz anahtar hesabı yeniden bağlanmalı diye işaretler', async () => {
  const w = world(target(), () => fail(400, { code: 190, message: 'expired' }));
  await runQueue(w.deps, 110_000);
  assert.deepEqual(w.other.map(o => o[0]), ['mark_account_needs_reconnect']);
  assert.deepEqual([w.settled[0].p_status, w.settled[0].p_error_code], ['failed', 'reconnect']);
});

test('youtube anahtarı yayından önce yenilenir ve saklanır', async () => {
  const yt = youtubeServer(50);
  const w = world(target({ platform: 'youtube', title: 'B', refresh_token: 'r', expires_at: new Date(START).toISOString(),
    media: [{ path: 'v.mp4', kind: 'video', bytes: 50 }] }), c => c);
  w.deps.fetch = async (url, init) => String(url).includes('oauth2') ? new Response('{"access_token":"taze","expires_in":3600}') : yt.ctx.fetch(url, init);
  await runQueue(w.deps, 110_000);
  assert.equal(w.other[0][1].p_access, 'taze');
  assert.equal(w.settled[0].p_status, 'published');
  assert.equal(yt.calls[0].headers.Authorization, 'Bearer taze');
});

test('kilidini yitiren işçi yayınlamaz ve sonuç yazmaz', async () => {
  const w = world(target({ lockLost: true }), c => c.method === 'POST' ? { id: 'k' } : { status: 'FINISHED' });
  await runQueue(w.deps, 110_000);
  assert.equal(w.settled.length, 0);
  assert.equal(w.calls.filter(c => c.path.endsWith('_publish')).length, 0);
});

test('bakım: bir anahtarın hatası diğerlerini durdurmaz, dosyalar işaretlenip silinir', async () => {
  const log = [], removed = [];
  const r = await maintain({
    env: () => 'x', fetch: async url => String(url).includes('bozuk') ? fail(400, { code: 190 }) : new Response('{"access_token":"n","expires_in":9}'),
    rpc: async (name, args) => {
      log.push(name);
      if (name === 'tokens_to_refresh') return [{ account_id: 1, platform: 'instagram', access_token: 'bozuk' }, { account_id: 2, platform: 'threads', access_token: 'iyi' }];
      if (name === 'media_to_delete') return ['u/1.jpg'];
    },
  }, async p => { log.push('remove'); removed.push(...p); });
  assert.deepEqual(r, { refreshed: 1, deleted: 1 });
  assert.deepEqual(log.slice(-2), ['mark_media_deleted', 'remove']);
  assert.deepEqual(removed, ['u/1.jpg']);
});

test('PublishError iletisinde anahtar bulunmaz', async () => {
  const h = harness(() => { throw new TypeError('https://graph.test/?access_token=gizli'); });
  await assert.rejects(advance(job('threads'), {}, h.ctx), e => e instanceof PublishError && !e.message.includes('gizli'));
});
