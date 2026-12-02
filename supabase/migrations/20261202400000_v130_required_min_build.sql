-- Required vs optional releases: the release workflow now writes "min_build"
-- into latest.json (the new build for a REQUIRED «إجباري» release, the
-- previous min_build for an OPTIONAL «عادي» one). pg_cron copies min_build
-- (fallback: "build", for manifests published before this change) into
-- app_config.min_build, so optional releases no longer refuse writes (GS426)
-- from older builds. Still never lowers min_build.
-- Replaces the function of 20261202100000_auto_min_build_from_manifest.sql;
-- the sync_min_build cron job keeps calling it by name.
create or replace function private.sync_min_build_from_manifest() returns integer
language plpgsql security definer set search_path = '' as $$
declare v_url text; r extensions.http_response; v_doc jsonb; v_build integer;
begin
  select c.value #>> '{}' into v_url from public.app_config c where c.key = 'manifest_url';
  if v_url is null then return null; end if;
  perform extensions.http_set_curlopt('CURLOPT_TIMEOUT', '10');
  select * into r from extensions.http_get(v_url || '?t=' || extract(epoch from now())::bigint);
  if r.status <> 200 then return null; end if;
  v_doc := r.content::jsonb;
  v_build := coalesce(
    nullif(v_doc ->> 'min_build', '')::integer,
    nullif(v_doc ->> 'build', '')::integer
  );
  if v_build is null or v_build <= private.min_build() then return private.min_build(); end if;
  insert into public.app_config (key, value, updated_at) values ('min_build', to_jsonb(v_build), now())
  on conflict (key) do update set value = excluded.value, updated_at = now();
  return v_build;
exception when others then
  return null;
end $$;
revoke execute on function private.sync_min_build_from_manifest() from public, anon, authenticated;
