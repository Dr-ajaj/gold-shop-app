-- v184 «حارس الغلط», «رسالة نهاية اليوم», «الرجوع للنسخة السابقة».
--
-- 1. Two switches, open for every shop until the hub closes them.
-- 2. The owner's own choice (on/off, hour). Once a day, at that hour (Riyadh),
--    one push to the owner's devices: today's sales and the cash drawer. It
--    only adds up what is stored (sales, cash_closes); no calculation changes.
-- 3. app_config.web_skip_build: the hub names a published web build this shop
--    should not use; its web app then opens the one kept before it. Publishing
--    a newer build ends that by itself.
-- Deletes nothing. Safe to run twice. Not applied automatically.

insert into public.features (key, title_ar, released, always_open, full_plan, sort) values
  ('entry_guard', 'تنبيه السعر والوزن', true, true, false, 122),
  ('day_summary', 'رسالة نهاية اليوم للمالك', true, true, false, 123)
on conflict (key) do nothing;

create table if not exists public.day_summary (
  shop_id uuid primary key references public.shops(id) on delete cascade,
  enabled boolean not null default true,
  hour int not null default 22 check (hour between 0 and 23),
  last_day date,
  updated_at timestamptz not null default now()
);
alter table public.day_summary enable row level security;
revoke all on public.day_summary from anon, authenticated;

create or replace function private.day_summary_owner(p_shop uuid) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.members m where m.shop_id = p_shop and m.user_id = (select auth.uid())
                   and m.role = 'owner' and m.active and not m.blocked_by_developer) then
    raise exception 'owner only' using errcode = '42501';
  end if;
end $$;

