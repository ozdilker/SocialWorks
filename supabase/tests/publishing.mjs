// Yayın kuyruğu ve abonelik fonksiyonlarının testleri.
// Çalıştırma: node supabase/tests/publishing.mjs (PGlite gerekir, bkz. db.mjs)
import assert from 'node:assert/strict';
import { as, db, done, id, one, test } from './db.mjs';

const [ana, bora] = [id(1), id(2)];
const [kahve, spor, ig, fb, sporIG] = [id(10), id(11), id(20), id(21), id(22)];
await db.query('insert into auth.users values ($1), ($2)', [ana, bora]);
await db.query(`insert into public.subscriptions (user_id, product_id, original_transaction_id, status)
  values ($1, 'com.ilkerozdemir.socialworks.creator.monthly', 't1', 'active')`, [ana]);
await db.query(`insert into public.clients (id, user_id, name) values ($1,$3,'Kahve'), ($2,$3,'Spor')`, [kahve, spor, ana]);
await db.query(`insert into public.social_accounts (id, user_id, client_id, platform, external_id) values
  ($1,$4,$5,'instagram','ig'), ($2,$4,$5,'facebook','fb'), ($3,$4,$6,'instagram','ig2')`, [ig, fb, sporIG, ana, kahve, spor]);
for (const [account, key] of [[ig, 'ig-anahtar'], [fb, 'fb-anahtar']]) {
  await db.query(`insert into public.account_tokens (account_id, access_secret_id, expires_at, updated_at)
    values ($1, vault.create_secret($2), now() + interval '5 days', now() - interval '2 days')`, [account, key]);
}
await db.query(`insert into storage.objects (bucket_id, name, metadata) values
  ('media', $1 || '/a.jpg', '{"size": 10}'), ('media', $1 || '/a-ig.jpg', '{"size": 11}'), ('media', $1 || '/b.jpg', '{"size": 12}'),
  ('media', $2 || '/x.jpg', '{"size": 1}')`, [ana, bora]);

const media = [{ path: `${ana}/a.jpg`, kind: 'image', position: 0 }, { path: `${ana}/a-ig.jpg`, kind: 'image', position: 0, platform: 'instagram' },
  { path: `${ana}/b.jpg`, kind: 'image', position: 1 }];
const enqueue = (post, { user = ana, client = kahve, at = null, files = [], targets = [{ account_id: ig, caption: 'ig metni' }, { account_id: fb, caption: 'fb' }] } = {}) =>
  one(`select public.enqueue_post($1,$2,$3,'feed','','public',false,$4,$5,$6) id`, [user, client, post, at, JSON.stringify(files), JSON.stringify(targets)]);
const claim = async (limit = 10) => (await one('select public.claim_publish_targets($1, 240) r', [limit])).r;
const settle = async (t, status, { retry = 0, code = null, link = null } = {}) =>
  (await one('select public.settle_publish_target($1,$2,$3,$4,1,$5,$6,null,null,$7) r', [t.id, t.lock_id, status, '{"creation":"k"}', retry, code, link])).r;
const statuses = async post => (await db.query(`select t.status, t.error_code from public.post_targets t join public.posts p on p.id = t.post_id
  where p.local_post_id = $1 order by t.status`, [post])).rows.map(r => r.error_code ? `${r.status}:${r.error_code}` : r.status);
const call = (name, post, user = ana) => db.query(`select public.${name}($1,$2)`, [user, post]);
const in1h = () => new Date(Date.now() + 3_600_000).toISOString();

