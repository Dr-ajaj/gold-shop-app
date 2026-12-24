-- v162 «حدود الأدوات»: how much of a tool a shop gets, not only on / off.
-- Needs v160. First tool: «المعروضات» (categories, pieces, designs).
--
-- * features.limit_keys: what can be limited in a tool (empty = nothing).
-- * shop_feature_limits: one row per shop and tool, written by the developer
--   from the hub. A missing number, or no row at all, = no limit, so nothing
--   changes for a shop until the hub saves numbers.
-- * display_pieces: a new piece over a limit is refused with
--   `feature_limit_reached` (P0001, detail = the number, hint = which one).
--   Only pieces on display count: a sold or deleted one frees its place, and
--   a returned sale always puts its piece back. Lowering a limit removes
--   nothing. Pieces with the same category and name are one design («شكل»).
-- * my_features(): + limits (the app refuses offline too).
--   admin_features(): + limit_keys, limits. New: admin_set_feature_limits.
--
-- The calculation is not touched. Safe to run twice. Not applied
-- automatically and not meant for Dar Dahab.

alter table public.features add column if not exists limit_keys text[] not null default '{}';
update public.features set limit_keys = array['categories', 'pieces', 'designs'] where key = 'display_pieces';

create table if not exists public.shop_feature_limits (
  shop_id uuid not null references public.shops(id) on delete cascade,
  feature text not null references public.features(key) on delete cascade,
  version text check (version ~ '^[a-z][a-z0-9_]{0,39}$'),  -- ready version of the hub; null = the shop's own numbers
  limits jsonb not null default '{}' check (jsonb_typeof(limits) = 'object'),
  updated_at timestamptz not null default now(),
  updated_by text,
  primary key (shop_id, feature)
);
alter table public.shop_feature_limits enable row level security;
revoke all on public.shop_feature_limits from anon, authenticated;

-- null = no limit
create or replace function private.feature_limit(p_shop uuid, p_key text, p_what text)
returns integer language sql stable security definer set search_path = '' as $$
  select (l.limits ->> p_what)::integer from public.shop_feature_limits l
  where l.shop_id = p_shop and l.feature = p_key;
$$;

-- ---------------------------------------------------------------- pieces
create or replace function private.piece_design(p_category text, p_name text)
returns text language sql immutable set search_path = '' as $$
  select p_category || '/' || lower(btrim(regexp_replace(p_name, '\s+', ' ', 'g')));
$$;

create or replace function private.guard_piece_limits() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_new boolean; v_max integer; v_used integer; v_design text := private.piece_design(new.category, new.name);
begin
  if new.deleted_at is not null or new.sale_id is not null then return new; end if;
  if not exists (select 1 from public.shop_feature_limits l where l.shop_id = new.shop_id and l.feature = 'display_pieces') then return new; end if;
  -- same lock as the label number: two devices never pass the limit together
  perform pg_advisory_xact_lock(hashtextextended('piece_number:' || new.shop_id::text, 0));
  if tg_op = 'INSERT' then
    -- an upsert of a row that is already here is checked as an update
    if exists (select 1 from public.display_pieces p where p.id = new.id) then return new; end if;
    v_new := true;
  else
    v_new := old.deleted_at is not null;
    -- back from a deleted or returned sale: always welcome
    if not v_new and old.category = new.category and private.piece_design(old.category, old.name) = v_design then return new; end if;
  end if;

  if v_new then
    v_max := private.feature_limit(new.shop_id, 'display_pieces', 'pieces');
    if v_max is not null then
      select count(*)::int into v_used from public.display_pieces p
      where p.shop_id = new.shop_id and p.id <> new.id and p.deleted_at is null and p.sale_id is null;
      if v_used >= v_max then
        raise exception 'feature_limit_reached' using errcode = 'P0001', detail = v_max::text, hint = 'pieces';
      end if;
    end if;
  end if;

  if v_new or old.category <> new.category then
    v_max := private.feature_limit(new.shop_id, 'display_pieces', 'categories');
    if v_max is not null then
      select count(distinct p.category)::int into v_used from public.display_pieces p
      where p.shop_id = new.shop_id and p.id <> new.id and p.deleted_at is null and p.sale_id is null;
      if v_used >= v_max and not exists (select 1 from public.display_pieces p where p.shop_id = new.shop_id and p.id <> new.id
           and p.deleted_at is null and p.sale_id is null and p.category = new.category) then
        raise exception 'feature_limit_reached' using errcode = 'P0001', detail = v_max::text, hint = 'categories';
      end if;
    end if;
  end if;

  v_max := private.feature_limit(new.shop_id, 'display_pieces', 'designs');
  if v_max is not null then
    select count(distinct private.piece_design(p.category, p.name))::int into v_used from public.display_pieces p
    where p.shop_id = new.shop_id and p.id <> new.id and p.deleted_at is null and p.sale_id is null;
    if v_used >= v_max and not exists (select 1 from public.display_pieces p where p.shop_id = new.shop_id and p.id <> new.id
         and p.deleted_at is null and p.sale_id is null and private.piece_design(p.category, p.name) = v_design) then
      raise exception 'feature_limit_reached' using errcode = 'P0001', detail = v_max::text, hint = 'designs';
    end if;
  end if;
  return new;
