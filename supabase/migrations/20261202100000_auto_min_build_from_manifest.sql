-- Every new published release locks older builds automatically:
-- pg_cron (every 10 min) reads "build" from the public latest.json and raises
-- app_config.min_build to it (never lowers). Writes from older builds then
-- fail with GS426 (see 20261202000000_v100_invites_min_build.sql).
create extension if not exists http with schema extensions;
create extension if not exists pg_cron;

insert into public.app_config (key, value) values
  ('manifest_url', to_jsonb('https://dr-ajaj.github.io/dardahab/latest.json'::text))
on conflict (key) do nothing;

create or replace function private.sync_min_build_from_manifest() returns integer
language plpgsql security definer set search_path = '' as $$
declare v_url text; r extensions.http_response; v_build integer;
begin
  select c.value #>> '{}' into v_url from public.app_config c where c.key = 'manifest_url';
  if v_url is null then return null; end if;
  perform extensions.http_set_curlopt('CURLOPT_TIMEOUT', '10');
  select * into r from extensions.http_get(v_url || '?t=' || extract(epoch from now())::bigint);
  if r.status <> 200 then return null; end if;
  v_build := nullif((r.content::jsonb ->> 'build'), '')::integer;
  if v_build is null or v_build <= private.min_build() then return private.min_build(); end if;
  insert into public.app_config (key, value, updated_at) values ('min_build', to_jsonb(v_build), now())
  on conflict (key) do update set value = excluded.value, updated_at = now();
  return v_build;
exception when others then
  return null;
end $$;
revoke execute on function private.sync_min_build_from_manifest() from public, anon, authenticated;

select cron.unschedule(jobid) from cron.job where jobname = 'sync_min_build';
select cron.schedule('sync_min_build', '*/10 * * * *', $$select private.sync_min_build_from_manifest()$$);