await test('geçersiz istekler kuyruğa girmez', async () => {
  await assert.rejects(enqueue(id(30), { user: bora }), /client_not_found/);
  await assert.rejects(enqueue(id(30), { targets: [] }), /no_targets/);
  await assert.rejects(enqueue(id(30), { targets: [{ account_id: sporIG, caption: '' }] }), /account_not_found/);
  await assert.rejects(enqueue(id(30), { files: [{ path: `${bora}/x.jpg`, kind: 'image', position: 0 }] }), /media_missing/);
  await assert.rejects(enqueue(id(30), { files: [{ path: `${ana}/yok.jpg`, kind: 'image', position: 0 }] }), /media_missing/);
  assert.equal((await one('select count(*)::int n from public.posts')).n, 0);
});
await test('hemen paylaşılan gönderi anahtarı ve platforma uygun dosyalarıyla alınır', async () => {
  await enqueue(id(31), { files: media });
  const got = Object.fromEntries((await claim()).map(t => [t.platform, t]));
  assert.deepEqual(got.instagram.media.map(m => [m.path.split('/')[1], m.bytes]), [['a-ig.jpg', 11], ['b.jpg', 12]]);
  assert.deepEqual(got.facebook.media.map(m => m.path.split('/')[1]), ['a.jpg', 'b.jpg']);
  assert.deepEqual([got.instagram.access_token, got.instagram.caption, got.instagram.external_id], ['ig-anahtar', 'ig metni', 'ig']);
  assert.deepEqual(await claim(), [], 'kilitli hedef ikinci işçiye verilmez');
  await assert.rejects(call('cancel_post', id(31)), /already_publishing/);
  await assert.rejects(call('forget_post', id(31)), /already_publishing/);

  assert.equal(await settle({ ...got.instagram, lock_id: id(99) }, 'published'), false, 'yabancı kilit yazamaz');
  assert.equal(await settle(got.instagram, 'published', { link: 'https://x' }), true);
  assert.equal(await settle(got.instagram, 'failed'), false, 'sonuç iki kez yazılmaz');
  assert.equal(await settle(got.facebook, 'publishing', { retry: 60 }), true);
  assert.deepEqual(await claim(), [], 'beklemesi dolmadan alınmaz');
  await db.query(`update public.post_targets set next_attempt_at = now() where id = $1`, [got.facebook.id]);
  const [again] = await claim();
  assert.deepEqual([again.id, again.attempts, again.progress], [got.facebook.id, 1, { creation: 'k' }]);
  await settle(again, 'failed', { code: 'rejected' });
  assert.deepEqual(await statuses(id(31)), ['failed:rejected', 'published']);
});
await test('yeniden deneme yalnızca başarısız hedefi yayınlar', async () => {
  await call('retry_post', id(31));
  const claimed = await claim();
  assert.deepEqual(claimed.map(t => [t.platform, t.attempts, t.progress]), [['facebook', 0, null]]);
  await settle(claimed[0], 'published');
  await assert.rejects(call('retry_post', id(31), bora), /post_not_found/);
});
await test('kilidi dolan hedef yeniden alınır ve eski işçi yazamaz', async () => {
  await enqueue(id(32), { targets: [{ account_id: ig, caption: '' }] });
  const [first] = await claim();
  await db.exec(`update public.post_targets set locked_until = now() - interval '1 second' where lock_id is not null`);
  const [second] = await claim();
  assert.equal(second.id, first.id);
  assert.equal((await one('select public.save_publish_progress($1,$2,$3) r', [first.id, first.lock_id, '{}'])).r, false);
  assert.equal((await one('select public.save_publish_progress($1,$2,$3) r', [second.id, second.lock_id, '{}'])).r, true);
  assert.equal(await settle(second, 'published'), true);
});
await test('zamanlanan gönderi vaktinden önce alınmaz, değiştirilir ve iptal edilir', async () => {
  await enqueue(id(33), { at: in1h() });
  assert.deepEqual(await claim(), []);
  await enqueue(id(33), { at: in1h(), targets: [{ account_id: fb, caption: 'yeni' }] });
  assert.equal((await one('select count(*)::int n from public.post_targets t join public.posts p on p.id = t.post_id where p.local_post_id = $1', [id(33)])).n, 1);
  await call('cancel_post', id(33), bora);
  assert.equal((await statuses(id(33))).length, 1, 'başkası iptal edemez');
  await call('cancel_post', id(33));
  assert.equal((await statuses(id(33))).length, 0);
});
const due = (post, ago) => db.query(`update public.post_targets set next_attempt_at = now() - $2::interval
  where post_id = (select id from public.posts where local_post_id = $1)`, [post, ago]);
