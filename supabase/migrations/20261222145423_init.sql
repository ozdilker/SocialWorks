-- SocialWorks ilk şema. Sunucuya uygulandı: bu dosyayı değiştirme, yeni migration ekle.
-- İlke: platform erişim anahtarları yalnızca sunucuda; kullanıcı kendi satırlarını görür,
-- anahtar tablosuna yalnızca Edge Functions (service role) erişir.

create extension if not exists pgcrypto;

-- Müşteri sayfaları. Hesaplar, içerikler ve plan bir müşteriye aittir.
-- user_id: sayfanın sahibi olan sosyal medya yöneticisi.
create table public.clients (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  name text not null check (char_length(btrim(name)) between 1 and 60),
  color text not null default 'blue'
    check (color in ('blue','purple','pink','red','orange','yellow','green','teal')),
  archived_at timestamptz,             -- dolu = arşivde, paket sınırına sayılmaz
  created_at timestamptz not null default now(),
  unique (id, user_id)                 -- bileşik yabancı anahtarlar için
);
create index clients_user on public.clients (user_id);

-- Bağlı sosyal hesaplar (anahtar içermez).
create table public.social_accounts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null,
  client_id uuid not null,
  platform text not null check (platform in ('instagram','facebook','threads','youtube','linkedin','tiktok','x')),
  external_id text not null,
  handle text not null default '',
  display_name text not null default '',
  status text not null default 'active' check (status in ('active','needs_reconnect','revoked')),
  created_at timestamptz not null default now(),
  -- Aynı hesap bir yöneticide tek müşteriye bağlanır.
  unique (user_id, platform, external_id),
  unique (id, client_id),
  foreign key (client_id, user_id) references public.clients (id, user_id) on delete cascade
);
create index social_accounts_client on public.social_accounts (client_id);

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
  user_id uuid not null,
  client_id uuid not null,
  local_post_id uuid not null,         -- gönderinin uygulamadaki kimliği (müşteri kimliği değil)
  scheduled_at timestamptz,            -- null = hemen
  created_at timestamptz not null default now(),
  unique (user_id, local_post_id),
  unique (id, client_id),
  foreign key (client_id, user_id) references public.clients (id, user_id) on delete cascade
);
create index posts_calendar on public.posts (user_id, scheduled_at);
create index posts_client on public.posts (client_id, scheduled_at);

create table public.post_media (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts(id) on delete cascade,
  storage_path text not null,          -- 'media' kovasında; yayından sonra silinir
  kind text not null check (kind in ('image','video')),
  position int not null default 0
);
create index post_media_post on public.post_media (post_id);

-- client_id iki yabancı anahtarda da ortak: gönderi ile hesap aynı müşteriye ait değilse kayıt reddedilir.
create table public.post_targets (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null,
  post_id uuid not null,
  account_id uuid not null,
  caption text not null default '',
  status text not null default 'queued' check (status in ('queued','publishing','published','failed')),
  attempts int not null default 0,
  last_error text,
  remote_id text,
  permalink text,
  published_at timestamptz,
  unique (post_id, account_id),
  foreign key (post_id, client_id) references public.posts (id, client_id) on delete cascade,
  foreign key (account_id, client_id) references public.social_accounts (id, client_id) on delete cascade
);
create index post_targets_account on public.post_targets (account_id);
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

-- Paketlerin müşteri sayfası sınırı. Sayılar örnek, kesin paketler belli olunca güncellenecek.
create table public.plan_limits (
  product_id text primary key,
  max_clients int not null check (max_clients > 0)
);
insert into public.plan_limits (product_id, max_clients) values
  ('com.ilkerozdemir.socialworks.creator.monthly', 3),
  ('com.ilkerozdemir.socialworks.creator.yearly',  3),
  ('com.ilkerozdemir.socialworks.pro.monthly',    15),
  ('com.ilkerozdemir.socialworks.pro.yearly',     15);

-- Yetki kontrolü tek yerde: ekip üyesi eklenince yalnızca bu fonksiyon değişir.
create function public.can_access_client(target uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.clients c where c.id = target and c.user_id = (select auth.uid()));
$$;

