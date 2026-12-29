-- Yayın kuyruğu: anında ve zamanlanmış paylaşım.
-- Buradaki yazma fonksiyonlarını yalnızca `publish` Edge Function'ı (service_role) çağırır.
--
-- Hedefin durumu:
--   queued      platforma yayın isteği gitmedi; iptal edilebilir
--   publishing  bir işçi üzerinde çalışıyor ya da platformun medyayı işlemesi bekleniyor
--   published / failed  sonuçlandı

alter table public.posts
  add column kind text not null default 'feed' check (kind in ('feed','story','reels')),
  add column title text not null default '',                 -- YouTube başlığı
  add column privacy text not null default 'public' check (privacy in ('public','unlisted','private')),
  add column made_for_kids boolean not null default false,
  add column media_deleted_at timestamptz;                   -- doluysa dosyalar depodan silindi

alter table public.post_media
  -- Dolu ise bu dosya yalnızca o platformda, aynı sıradaki ortak dosyanın yerine kullanılır
  -- (ör. Instagram için kenar boşluklu görsel).
  add column platform text check (platform in ('instagram','facebook','threads','youtube'));

alter table public.post_targets
  add column next_attempt_at timestamptz not null default now(),
  add column started_at timestamptz,                         -- ilk deneme; takılan işler buradan anlaşılır
  add column locked_until timestamptz,
  add column lock_id uuid,                                   -- kilidi yitiren işçi sonucu yazamaz
  add column progress jsonb,                                 -- platformdaki ara adım (kapsayıcı, yükleme oturumu)
  add column error_code text;

drop index public.post_targets_due;
create index post_targets_due on public.post_targets (next_attempt_at) where status in ('queued','publishing');

-- Silme artık cancel/delete fonksiyonundan geçer: yayın sürerken kayıt silinirse sonuç kaybolur.
drop policy "own posts: delete" on public.posts;

-- progress ve kilit istemciyi ilgilendirmez (yükleme oturumu adresi içerebilir).
revoke select on public.post_targets from anon, authenticated;
grant select (id, client_id, post_id, account_id, caption, status, error_code, last_error, remote_id, permalink,
              published_at, next_attempt_at) on public.post_targets to authenticated;

-- Abonelik: süresi geçmiş ama bildirimi gecikmiş kayıt için bir gün tolerans.
alter table public.subscriptions
  add column signed_at timestamptz,                          -- Apple'ın imza zamanı; eski bildirim yenisini ezmez
  add column environment text;

-- Mağazada satılmayan, elle verilen erişim (uygulamanın sahibi).
insert into public.plan_limits (product_id, max_clients) values ('internal.owner', 1000);

create function public.has_active_subscription(owner uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.subscriptions s
                 where s.user_id = owner and s.status in ('active','in_grace_period')
                   and (s.expires_at is null or s.expires_at > now() - interval '1 day'));
$$;