end $$;
drop trigger if exists display_pieces_limits on public.display_pieces;
create trigger display_pieces_limits before insert or update on public.display_pieces
  for each row execute function private.guard_piece_limits();

-- ---------------------------------------------------------------- app
-- As in v148, plus `limits`: {"display_pieces": {"pieces": 1000, ...}}.
create or replace function private.my_features()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_shop uuid;
begin
  if (select auth.uid()) is null then raise exception 'not signed in' using errcode = '42501'; end if;
  v_shop := private.caller_shop();
  return jsonb_build_object(
    'shop_id', v_shop,
    'open', coalesce((select jsonb_agg(f.key order by f.sort) from public.features f
                      where v_shop is not null and private.feature_open(v_shop, f.key)), '[]'::jsonb),
    'known', coalesce((select jsonb_agg(f.key order by f.sort) from public.features f), '[]'::jsonb),
    'staff', case when v_shop is null then null else jsonb_build_object(
      'limit', private.staff_limit(v_shop), 'used', private.staff_used(v_shop)) end,
    'limits', coalesce((select jsonb_object_agg(l.feature, l.limits) from public.shop_feature_limits l
                        where l.shop_id = v_shop), '{}'::jsonb),
    'server_time', now());
end $$;

-- ---------------------------------------------------------------- hub
-- As in v148, plus limit_keys and limits ({version, values}) of each tool.
create or replace function private.admin_features(p_shop uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_developer();
  return jsonb_build_object(
    'plan', (select s.plan from public.shops s where s.id = p_shop),
    'full', private.plan_is_full(p_shop),
    'staff', jsonb_build_object('limit', private.staff_limit(p_shop), 'used', private.staff_used(p_shop),
      'custom', coalesce((select s.staff_limit_set from public.shops s where s.id = p_shop), false)),
    'features', coalesce((select jsonb_agg(jsonb_build_object(
        'key', f.key, 'title_ar', f.title_ar, 'released', f.released, 'full_plan', f.full_plan,
        'state', coalesce(o.state, 'auto'), 'note', o.note, 'updated_at', o.updated_at,
        'open', private.feature_open(p_shop, f.key),
        'limit_keys', to_jsonb(f.limit_keys),
        'limits', case when l.shop_id is null then null
                       else jsonb_build_object('version', l.version, 'values', l.limits) end) order by f.sort)
      from public.features f
      left join public.shop_features o on o.shop_id = p_shop and o.feature = f.key
      left join public.shop_feature_limits l on l.shop_id = p_shop and l.feature = f.key), '[]'::jsonb));
end $$;

-- p_limits: {"pieces": 1000, "designs": null}; null or missing = no limit.
create or replace function private.admin_set_feature_limits(p_shop uuid, p_key text, p_version text, p_limits jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_keys text[]; k text; v jsonb; v_clean jsonb := '{}';
begin
  perform private.require_developer();
  if not exists (select 1 from public.shops s where s.id = p_shop) then
    raise exception 'unknown shop' using errcode = '22023'; end if;
  select f.limit_keys into v_keys from public.features f where f.key = p_key;
  if v_keys is null or cardinality(v_keys) = 0 then raise exception 'feature has no limits' using errcode = '22023'; end if;
  if p_limits is null or jsonb_typeof(p_limits) <> 'object' then raise exception 'bad limits' using errcode = '22023'; end if;
  for k, v in select * from jsonb_each(p_limits) loop
    if not k = any (v_keys) then raise exception 'unknown limit' using errcode = '22023', detail = k; end if;
    if jsonb_typeof(v) = 'null' then continue; end if;
    if jsonb_typeof(v) <> 'number' or v::text !~ '^[0-9]{1,6}$' or v::text::integer < 1 then
      raise exception 'bad limit' using errcode = '22023', detail = k; end if;
    v_clean := v_clean || jsonb_build_object(k, v);
  end loop;
  insert into public.shop_feature_limits (shop_id, feature, version, limits, updated_at, updated_by)
  values (p_shop, p_key, p_version, v_clean, now(), (select auth.jwt() ->> 'email'))
  on conflict (shop_id, feature) do update set version = excluded.version, limits = excluded.limits,
    updated_at = now(), updated_by = excluded.updated_by;
  return private.admin_features(p_shop);
end $$;
create or replace function public.admin_set_feature_limits(p_shop uuid, p_key text, p_version text, p_limits jsonb) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_set_feature_limits(p_shop, p_key, p_version, p_limits); $$;

revoke execute on function private.feature_limit(uuid, text, text), private.piece_design(text, text), private.guard_piece_limits()
  from public, anon, authenticated;
revoke execute on function private.my_features(), private.admin_features(uuid),
  private.admin_set_feature_limits(uuid, text, text, jsonb), public.admin_set_feature_limits(uuid, text, text, jsonb) from public, anon;
grant execute on function private.my_features(), private.admin_features(uuid),
  private.admin_set_feature_limits(uuid, text, text, jsonb), public.admin_set_feature_limits(uuid, text, text, jsonb) to authenticated;