-- Bir etkin sayfaya daha yer yoksa hata verir. Aynı kullanıcının eşzamanlı istekleri sıraya girer.
create function public.assert_client_slot(owner uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare allowed int; used int;
begin
  perform pg_advisory_xact_lock(hashtextextended('clients:' || owner::text, 0));
  select l.max_clients into allowed
    from public.subscriptions s join public.plan_limits l using (product_id)
    where s.user_id = owner and s.status in ('active','in_grace_period');
  if allowed is null then raise exception 'subscription_required'; end if;
  select count(*) into used from public.clients c where c.user_id = owner and c.archived_at is null;
  if used >= allowed then raise exception 'client_limit_reached'; end if;
end $$;

-- Sayfa açma ve arşivden çıkarma yalnızca bu fonksiyonlardan geçer; ikisi de paket sınırını denetler.
create function public.create_client(client_name text, client_color text default 'blue') returns public.clients
language plpgsql security definer set search_path = '' as $$
declare created public.clients;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  perform public.assert_client_slot(auth.uid());
  insert into public.clients (user_id, name, color)
    values (auth.uid(), btrim(client_name), client_color) returning * into created;
  return created;
end $$;

create function public.set_client_archived(target uuid, archived boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare was_archived boolean;
begin
  select c.archived_at is not null into was_archived
    from public.clients c where c.id = target and c.user_id = auth.uid() for update;
  if not found then raise exception 'client_not_found'; end if;
  if was_archived = archived then return; end if;
  if not archived then perform public.assert_client_slot(auth.uid()); end if;
  update public.clients set archived_at = case when archived then now() end where id = target;
end $$;

revoke execute on function public.assert_client_slot(uuid) from public, anon, authenticated;
revoke execute on function public.create_client(text, text) from public, anon;
revoke execute on function public.set_client_archived(uuid, boolean) from public, anon;
revoke execute on function public.can_access_client(uuid) from public, anon;
grant execute on function public.create_client(text, text) to authenticated;
grant execute on function public.set_client_archived(uuid, boolean) to authenticated;
grant execute on function public.can_access_client(uuid) to authenticated;

-- Hesap, müşteri sayfası ya da kullanıcı silinince Vault'taki anahtar da silinir (zincirleme silmeler dahil).
create function public.delete_vault_secrets() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from vault.secrets where id in (old.access_secret_id, old.refresh_secret_id);
  return old;
end $$;
revoke execute on function public.delete_vault_secrets() from public, anon, authenticated;
create trigger account_tokens_delete_secrets after delete on public.account_tokens
  for each row execute function public.delete_vault_secrets();

alter table public.clients         enable row level security;
alter table public.plan_limits     enable row level security;
alter table public.social_accounts enable row level security;
alter table public.account_tokens  enable row level security;
alter table public.posts           enable row level security;
alter table public.post_media      enable row level security;
alter table public.post_targets    enable row level security;
alter table public.subscriptions   enable row level security;

create policy "own clients: read"   on public.clients for select using (public.can_access_client(id));
create policy "own clients: update" on public.clients for update
  using (public.can_access_client(id)) with check (public.can_access_client(id));
create policy "own clients: delete" on public.clients for delete using (public.can_access_client(id));
-- İstemci yalnızca adı ve rengi değiştirebilir; sahip ve arşiv durumu değiştirilemez, sayfa doğrudan eklenemez.
revoke insert, update on public.clients from anon, authenticated;
grant update (name, color) on public.clients to authenticated;

create policy "plan limits: read" on public.plan_limits for select to authenticated using (true);

create policy "own accounts: read"   on public.social_accounts for select using (public.can_access_client(client_id));
create policy "own accounts: delete" on public.social_accounts for delete using (public.can_access_client(client_id));
create policy "own posts: read"      on public.posts for select using (public.can_access_client(client_id));
create policy "own posts: delete"    on public.posts for delete using (public.can_access_client(client_id));
create policy "own media: read" on public.post_media for select
  using (exists (select 1 from public.posts p where p.id = post_id and public.can_access_client(p.client_id)));
create policy "own targets: read" on public.post_targets for select using (public.can_access_client(client_id));
create policy "own subscription: read" on public.subscriptions for select using ((select auth.uid()) = user_id);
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
