-- Hesap bağlama (OAuth). Buradaki yazma fonksiyonlarını yalnızca Edge Function (service_role) çağırır.

-- Tek kullanımlık yetkilendirme oturumu. state'in kendisi değil özeti saklanır.
create table public.oauth_states (
  state_hash text primary key,
  user_id uuid not null,
  client_id uuid not null,
  platform text not null check (platform in ('instagram','facebook','threads','youtube')),
  expires_at timestamptz not null default now() + interval '15 minutes',
  foreign key (client_id, user_id) references public.clients (id, user_id) on delete cascade
);
create index oauth_states_client on public.oauth_states (client_id, user_id);

-- Facebook birden çok Sayfa döndürünce hangisinin bu müşteriye ait olduğunu yönetici seçer.
-- options: [{"id","name"}]; Sayfa anahtarları seçim yapılana kadar Vault'ta bekler.
create table public.oauth_choices (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null,
  client_id uuid not null,
  options jsonb not null,
  secret_id uuid not null,
  expires_at timestamptz not null default now() + interval '15 minutes',
  foreign key (client_id, user_id) references public.clients (id, user_id) on delete cascade
);
create index oauth_choices_client on public.oauth_choices (client_id, user_id);

alter table public.oauth_states  enable row level security;   -- politika yok: istemci erişemez
alter table public.oauth_choices enable row level security;
create policy "own choices: read" on public.oauth_choices for select to authenticated
  using (user_id = (select auth.uid()));

create function public.delete_choice_secret() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from vault.secrets where id = old.secret_id;
  return old;
end $$;
create trigger oauth_choices_delete_secret after delete on public.oauth_choices
  for each row execute function public.delete_choice_secret();

create function public.start_oauth(p_user uuid, p_client uuid, p_platform text, p_state_hash text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.oauth_states where expires_at < now();
  delete from public.oauth_choices where expires_at < now();
  if not exists (select 1 from public.clients c
                 where c.id = p_client and c.user_id = p_user and c.archived_at is null) then
    raise exception 'client_not_found';
  end if;
  insert into public.oauth_states (state_hash, user_id, client_id, platform)
    values (p_state_hash, p_user, p_client, p_platform);
end $$;

create function public.consume_oauth_state(p_state_hash text)
returns table (user_id uuid, client_id uuid, platform text)
language sql security definer set search_path = '' as $$
  delete from public.oauth_states s where s.state_hash = p_state_hash and s.expires_at > now()
  returning s.user_id, s.client_id, s.platform;
$$;

-- Hesabı ekler ya da yeniden bağlar. Başka müşteriye bağlı hesap sessizce taşınmaz, hata verir.
create function public.save_connected_account(
  p_user uuid, p_client uuid, p_platform text, p_external_id text, p_handle text, p_display_name text,
  p_access_token text, p_refresh_token text, p_expires_at timestamptz, p_scopes text[]) returns uuid
language plpgsql security definer set search_path = '' as $$
declare account public.social_accounts; previous public.account_tokens;
begin
  insert into public.social_accounts as a (user_id, client_id, platform, external_id, handle, display_name)
    values (p_user, p_client, p_platform, p_external_id, p_handle, p_display_name)
    on conflict (user_id, platform, external_id) do update
      set handle = excluded.handle, display_name = excluded.display_name, status = 'active'
      where a.client_id = excluded.client_id
    returning * into account;
  if account.id is null then raise exception 'account_in_other_client'; end if;

  select * into previous from public.account_tokens t where t.account_id = account.id for update;
  insert into public.account_tokens as t (account_id, access_secret_id, refresh_secret_id, expires_at, scopes)
    values (account.id, vault.create_secret(p_access_token),
            case when p_refresh_token is not null then vault.create_secret(p_refresh_token) end,
            p_expires_at, p_scopes)
    on conflict (account_id) do update
      set access_secret_id = excluded.access_secret_id, refresh_secret_id = excluded.refresh_secret_id,
          expires_at = excluded.expires_at, scopes = excluded.scopes, updated_at = now();
  delete from vault.secrets where id in (previous.access_secret_id, previous.refresh_secret_id);
  return account.id;
end $$;

-- p_pages: [{"id","name","token"}]
create function public.save_oauth_choice(p_user uuid, p_client uuid, p_pages jsonb) returns uuid
language sql security definer set search_path = '' as $$
  insert into public.oauth_choices (user_id, client_id, options, secret_id)
  values (p_user, p_client,
          (select jsonb_agg(jsonb_build_object('id', p->>'id', 'name', p->>'name')) from jsonb_array_elements(p_pages) p),
          vault.create_secret(p_pages::text))
  returning id;
$$;

create function public.finish_oauth_choice(p_user uuid, p_choice uuid, p_page_id text, p_scopes text[]) returns uuid
language plpgsql security definer set search_path = '' as $$
declare choice public.oauth_choices; page jsonb; account uuid;
begin
  select * into choice from public.oauth_choices c
    where c.id = p_choice and c.user_id = p_user and c.expires_at > now() for update;
  if not found then raise exception 'choice_expired'; end if;
  select p into page
    from vault.decrypted_secrets s, jsonb_array_elements(s.decrypted_secret::jsonb) p
    where s.id = choice.secret_id and p->>'id' = p_page_id;
  if page is null then raise exception 'choice_expired'; end if;
  account := public.save_connected_account(p_user, choice.client_id, 'facebook', p_page_id, '', page->>'name',
                                           page->>'token', null, null, p_scopes);
  delete from public.oauth_choices where id = p_choice;
  return account;
end $$;

revoke execute on function public.delete_choice_secret() from public, anon, authenticated;
revoke execute on function public.start_oauth(uuid, uuid, text, text) from public, anon, authenticated;
revoke execute on function public.consume_oauth_state(text) from public, anon, authenticated;
revoke execute on function public.save_connected_account(uuid, uuid, text, text, text, text, text, text, timestamptz, text[])
  from public, anon, authenticated;
revoke execute on function public.save_oauth_choice(uuid, uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.finish_oauth_choice(uuid, uuid, text, text[]) from public, anon, authenticated;
grant execute on function public.start_oauth(uuid, uuid, text, text),
  public.consume_oauth_state(text),
  public.save_connected_account(uuid, uuid, text, text, text, text, text, text, timestamptz, text[]),
  public.save_oauth_choice(uuid, uuid, jsonb),
  public.finish_oauth_choice(uuid, uuid, text, text[]) to service_role;