create or replace function public.assert_client_slot(owner uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare allowed int; used int;
begin
  perform pg_advisory_xact_lock(hashtextextended('clients:' || owner::text, 0));
  if public.has_active_subscription(owner) then
    select l.max_clients into allowed
      from public.subscriptions s join public.plan_limits l using (product_id) where s.user_id = owner;
  end if;
  if allowed is null then raise exception 'subscription_required'; end if;
  select count(*) into used from public.clients c where c.user_id = owner and c.archived_at is null;
  if used >= allowed then raise exception 'client_limit_reached'; end if;
end $$;

-- Gönderiyi kuyruğa alır. Aynı local_post_id yeniden gelirse, yayını başlamamış eski kaydın yerine geçer.
-- p_media:   [{"path","kind","position","platform"?}]
-- p_targets: [{"account_id","caption"}]
create function public.enqueue_post(
  p_user uuid, p_client uuid, p_local_post uuid, p_kind text, p_title text, p_privacy text, p_made_for_kids boolean,
  p_scheduled_at timestamptz, p_media jsonb, p_targets jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare created uuid; due timestamptz := greatest(coalesce(p_scheduled_at, now()), now());
begin
  if not exists (select 1 from public.clients c
                 where c.id = p_client and c.user_id = p_user and c.archived_at is null) then
    raise exception 'client_not_found';
  end if;
  if not public.has_active_subscription(p_user) then raise exception 'subscription_required'; end if;
  if jsonb_array_length(p_targets) = 0 then raise exception 'no_targets'; end if;
  if exists (select 1 from jsonb_array_elements(p_targets) t
             where not exists (select 1 from public.social_accounts a
                               where a.id = (t->>'account_id')::uuid and a.client_id = p_client)) then
    raise exception 'account_not_found';
  end if;
  -- Yalnızca kullanıcının kendi klasöründeki, gerçekten yüklenmiş dosyalar.
  if exists (select 1 from jsonb_array_elements(p_media) m
             where (storage.foldername(m->>'path'))[1] is distinct from p_user::text
                or not exists (select 1 from storage.objects o where o.bucket_id = 'media' and o.name = m->>'path')) then
    raise exception 'media_missing';
  end if;

  perform public.cancel_post(p_user, p_local_post);
  insert into public.posts (user_id, client_id, local_post_id, scheduled_at, kind, title, privacy, made_for_kids)
    values (p_user, p_client, p_local_post, p_scheduled_at, p_kind, p_title, p_privacy, p_made_for_kids)
    returning id into created;
  insert into public.post_media (post_id, storage_path, kind, position, platform)
    select created, m->>'path', m->>'kind', (m->>'position')::int, m->>'platform' from jsonb_array_elements(p_media) m;
  insert into public.post_targets (client_id, post_id, account_id, caption, next_attempt_at)
    select p_client, created, (t->>'account_id')::uuid, coalesce(t->>'caption', ''), due from jsonb_array_elements(p_targets) t;
  return created;
end $$;

-- Yayını başlamamış gönderiyi kuyruktan çıkarır. Kayıt yoksa sessizce geçer.
-- Satırlar kilitlenir: işçi aynı anda almışsa durum 'publishing' görünür ve iptal reddedilir.
create function public.cancel_post(p_user uuid, p_local_post uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare target_status text; found_post uuid;
begin
  select p.id into found_post from public.posts p where p.user_id = p_user and p.local_post_id = p_local_post for update;
  if not found then return; end if;
  for target_status in select t.status from public.post_targets t where t.post_id = found_post for update loop
    if target_status <> 'queued' then raise exception 'already_publishing'; end if;
  end loop;
  delete from public.posts where id = found_post;
end $$;

-- Sonuçlanmış gönderinin kaydını siler (platformdaki paylaşıma dokunmaz).
create function public.forget_post(p_user uuid, p_local_post uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare found_post uuid;
begin
  select p.id into found_post from public.posts p where p.user_id = p_user and p.local_post_id = p_local_post for update;
  if not found then return; end if;
  perform 1 from public.post_targets t where t.post_id = found_post for update;
  if exists (select 1 from public.post_targets t where t.post_id = found_post and t.status = 'publishing') then
    raise exception 'already_publishing';
  end if;
  delete from public.posts where id = found_post;
end $$;

-- Başarısız hedefleri yeniden kuyruğa alır; yayınlanmış olanlara dokunmaz.
create function public.retry_post(p_user uuid, p_local_post uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare found_post public.posts;
begin
  select * into found_post from public.posts p where p.user_id = p_user and p.local_post_id = p_local_post for update;
  if not found then raise exception 'post_not_found'; end if;
  if found_post.media_deleted_at is not null then raise exception 'media_missing'; end if;
  if not public.has_active_subscription(p_user) then raise exception 'subscription_required'; end if;
  update public.post_targets set status = 'queued', attempts = 0, next_attempt_at = now(), started_at = null,
      progress = null, error_code = null, last_error = null, locked_until = null, lock_id = null
    where post_id = found_post.id and status = 'failed';
end $$;

-- Zamanı gelen hedefleri işçiye kilitler ve yayın için gereken her şeyi (anahtar dahil) döndürür.
create function public.claim_publish_targets(p_limit int, p_lock_seconds int) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare result jsonb;
begin
  -- Aboneliği biten ya da arşivlenen müşterinin planı yayınlanmaz; nedeni uygulamada görünür.
  -- 24 saatten fazla gecikmiş gönderi de sürpriz olmasın diye kendiliğinden yayınlanmaz.
  update public.post_targets t
    set status = 'failed',
        error_code = case when c.archived_at is not null then 'client_archived'
                          when not public.has_active_subscription(p.user_id) then 'subscription_required'
                          else 'missed' end
    from public.posts p join public.clients c on c.id = p.client_id
    where p.id = t.post_id and t.status = 'queued' and t.next_attempt_at <= now()
      and (c.archived_at is not null or not public.has_active_subscription(p.user_id)
           or (t.started_at is null and t.next_attempt_at < now() - interval '24 hours'));

  with due as (
    select t.id from public.post_targets t
      where t.status in ('queued','publishing') and t.next_attempt_at <= now()
        and (t.locked_until is null or t.locked_until < now())
      order by t.next_attempt_at limit p_limit for update skip locked
  ), claimed as (
    update public.post_targets t
      set status = 'publishing', lock_id = gen_random_uuid(), locked_until = now() + make_interval(secs => p_lock_seconds),
          started_at = coalesce(t.started_at, now())
      from due where t.id = due.id returning t.*
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', t.id, 'lock_id', t.lock_id, 'attempts', t.attempts, 'started_at', t.started_at, 'progress', t.progress,
      'caption', t.caption, 'account_id', a.id, 'platform', a.platform, 'external_id', a.external_id,
      'kind', p.kind, 'title', p.title, 'privacy', p.privacy, 'made_for_kids', p.made_for_kids,
      'expires_at', k.expires_at,
      'access_token', (select s.decrypted_secret from vault.decrypted_secrets s where s.id = k.access_secret_id),
      'refresh_token', (select s.decrypted_secret from vault.decrypted_secrets s where s.id = k.refresh_secret_id),
      'media', (select coalesce(jsonb_agg(jsonb_build_object('path', m.storage_path, 'kind', m.kind,
                    'bytes', (select (o.metadata->>'size')::bigint from storage.objects o
                              where o.bucket_id = 'media' and o.name = m.storage_path)) order by m.position), '[]')
                from (select distinct on (x.position) x.* from public.post_media x
                      where x.post_id = p.id and (x.platform is null or x.platform = a.platform)
                      order by x.position, x.platform nulls last) m)
    )), '[]') into result
    from claimed t join public.posts p on p.id = t.post_id join public.social_accounts a on a.id = t.account_id
      left join public.account_tokens k on k.account_id = a.id;
  return result;
end $$;

-- Ara adımı kaydeder. false: kilit yitirildi, işçi durmalı.
create function public.save_publish_progress(p_target uuid, p_lock uuid, p_progress jsonb) returns boolean
language sql security definer set search_path = '' as $$
  with saved as (update public.post_targets set progress = p_progress where id = p_target and lock_id = p_lock returning 1)
  select exists (select 1 from saved);
$$;

-- Kilidi bırakır ve sonucu yazar. p_retry_in: 'queued'/'publishing' için kaç saniye sonra yeniden bakılacağı.
create function public.settle_publish_target(
  p_target uuid, p_lock uuid, p_status text, p_progress jsonb, p_attempts int, p_retry_in int,
  p_error_code text, p_error text, p_remote_id text, p_permalink text) returns boolean
language sql security definer set search_path = '' as $$
  with settled as (
    update public.post_targets set
        status = p_status, attempts = p_attempts, error_code = p_error_code, last_error = left(p_error, 500),
        progress = case when p_status in ('queued','publishing') then p_progress end,
        next_attempt_at = case when p_status in ('queued','publishing') then now() + make_interval(secs => p_retry_in) else next_attempt_at end,
        remote_id = p_remote_id, permalink = p_permalink,
        published_at = case when p_status = 'published' then now() end,
        locked_until = null, lock_id = null
      where id = p_target and lock_id = p_lock returning 1)
  select exists (select 1 from settled);
$$;

-- Yenilenen anahtarı yazar. p_refresh boşsa eskisi kalır.
create function public.update_account_token(p_account uuid, p_access text, p_refresh text, p_expires_at timestamptz) returns void
language plpgsql security definer set search_path = '' as $$
declare k public.account_tokens;
begin
  select * into k from public.account_tokens t where t.account_id = p_account for update;
  if not found then return; end if;
  update public.account_tokens set access_secret_id = vault.create_secret(p_access),
      refresh_secret_id = case when p_refresh is null then k.refresh_secret_id else vault.create_secret(p_refresh) end,
      expires_at = p_expires_at, updated_at = now()
    where account_id = p_account;
  delete from vault.secrets where id = k.access_secret_id or (p_refresh is not null and id = k.refresh_secret_id);
end $$;

create function public.mark_account_needs_reconnect(p_account uuid) returns void
language sql security definer set search_path = '' as $$
  update public.social_accounts set status = 'needs_reconnect' where id = p_account;
$$;

-- Süresi 15 günden az kalan Instagram ve Threads anahtarları (en az 24 saatlik olanlar yenilenebilir).
create function public.tokens_to_refresh(p_limit int) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
    select a.id as account_id, a.platform, s.decrypted_secret as access_token
      from public.account_tokens k join public.social_accounts a on a.id = k.account_id
        join vault.decrypted_secrets s on s.id = k.access_secret_id
      where a.platform in ('instagram','threads') and a.status = 'active'
        and k.expires_at < now() + interval '15 days' and k.expires_at > now() and k.updated_at < now() - interval '25 hours'
      order by k.expires_at limit p_limit) x;
$$;

-- Artık gerekmeyen dosyalar: tüm hedefleri yayınlanmış, sonuçlanalı 7 gün olmuş ya da hiçbir gönderiye bağlanmamış.
create function public.media_to_delete(p_limit int) returns setof text
language sql stable security definer set search_path = '' as $$
  select o.name from storage.objects o
    where o.bucket_id = 'media' and o.created_at < now() - interval '1 day'
      and not exists (
        select 1 from public.post_media m join public.posts p on p.id = m.post_id
          join public.post_targets t on t.post_id = p.id
          where m.storage_path = o.name
            and (t.status in ('queued','publishing') or (t.status = 'failed' and t.next_attempt_at > now() - interval '7 days')))
    limit p_limit;
$$;

create function public.mark_media_deleted(p_paths text[]) returns void
language sql security definer set search_path = '' as $$
  update public.posts set media_deleted_at = now()
    where id in (select m.post_id from public.post_media m where m.storage_path = any (p_paths));
$$;

-- Zamanlayıcının kendini tanıttığı parola. Service anahtarı veritabanından ağa çıkmaz;
-- bu değer sızarsa yalnızca kuyruğu tetiklemeye yarar.
create function public.is_cron_secret(p_secret text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from vault.decrypted_secrets s where s.name = 'cron_secret' and s.decrypted_secret = p_secret);
$$;

-- Apple'ın imzaladığı abonelik bilgisini işler. Kullanıcı bilinmiyorsa (bildirim) işlem kimliğinden bulunur.
-- Aynı abonelik iki SocialWorks hesabında kullanılamaz; elle verilen erişim ezilmez.
create function public.save_subscription(
  p_user uuid, p_product text, p_original text, p_status text, p_expires_at timestamptz, p_signed_at timestamptz,
  p_environment text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare owner uuid; existing public.subscriptions;
begin
  select s.user_id into owner from public.subscriptions s where s.original_transaction_id = p_original;
  if owner is not null and p_user is not null and owner <> p_user then raise exception 'subscription_in_use'; end if;
  owner := coalesce(owner, p_user);
  if owner is null or not exists (select 1 from auth.users u where u.id = owner) then return false; end if;
  perform pg_advisory_xact_lock(hashtextextended('subscription:' || owner::text, 0));
  select * into existing from public.subscriptions s where s.user_id = owner;
  if existing.product_id like 'internal.%' then return false; end if;
  if existing.signed_at > p_signed_at then return false; end if;
  -- Eski aboneliğin geç gelen bildirimi, yeni ve etkin aboneliği kapatmasın.
  if existing.original_transaction_id <> p_original and existing.status = 'active' and existing.expires_at > now()
     and p_status not in ('active','in_grace_period') then return false; end if;
  insert into public.subscriptions as s (user_id, product_id, original_transaction_id, status, expires_at, signed_at, environment, updated_at)
    values (owner, p_product, p_original, p_status, p_expires_at, p_signed_at, p_environment, now())
    on conflict (user_id) do update set product_id = excluded.product_id,
      original_transaction_id = excluded.original_transaction_id, status = excluded.status, expires_at = excluded.expires_at,
      signed_at = excluded.signed_at, environment = excluded.environment, updated_at = now();
  return true;
end $$;

-- Hesap silinirken depodan kaldırılacak dosyalar.
create function public.user_media(p_user uuid, p_limit int) returns setof text
language sql stable security definer set search_path = '' as $$
  select o.name from storage.objects o
    where o.bucket_id = 'media' and (storage.foldername(o.name))[1] = p_user::text limit p_limit;
$$;

do $$
declare f regprocedure;
begin
  foreach f in array array[
    'public.has_active_subscription(uuid)',
    'public.enqueue_post(uuid,uuid,uuid,text,text,text,boolean,timestamptz,jsonb,jsonb)',
    'public.cancel_post(uuid,uuid)', 'public.forget_post(uuid,uuid)', 'public.retry_post(uuid,uuid)',
    'public.claim_publish_targets(int,int)', 'public.save_publish_progress(uuid,uuid,jsonb)',
    'public.settle_publish_target(uuid,uuid,text,jsonb,int,int,text,text,text,text)',
    'public.update_account_token(uuid,text,text,timestamptz)', 'public.mark_account_needs_reconnect(uuid)',
    'public.tokens_to_refresh(int)', 'public.media_to_delete(int)', 'public.mark_media_deleted(text[])',
    'public.is_cron_secret(text)', 'public.user_media(uuid,int)',
    'public.save_subscription(uuid,text,text,text,timestamptz,timestamptz,text)'
  ]::regprocedure[] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end $$;
