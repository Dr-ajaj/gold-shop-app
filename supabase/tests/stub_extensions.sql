-- For the new-server test only: stand-ins for http, pg_net, pg_cron, Vault and
-- Storage, so that every migration runs as on a new project. Nothing is sent.
create type extensions.http_response as (status integer, content_type varchar, headers text[], content varchar);
create function extensions.http_get(varchar) returns extensions.http_response language sql as $$ select null::extensions.http_response $$;
create function extensions.http_set_curlopt(varchar, varchar) returns boolean language sql as $$ select true $$;
create schema net;
create function net.http_post(url text, body jsonb default '{}', params jsonb default '{}', headers jsonb default '{}', timeout_milliseconds integer default 5000)
returns bigint language sql as $$ select 1::bigint $$;
create schema vault;
create table vault.secrets (id uuid primary key default gen_random_uuid(), name text unique, description text, secret text);
create view vault.decrypted_secrets as select id, name, description, secret as decrypted_secret from vault.secrets;
create function vault.create_secret(text, text default null, text default '') returns uuid language sql as $$
  insert into vault.secrets (secret, name, description) values ($1, $2, $3) returning id $$;
create function vault.update_secret(uuid, text) returns void language sql as $$ update vault.secrets set secret = $2 where id = $1 $$;
create table cron.job (jobid bigserial primary key, jobname text unique, schedule text, command text);
create or replace function cron.schedule(p_name text, p_schedule text, p_command text) returns bigint language sql as $$
  insert into cron.job (jobname, schedule, command) values (p_name, p_schedule, p_command)
  on conflict (jobname) do update set schedule = excluded.schedule, command = excluded.command returning jobid $$;
create function cron.unschedule(bigint) returns boolean language sql as $$ delete from cron.job where jobid = $1 returning true $$;
create function cron.alter_job(job_id bigint, schedule text default null) returns void language sql as $$
  update cron.job set schedule = coalesce(alter_job.schedule, job.schedule) where jobid = job_id $$;
create function cron.unschedule(text) returns boolean language plpgsql as $$ begin
  delete from cron.job where jobname = $1;
  if not found then raise exception 'could not find valid entry for job ''%''', $1; end if;
  return true; end $$;
create schema storage;
create table storage.buckets (id text primary key, name text, public boolean, file_size_limit bigint, allowed_mime_types text[]);
create table storage.objects (id uuid primary key default gen_random_uuid(), bucket_id text, name text, owner uuid, created_at timestamptz default now());
create function storage.foldername(name text) returns text[] language sql immutable as $$ select (string_to_array(name, '/'))[1:array_length(string_to_array(name, '/'), 1) - 1] $$;
alter table storage.objects enable row level security;
grant usage on schema storage to authenticated; grant all on storage.objects to authenticated;
