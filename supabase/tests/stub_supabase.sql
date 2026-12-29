-- Minimal stand-in for what Supabase provides (roles, auth.users, auth.uid(), auth.jwt())
-- so supabase/migrations can be applied to a plain local Postgres. Test use only.
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;
create schema auth;
create table auth.users (id uuid primary key default gen_random_uuid(), email text, email_confirmed_at timestamptz, created_at timestamptz default now(),
  encrypted_password text, updated_at timestamptz default now(),
  -- the rest of what GoTrue keeps per user (v202 writes them for a new account)
  instance_id uuid, aud varchar(255), role varchar(255), raw_app_meta_data jsonb, raw_user_meta_data jsonb,
  confirmation_token varchar(255), recovery_token varchar(255), email_change_token_new varchar(255), email_change varchar(255));
-- Supabase's sign-in identities (one 'email' row per e-mail account).
create table auth.identities (id uuid primary key default gen_random_uuid(), provider_id text not null,
  user_id uuid not null references auth.users (id) on delete cascade, identity_data jsonb not null, provider text not null,
  last_sign_in_at timestamptz, created_at timestamptz, updated_at timestamptz,
  email text generated always as (lower(identity_data ->> 'email')) stored, unique (provider_id, provider));
-- Supabase keeps sessions / refresh tokens here (refresh_tokens.user_id is varchar there too).
create table auth.sessions (id uuid primary key default gen_random_uuid(), user_id uuid not null);
create table auth.refresh_tokens (id bigserial primary key, token text, user_id varchar(255), session_id uuid);
-- Supabase installs pgcrypto in the extensions schema.
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;
create function auth.jwt() returns jsonb language sql stable as $$ select nullif(current_setting('request.jwt.claims', true), '')::jsonb $$;
create table auth.mfa_factors (id uuid primary key default gen_random_uuid(), user_id uuid not null, status text not null);
create function auth.uid() returns uuid language sql stable as $$ select nullif(auth.jwt() ->> 'sub', '')::uuid $$;
grant usage on schema auth to anon, authenticated;
grant execute on all functions in schema auth to anon, authenticated;
grant usage on schema public to anon, authenticated;
alter default privileges in schema public grant all on tables to anon, authenticated;
-- pg_cron is not available locally: just enough of its schema for migrations
-- that schedule a job or read its run log (v141). Nothing runs.
create schema if not exists cron;
create table if not exists cron.job_run_details (runid bigserial primary key, end_time timestamptz);
create or replace function cron.schedule(p_name text, p_schedule text, p_command text) returns bigint
language sql as $$ select 1::bigint $$;
