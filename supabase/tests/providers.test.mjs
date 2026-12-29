// Çalıştırma: node --test supabase/tests/providers.test.mjs (ağa çıkmaz)
import assert from 'node:assert/strict';
import test from 'node:test';
import { authorizeURL, exchange, isPlatform, providers } from '../functions/oauth/providers.ts';

const env = name => name.endsWith('_ID') ? 'id' : 'sır';
const redirect = 'https://x.test/callback';
const fake = routes => async url => {
  const key = Object.keys(routes).find(k => url.startsWith(k));
  assert.ok(key, `beklenmeyen istek: ${url}`);
  const r = typeof routes[key] === 'function' ? routes[key](new URL(url)) : routes[key];
  return new Response(typeof r === 'string' ? r : JSON.stringify(r));
};

test('yetkilendirme adresi izinleri ve state taşır, sırrı taşımaz', () => {
  for (const p of Object.keys(providers)) {
    const url = new URL(authorizeURL(p, 'st', redirect, env));
    assert.equal(url.searchParams.get('state'), 'st');
    assert.equal(url.searchParams.get('redirect_uri'), redirect);
    assert.ok(!url.href.includes(encodeURIComponent('sır')));
  }
  assert.throws(() => authorizeURL('youtube', 'st', redirect, () => undefined), /platform_not_configured/);
  assert.equal(isPlatform('constructor'), false);
});

test('instagram sarmalanmış yanıtları okur', async () => {
  const [a] = await exchange('instagram', 'c', redirect, env, fake({
    'https://api.instagram.com/oauth/access_token': { data: [{ access_token: 's', user_id: '1', permissions: providers.instagram.scopes.join(',') }] },
    'https://graph.instagram.com/access_token': { access_token: 'uzun', expires_in: 5183944 },
    'https://graph.instagram.com/v27.0/me': { data: [{ user_id: '178', username: 'kahve' }] },
  }));
  assert.deepEqual([a.externalId, a.handle, a.accessToken], ['178', 'kahve', 'uzun']);
  assert.ok(Date.parse(a.expiresAt) > Date.now());
});

test('instagram eksik izni reddeder', () => assert.rejects(exchange('instagram', 'c', redirect, env, fake({
  'https://api.instagram.com/oauth/access_token': { data: [{ access_token: 's', user_id: '1', permissions: 'instagram_business_basic' }] },
})), /missing_permission/));

test('threads büyük sayısal kimliği bozmaz', async () => {
  const [a] = await exchange('threads', 'c', redirect, env, fake({
    'https://graph.threads.com/oauth/access_token': '{"access_token":"s","user_id":98765432109876543}',
    'https://graph.threads.com/access_token': { access_token: 'uzun', expires_in: 10 },
    'https://graph.threads.com/v1.0/98765432109876543': '{"id":"98765432109876543","username":"u"}',
  }));
  assert.equal(a.externalId, '98765432109876543');
});

test('facebook tüm Sayfaları gezer, yayın yetkisi olmayanı atlar', async () => {
  const page = (id, tasks) => ({ id, name: id, access_token: `t${id}`, tasks });
  const accounts = await exchange('facebook', 'c', redirect, env, fake({
    'https://graph.facebook.com/v27.0/oauth/access_token': { access_token: 'u' },
    'https://graph.facebook.com/v27.0/me/accounts': url => url.searchParams.get('after')
      ? { data: [page('3', ['CREATE_CONTENT'])] }
      : { data: [page('1', ['CREATE_CONTENT']), page('2', ['ANALYZE'])], paging: { next: 'x', cursors: { after: 'k' } } },
  }));
  assert.deepEqual(accounts.map(a => a.accessToken), ['t1', 't3']);
});

test('youtube kanalı ve yenileme anahtarını döndürür', async () => {
  const [a] = await exchange('youtube', 'c', redirect, env, fake({
    'https://oauth2.googleapis.com/token': { access_token: 'a', refresh_token: 'r', expires_in: 3600, scope: providers.youtube.scopes.join(' ') },
    'https://youtube.googleapis.com/youtube/v3/channels': { items: [{ id: 'UC1', snippet: { title: 'Kanal', customUrl: '@kanal' } }] },
  }));
  assert.deepEqual([a.externalId, a.handle, a.refreshToken], ['UC1', 'kanal', 'r']);
});
