-- Zamanlayıcı: her dakika kuyruğu, her saat bakımı (anahtar yenileme, eski dosyalar) çalıştırır.
-- Vault'ta 'project_url' yoksa hiçbir istek gitmez (kurulum: supabase/README.md).
create extension if not exists pg_cron;
create extension if not exists pg_net;

do $$ begin
  if not exists (select 1 from vault.secrets where name = 'cron_secret') then
    perform vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'cron_secret');
  end if;
end $$;

create function public.call_publish(p_route text) returns void
language sql security definer set search_path = '' as $$
  select net.http_post(
    url := u.decrypted_secret || '/functions/v1/publish/' || p_route,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-cron-secret', c.decrypted_secret),
    body := '{}'::jsonb,
    timeout_milliseconds := 5000)
  from vault.decrypted_secrets u, vault.decrypted_secrets c
  where u.name = 'project_url' and c.name = 'cron_secret';
$$;
revoke execute on function public.call_publish(text) from public, anon, authenticated;

-- Boş kuyrukta istek atılmaz.
select cron.schedule('publish-due', '* * * * *', $$
  select public.call_publish('run') where exists (
    select 1 from public.post_targets where status in ('queued','publishing') and next_attempt_at <= now())
$$);
select cron.schedule('publish-maintain', '17 * * * *', $$ select public.call_publish('maintain') $$);
-- Zamanlayıcı günlüğü büyümesin.
select cron.schedule('cron-log-cleanup', '40 3 * * *', $$ delete from cron.job_run_details where end_time < now() - interval '7 days' $$);
