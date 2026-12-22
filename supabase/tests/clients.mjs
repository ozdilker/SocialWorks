// Müşteri sayfası şema testleri: migration'ı bellekteki bir Postgres'te (PGlite) çalıştırır.
// Supabase'e bağlanmaz. auth, storage ve vault şemalarının yalnızca gereken kısmı taklit edilir.
// Çalıştırma: npm i --no-save @electric-sql/pglite && node supabase/tests/clients.mjs
// (PGlite başka yerdeyse: PGLITE=/yol/@electric-sql/pglite/dist/index.js)
import { readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';

const { PGlite } = await import(process.env.PGLITE ?? '@electric-sql/pglite');
const db = new PGlite();
await db.exec(`
  create role anon; create role authenticated;
  create schema auth; create schema storage; create schema vault;
  create table auth.users (id uuid primary key);
  create function auth.uid() returns uuid language sql stable as
    $$ select nullif(current_setting('test.uid', true), '')::uuid $$;
  create table storage.buckets (id text primary key, name text, public boolean);
  create table storage.objects (bucket_id text, name text);
  create function storage.foldername(name text) returns text[] language sql as $$ select string_to_array(name, '/') $$;
  create table vault.secrets (id uuid primary key);
  grant usage on schema auth, public to anon, authenticated;
  alter default privileges in schema public grant all on tables to anon, authenticated;
  alter default privileges in schema public grant execute on functions to anon, authenticated;
`);
const sql = await readFile(new URL('../migrations/20261205000000_init.sql', import.meta.url), 'utf8');
// gen_random_uuid çekirdekte var; PGlite'ta pgcrypto eklentisi yok.
await db.exec(sql.replace('create extension if not exists pgcrypto;', ''));

const id = n => `00000000-0000-0000-0000-${String(n).padStart(12, '0')}`;
const [ana, bora] = [id(1), id(2)];
const one = async (q, p) => (await db.query(q, p)).rows[0];
const as = async (uid, fn) => {
  await db.exec(`set test.uid = '${uid}'; set role authenticated`);
  try { return await fn(); } finally { await db.exec(`reset role; set test.uid = ''`); }
};
const create = name => one('select * from public.create_client($1)', [name]);
let passed = 0;
const test = async (name, fn) => { await fn(); passed++; console.log('ok', name); };

await db.query('insert into auth.users values ($1), ($2)', [ana, bora]);
await db.query(`insert into public.subscriptions values
  ($1, 'com.ilkerozdemir.socialworks.creator.monthly', 't1', 'active')`, [ana]);

let c1, c2, c3;
await test('paket sınırı sayfa açarken uygulanır', () => as(ana, async () => {
  [c1, c2, c3] = [await create(' Kahve '), await create('Spor'), await create('Moda')];
  assert.equal(c1.name, 'Kahve');
  await assert.rejects(create('Dördüncü'), /client_limit_reached/);
}));
await test('aboneliği olmayan sayfa açamaz', () =>
  as(bora, () => assert.rejects(create('X'), /subscription_required/)));
await test('arşivlenen sayfa yer açar, geri alma sınırı aşamaz', () => as(ana, async () => {
  await db.query('select public.set_client_archived($1, true)', [c3.id]);
  await create('Yeni');
  await assert.rejects(db.query('select public.set_client_archived($1, false)', [c3.id]), /client_limit_reached/);
}));
await test('istemci sayfa ekleyemez, sahibi ve arşivi değiştiremez, adı değiştirebilir', () => as(ana, async () => {
  await assert.rejects(db.query(`insert into public.clients (user_id, name) values ($1, 'x')`, [ana]), /permission denied/);
  await assert.rejects(db.query('update public.clients set archived_at = null'), /permission denied/);
  await assert.rejects(db.query('update public.clients set user_id = $1', [bora]), /permission denied/);
  await db.query(`update public.clients set name = 'Kahve 2' where id = $1`, [c1.id]);
  await assert.rejects(db.query('select public.assert_client_slot($1)', [ana]), /permission denied/);
}));
await test('başka yönetici sayfayı göremez, değiştiremez, silemez', async () => {
  await as(bora, async () => {
    assert.equal((await db.query('select * from public.clients')).rows.length, 0);
    await db.query(`update public.clients set name = 'ele geçirildi'`);
    await db.query('delete from public.clients');
    await assert.rejects(db.query('select public.set_client_archived($1, true)', [c1.id]), /client_not_found/);
  });
  assert.equal((await one('select count(*)::int n from public.clients')).n, 4);
  assert.equal((await one('select name from public.clients where id = $1', [c1.id])).name, 'Kahve 2');
});

const account = (n, client, ext, user = ana) => db.query(
  `insert into public.social_accounts (id, user_id, client_id, platform, external_id) values ($1,$2,$3,'instagram',$4)`,
  [id(n), user, client, ext]);
await test('hesap tek müşteriye ve sayfanın sahibine bağlanır', async () => {
  await account(10, c1.id, 'ig-1');
  await account(11, c2.id, 'ig-2');
  await assert.rejects(account(12, c2.id, 'ig-1'), /unique/);
  await assert.rejects(account(13, c1.id, 'ig-3', bora), /foreign key/);
});
await test('gönderi başka müşterinin hesabına hedeflenemez', async () => {
  await db.query('insert into public.posts (id, user_id, client_id, local_post_id) values ($1,$2,$3,$4)', [id(20), ana, c1.id, id(21)]);
  const target = (client, acc) => db.query(
    'insert into public.post_targets (client_id, post_id, account_id) values ($1,$2,$3)', [client, id(20), acc]);
  await target(c1.id, id(10));
  await assert.rejects(target(c1.id, id(11)), /foreign key/);
  await assert.rejects(target(c2.id, id(11)), /foreign key/);
});
await test('gönderi ve hesaplar yalnızca sahibine görünür', async () => {
  const count = async () => Promise.all(['social_accounts', 'posts', 'post_targets'].map(
    async t => (await one(`select count(*)::int n from public.${t}`)).n));
  assert.deepEqual(await as(ana, count), [2, 1, 1]);
  assert.deepEqual(await as(bora, count), [0, 0, 0]);
});
await test('sayfa silinince yalnızca o müşterinin verisi ve anahtarları silinir', async () => {
  await db.query('insert into vault.secrets values ($1), ($2), ($3)', [id(30), id(31), id(32)]);
  await db.query('insert into public.account_tokens (account_id, access_secret_id, refresh_secret_id) values ($1,$2,$3), ($4,$5,null)',
    [id(10), id(30), id(31), id(11), id(32)]);
  await as(ana, () => db.query('delete from public.clients where id = $1', [c1.id]));
  assert.deepEqual((await db.query('select id from vault.secrets')).rows, [{ id: id(32) }]);
  assert.deepEqual((await db.query('select id from public.social_accounts')).rows, [{ id: id(11) }]);
  assert.equal((await one('select count(*)::int n from public.posts')).n, 0);
});
await test('kullanıcı silinince her şey silinir', async () => {
  await db.query('delete from auth.users where id = $1', [ana]);
  assert.equal((await one('select count(*)::int n from public.clients')).n, 0);
  assert.equal((await one('select count(*)::int n from vault.secrets')).n, 0);
});
console.log(`${passed} test geçti`);