await test('çok geciken, arşivlenen ve aboneliksiz gönderi yayınlanmaz', async () => {
  const single = { at: in1h(), targets: [{ account_id: ig, caption: '' }] };
  await enqueue(id(34), single); await due(id(34), '25 hours');
  assert.deepEqual(await claim(), []);
  assert.deepEqual(await statuses(id(34)), ['failed:missed']);
  await enqueue(id(35), single); await due(id(35), '1 minute');
  await db.query('update public.clients set archived_at = now() where id = $1', [kahve]);
  assert.deepEqual(await claim(), []);
  assert.deepEqual(await statuses(id(35)), ['failed:client_archived']);
  await db.query('update public.clients set archived_at = null where id = $1', [kahve]);
  await enqueue(id(36), single); await due(id(36), '1 minute');
  await db.exec(`update public.subscriptions set expires_at = now() - interval '2 days'`);
  assert.deepEqual(await claim(), []);
  assert.deepEqual(await statuses(id(36)), ['failed:subscription_required']);
  await assert.rejects(enqueue(id(37)), /subscription_required/);
  await assert.rejects(call('retry_post', id(36)), /subscription_required/);
  await assert.rejects(as(ana, () => db.query(`select public.create_client('Yeni')`)), /subscription_required/);
  await db.exec(`update public.subscriptions set expires_at = now() + interval '30 days'`);
  await call('forget_post', id(36));
  assert.equal((await statuses(id(36))).length, 0);
});
await test('zamanlayıcı yalnızca iş varken ve adres girilmişse istek atar', async () => {
  const jobs = Object.fromEntries((await db.query('select name, command from cron.job')).rows.map(r => [r.name, r.command]));
  const sent = async () => (await db.query('select * from net.requests')).rows;
  await enqueue(id(38), { targets: [{ account_id: ig, caption: '' }] });
  await db.exec(jobs['publish-due']);
  assert.equal((await sent()).length, 0, 'adres yok');
  await db.exec(`select vault.create_secret('https://proje.test', 'project_url')`);
  await db.exec(jobs['publish-due']);
  const [request] = await sent();
  assert.equal(request.url, 'https://proje.test/functions/v1/publish/run');
  assert.equal((await one('select public.is_cron_secret($1) r', [request.headers['x-cron-secret']])).r, true);
  assert.equal((await one(`select public.is_cron_secret('yanlış') r`)).r, false);
  await settle((await claim())[0], 'published');
  await db.exec(jobs['publish-due']);
  assert.equal((await sent()).length, 1, 'kuyruk boş');
  await db.exec(jobs['cron-log-cleanup']);
});
await test('anahtar yenileme eskisini siler; yalnızca Instagram ve Threads yenilenir', async () => {
  const list = async () => (await one('select public.tokens_to_refresh(10) r')).r;
  assert.deepEqual((await list()).map(t => [t.platform, t.access_token]), [['instagram', 'ig-anahtar']]);
  await db.query(`select public.update_account_token($1,'yeni',null,now() + interval '60 days')`, [ig]);
  assert.deepEqual(await list(), []);
  assert.deepEqual((await db.query('select secret from vault.secrets where name is null order by 1')).rows.map(r => r.secret), ['fb-anahtar', 'yeni']);
  await db.query('select public.mark_account_needs_reconnect($1)', [ig]);
  assert.equal((await one('select status from public.social_accounts where id = $1', [ig])).status, 'needs_reconnect');
});
await test('dosyalar yayın bitince silinir, bekleyen gönderininki kalır', async () => {
  await db.exec(`update storage.objects set created_at = now() - interval '2 days'`);
  const names = async () => (await db.query('select public.media_to_delete(10) n')).rows.map(r => r.n.split('/')[1]).sort();
  await enqueue(id(39), { at: in1h(), files: [media[2]] });
  assert.deepEqual(await names(), ['a-ig.jpg', 'a.jpg', 'x.jpg']);
  await call('cancel_post', id(39));
  assert.deepEqual(await names(), ['a-ig.jpg', 'a.jpg', 'b.jpg', 'x.jpg']);
  await db.query('select public.mark_media_deleted($1)', [[`${ana}/a.jpg`]]);
  await assert.rejects(call('retry_post', id(31)), /media_missing/);
  assert.equal((await db.query('select public.user_media($1, 10)', [ana])).rows.length, 3);
});
const subscribe = async (user, original, status, { product = 'com.ilkerozdemir.socialworks.pro.monthly', signed = 0, days = 30 } = {}) =>
  (await one(`select public.save_subscription($1,$2,$3,$4,now() + make_interval(days => $5),now() + make_interval(secs => $6),'Sandbox') r`,
    [user, product, original, status, days, signed])).r;
await test('abonelik: tek hesaba bağlanır, eski bildirim yenisini ezmez, sahibin erişimi korunur', async () => {
  const current = async user => one('select product_id, status from public.subscriptions where user_id = $1', [user]);
  assert.equal(await subscribe(bora, 'b1', 'active', { signed: 100 }), true);
  await assert.rejects(subscribe(ana, 'b1', 'active', { signed: 200 }), /subscription_in_use/);
  assert.equal(await subscribe(null, 'b1', 'expired', { signed: 50 }), false);
  assert.equal(await subscribe(null, 'b0', 'expired', { signed: 300 }), false, 'sahibi bilinmeyen bildirim');
  assert.equal(await subscribe(bora, 'b0', 'expired', { signed: 300 }), false, 'eski aboneliğin bitişi yenisini kapatmaz');
  assert.equal((await current(bora)).status, 'active');
  assert.equal(await subscribe(null, 'b1', 'revoked', { signed: 400 }), true);
  assert.equal((await current(bora)).status, 'revoked');
  await db.query(`update public.subscriptions set product_id = 'internal.owner', expires_at = null where user_id = $1`, [ana]);
  assert.equal(await subscribe(ana, 'a9', 'expired', { signed: 900 }), false);
  assert.equal((await one('select public.has_active_subscription($1) r', [ana])).r, true);
});
await test('istemci kuyruğu doğrudan yönetemez, kilit ve ara adımı göremez, sonucu görür', () => as(ana, async () => {
  for (const query of [`select public.claim_publish_targets(1, 1)`, `select public.is_cron_secret('x')`, `select public.call_publish('run')`,
    `select public.save_subscription(null,'','','',now(),now(),'')`, `select public.enqueue_post(null,null,null,'feed','','public',false,null,'[]','[]')`,
    'select progress from public.post_targets', 'select lock_id from public.post_targets']) {
    await assert.rejects(db.query(query), /permission denied/, query);
  }
  assert.ok((await db.query('select status, error_code, permalink from public.post_targets')).rows.length > 0);
  await db.query('delete from public.posts');
  assert.ok((await db.query('select id from public.posts')).rows.length > 0, 'gönderi doğrudan silinemez');
}));
done();
