-- SocialWorks ilk şema (taslak, henüz bir Supabase projesine uygulanmadı).
-- İlke: platform erişim anahtarları yalnızca sunucuda; kullanıcı kendi satırlarını görür,
-- anahtar tablosuna yalnızca Edge Functions (service role) erişir.

create extension if not exists pgcrypto;

-- Bağlı sosyal hesaplar (anahtar içermez).
create table public.social_accounts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  platform text not null check (platform in ('instagram','facebook','threads','youtube','linkedin','tiktok','x')),
  external_id text not null,
  handle text not null default '',
  display_name text not null default '',
  status text not null default 'active' check (status in ('active','needs_reconnect','revoked')),
  created_at timestamptz not null default now(),
  unique (user_id, platform, external_id)
);

-- Anahtarlar: Vault'taki gizli değerlerin kimlikleri. RLS açık, politika yok = istemci erişemez.
create table public.account_tokens (
  account_id uuid primary key references public.social_accounts(id) on delete cascade,
  access_secret_id uuid not null,
  refresh_secret_id uuid,
  expires_at timestamptz,
  scopes text[] not null default '{}',
  updated_at timestamptz not null default now()
);

-- Gönderiler ve hedefleri (yayın kuyruğu).
create table public.posts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  client_post_id uuid not null,
  scheduled_at timestamptz,            -- null = hemen
  created_at timestamptz not null default now(),
  unique (user_id, client_post_id)
);

create table public.post_media (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts(id) on delete cascade,
  storage_path text not null,          -- 'media' kovasında; yayından sonra silinir
  kind text not null check (kind in ('image','video')),
  position int not null default 0
);

create table public.post_targets (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts(id) on delete cascade,
  account_id uuid not null references public.social_accounts(id) on delete cascade,
  caption text not null default '',
  status text not null default 'queued' check (status in ('queued','publishing','published','failed')),
  attempts int not null default 0,
  last_error text,
  remote_id text,
  permalink text,
  published_at timestamptz
);
create index post_targets_due on public.post_targets (status) where status = 'queued';

-- Abonelik (App Store Server Notifications v2 ile güncellenir).
create table public.subscriptions (
  user_id uuid primary key references auth.users(id) on delete cascade,
  product_id text not null,
  original_transaction_id text not null unique,
  status text not null,                -- active, expired, in_grace_period, revoked
  expires_at timestamptz,
  updated_at timestamptz not null default now()
);

alter table public.social_accounts enable row level security;
alter table public.account_tokens  enable row level security;
alter table public.posts           enable row level security;
alter table public.post_media      enable row level security;
alter table public.post_targets    enable row level security;
alter table public.subscriptions   enable row level security;

create policy "own accounts: read"   on public.social_accounts for select using (auth.uid() = user_id);
create policy "own accounts: delete" on public.social_accounts for delete using (auth.uid() = user_id);
create policy "own posts: read"      on public.posts for select using (auth.uid() = user_id);
create policy "own posts: delete"    on public.posts for delete using (auth.uid() = user_id);
create policy "own media: read" on public.post_media for select
  using (exists (select 1 from public.posts p where p.id = post_id and p.user_id = auth.uid()));
create policy "own targets: read" on public.post_targets for select
  using (exists (select 1 from public.posts p where p.id = post_id and p.user_id = auth.uid()));
create policy "own subscription: read" on public.subscriptions for select using (auth.uid() = user_id);
-- Yazma işlemleri Edge Functions üzerinden (enqueue-post, oauth-callback, appstore-notifications).

-- Medya kovası: özel. Platformlara imzalı, süreli adres verilir.
insert into storage.buckets (id, name, public) values ('media', 'media', false)
  on conflict (id) do nothing;
create policy "own media upload" on storage.objects for insert to authenticated
  with check (bucket_id = 'media' and (storage.foldername(name))[1] = auth.uid()::text);

-- Zamanlayıcı (proje açılınca etkinleştirilecek):
-- select cron.schedule('publish-due', '* * * * *', $$ select net.http_post(
--   url := '<PROJECT_URL>/functions/v1/publish-due',
--   headers := jsonb_build_object('Authorization', 'Bearer <SERVICE_KEY from vault>')) $$);
