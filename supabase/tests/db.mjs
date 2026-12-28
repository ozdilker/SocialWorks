// Şema testlerinin ortak kurulumu: migration'ları bellekteki bir Postgres'te (PGlite) çalıştırır.
// Supabase'e bağlanmaz. auth, storage, vault, cron ve net şemalarının yalnızca gereken kısmı taklit edilir.
// PGlite: npm i --no-save @electric-sql/pglite (başka yerdeyse: PGLITE=/yol/@electric-sql/pglite/dist/index.js)
import { readdir, readFile } from 'node:fs/promises';

const { PGlite } = await import(process.env.PGLITE ?? '@electric-sql/pglite');
export const db = new PGlite();
await db.exec(`
  create role anon; create role authenticated; create role service_role;
  create schema auth; create schema storage; create schema vault; create schema extensions; create schema cron; create schema net;
  create table auth.users (id uuid primary key);
  create function auth.uid() returns uuid language sql stable as
    $$ select nullif(current_setting('test.uid', true), '')::uuid $$;
  create table storage.buckets (id text primary key, name text, public boolean);
  create table storage.objects (bucket_id text, name text, metadata jsonb, created_at timestamptz default now());
  create function storage.foldername(name text) returns text[] language sql as $$ select string_to_array(name, '/') $$;
  create table vault.secrets (id uuid primary key default gen_random_uuid(), secret text, name text unique);
  create view vault.decrypted_secrets as select id, name, secret as decrypted_secret from vault.secrets;
  create function vault.create_secret(new_secret text, new_name text default null) returns uuid language sql as
    $$ insert into vault.secrets (secret, name) values (new_secret, new_name) returning id $$;
  create function extensions.gen_random_bytes(n int) returns bytea language sql as $$ select decode(repeat('ab', n), 'hex') $$;
  create table cron.job (name text, schedule text, command text);
  create table cron.job_run_details (end_time timestamptz);
  create function cron.schedule(text, text, text) returns void language sql as $$ insert into cron.job values ($1, $2, $3) $$;
  create table net.requests (url text, headers jsonb);
  create function net.http_post(url text, body jsonb, headers jsonb, timeout_milliseconds int) returns void language sql as
    $$ insert into net.requests values ($1, $3) $$;
  grant usage on schema auth, public to anon, authenticated;
  alter default privileges in schema public grant all on tables to anon, authenticated;
  alter default privileges in schema public grant execute on functions to anon, authenticated;
`);
const folder = new URL('../migrations/', import.meta.url);
for (const file of (await readdir(folder)).filter(f => f.endsWith('.sql')).sort()) {
  // gen_random_uuid çekirdekte var; PGlite'ta bu eklentiler yok.
  await db.exec((await readFile(new URL(file, folder), 'utf8')).replace(/^create extension .*;$/gm, ''));
}

export const id = n => `00000000-0000-0000-0000-${String(n).padStart(12, '0')}`;
export const one = async (q, p) => (await db.query(q, p)).rows[0];
export const as = async (uid, fn) => {
  await db.exec(`set test.uid = '${uid}'; set role authenticated`);
  try { return await fn(); } finally { await db.exec(`reset role; set test.uid = ''`); }
};
let passed = 0;
export const test = async (name, fn) => { await fn(); passed++; console.log('ok', name); };
export const done = () => console.log(`${passed} test geçti`);