create or replace function private.day_summary_get(p_shop uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare r public.day_summary;
begin
  perform private.day_summary_owner(p_shop);
  select * into r from public.day_summary where shop_id = p_shop;
  return jsonb_build_object('enabled', coalesce(r.enabled, true), 'hour', coalesce(r.hour, 22));
end $$;

create or replace function private.day_summary_set(p_shop uuid, p_enabled boolean, p_hour int) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.day_summary_owner(p_shop);
  if p_enabled is null or p_hour is null or p_hour < 0 or p_hour > 23 then
    raise exception 'bad value' using errcode = '22023';
  end if;
  insert into public.day_summary (shop_id, enabled, hour) values (p_shop, p_enabled, p_hour)
  on conflict (shop_id) do update set enabled = excluded.enabled, hour = excluded.hour, updated_at = now();
  return private.day_summary_get(p_shop);
end $$;

-- The words of one day. Money is stored in dollars; Saudi shops see riyals at
-- the fixed peg the app itself uses.
create or replace function private.day_summary_text(p_shop uuid, p_day date) returns text
language plpgsql stable security definer set search_path = '' as $$
declare n int; w numeric; usd numeric; diff numeric; keys int; other boolean; t text;
begin
  select count(*), coalesce(sum(s.weight), 0), coalesce(sum(s.received_usd), 0) into n, w, usd
    from public.sales s
   where s.shop_id = p_shop and s.date = p_day and s.deleted_at is null and s.returned_at is null;
  t := case when n = 0 then 'لا توجد مبيعات اليوم'
       else 'المبيعات: ' || n || ' · الوزن: ' || to_char(w, 'FM999999990.00') || ' جم'
            || ' · المستلم: ' || to_char(usd * 3.75, 'FM999999990.00') || ' ر.س' end;
  if private.feature_open(p_shop, 'cashbox') then
    -- Only the riyal drawers that were counted.
    select count(*), coalesce(sum((c.counted ->> k)::numeric - coalesce((c.expected ->> k)::numeric, 0)), 0)
      into keys, diff
      from (select * from public.cash_closes where shop_id = p_shop and date = p_day
             order by created_at desc limit 1) c, jsonb_object_keys(c.counted) k
     where k like '%\_sar';
    select exists (select 1
      from (select * from public.cash_closes where shop_id = p_shop and date = p_day
             order by created_at desc limit 1) c, jsonb_object_keys(c.counted) k
     where k not like '%\_sar'
       and abs((c.counted ->> k)::numeric - coalesce((c.expected ->> k)::numeric, 0)) >= 0.01) into other;
    t := t || E'\n' || 'الصندوق: ' || case
      when not exists (select 1 from public.cash_closes where shop_id = p_shop and date = p_day) then 'لم يُغلق اليوم'
      when diff <= -0.01 then 'ناقص ' || to_char(-diff, 'FM999999990.00') || ' ر.س'
      when diff >= 0.01 then 'زائد ' || to_char(diff, 'FM999999990.00') || ' ر.س'
      when other then 'يوجد فرق بعملة أخرى'
      else 'مطابق' end;
  end if;
  return t;
end $$;

-- Every hour: the shops whose hour it is now and that were not told today.
create or replace function private.send_day_summaries(p_now timestamptz default now()) returns int
language plpgsql security definer set search_path = '' as $$
declare url text; secret text; shop text; toks jsonb; r record; sent int := 0;
  local_now timestamp := p_now at time zone 'Asia/Riyadh';
  today date := (p_now at time zone 'Asia/Riyadh')::date;
begin
  select decrypted_secret into url from vault.decrypted_secrets where name = 'hub_push_url';
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'hub_push_secret';
  select decrypted_secret into shop from vault.decrypted_secrets where name = 'hub_push_shop';
  if url is null or secret is null or shop is null then return 0; end if;
  for r in
    select s.id from public.shops s left join public.day_summary d on d.shop_id = s.id
     where coalesce(d.enabled, true) and coalesce(d.hour, 22) = extract(hour from local_now)::int
       and d.last_day is distinct from today and private.feature_open(s.id, 'day_summary')
  loop
    begin
      select jsonb_agg(t.token) into toks from public.push_tokens t
        join public.members m on m.user_id = t.user_id and m.shop_id = t.shop_id
       where t.shop_id = r.id and m.role = 'owner' and m.active and not m.blocked_by_developer;
      continue when toks is null;
      insert into public.day_summary (shop_id, last_day) values (r.id, today)
      on conflict (shop_id) do update set last_day = excluded.last_day;
      perform net.http_post(
        url := url,
        headers := jsonb_build_object('Content-Type', 'application/json', 'x-shop-secret', secret),
        body := jsonb_build_object('shop', shop, 'kind', 'notify', 'to', 'shop', 'title', 'ملخص اليوم',
          'text', left(private.day_summary_text(r.id, today), 180), 'tokens', toks),
        timeout_milliseconds := 10000);
      sent := sent + 1;
    exception when others then
      null; -- one shop's trouble never stops the others
    end;
  end loop;
  return sent;
end $$;

-- ---------- web: open the previous build ----------
create or replace function private.web_channel() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('skip',
    coalesce((select (c.value #>> '{}')::int from public.app_config c where c.key = 'web_skip_build'), 0));
$$;

-- p_build: the published build to leave; 0 = back to the published one.
create or replace function private.admin_set_web_skip(p_build int) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_developer();
  if p_build is null or p_build < 0 then raise exception 'bad value' using errcode = '22023'; end if;
  insert into public.app_config (key, value, updated_at) values ('web_skip_build', to_jsonb(p_build), now())
  on conflict (key) do update set value = excluded.value, updated_at = now();
  return private.web_channel();
end $$;

create or replace function public.day_summary_get(p_shop uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.day_summary_get(p_shop); $$;
create or replace function public.day_summary_set(p_shop uuid, p_enabled boolean, p_hour int) returns jsonb
language sql security invoker set search_path = '' as $$ select private.day_summary_set(p_shop, p_enabled, p_hour); $$;
create or replace function public.admin_set_web_skip(p_build int) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_set_web_skip(p_build); $$;
-- Read before sign-in: it only says which of the two builds to open.
create or replace function public.web_channel() returns jsonb
language sql security definer set search_path = '' as $$ select private.web_channel(); $$;

revoke execute on function private.day_summary_owner(uuid), private.day_summary_text(uuid, date),
  private.send_day_summaries(timestamptz), private.web_channel() from public, anon, authenticated;
revoke execute on function private.day_summary_get(uuid), private.day_summary_set(uuid, boolean, int),
  private.admin_set_web_skip(int) from public, anon;
grant execute on function private.day_summary_get(uuid), private.day_summary_set(uuid, boolean, int),
  private.admin_set_web_skip(int) to authenticated;
revoke execute on function public.day_summary_get(uuid), public.day_summary_set(uuid, boolean, int),
  public.admin_set_web_skip(int) from public, anon;
grant execute on function public.day_summary_get(uuid), public.day_summary_set(uuid, boolean, int),
  public.admin_set_web_skip(int) to authenticated;
revoke execute on function public.web_channel() from public;
grant execute on function public.web_channel() to anon, authenticated;

do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'cron') then
    perform cron.schedule('day-summary-hourly', '0 * * * *', 'select private.send_day_summaries()');
  end if;
end $$;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 184 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
