-- Dar Dahab only: the hub's switches work on its app. NOT a migration: new
-- servers get this from v172 + v180 (branch claude/saudi-base).
-- Paste in the SQL editor of Dar Dahab's server after the owner's yes.
--
-- 1. «مفتوح» in the hub opens the tool even while it is not released there
--    (until now it was ignored). «مغلق» and «حسب الخطة» do what they did.
-- 2. Nothing changes in the shop on the day this runs: a tool that was marked
--    «مفتوح» but stayed closed goes back to closed («مغلق»), and is opened from the hub
--    when wanted.
-- 3. An open app sees a pressed switch at its next sync.
--
-- Deletes nothing. Safe to run twice. The profit calculation is not touched.
begin;
do $$ begin
  if exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'features' and column_name = 'always_open') then
    raise exception 'this server already has the newer switches (v172/v180): nothing to do';
  end if;
end $$;

create temp table before_ on commit drop as
  select s.id shop, f.key, private.feature_open(s.id, f.key) was
  from public.shops s cross join public.features f;

-- Marked open but closed in the app until today: keep it closed.
update public.shop_features o set state = 'off', note = 'كان مقفولاً في التطبيق قبل ربط المفاتيح', updated_at = now()
  from public.features f
  where f.key = o.feature and not f.released and o.state = 'on'
    and coalesce(pg_catalog.obj_description('private.feature_open(uuid,text)'::regprocedure), '') <> 'hub switch wins';

create or replace function private.feature_open(p_shop uuid, p_key text)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((
    select case
      when o.state is not null then o.state = 'on'
      when not f.released then false
      else f.full_plan and private.plan_is_full(p_shop)
    end
    from public.features f
    left join public.shop_features o on o.shop_id = p_shop and o.feature = f.key
    where f.key = p_key), false);
$$;
comment on function private.feature_open(uuid, text) is 'hub switch wins';

-- As in v169; the scope also says which tools are open.
create or replace function public.sync_changes(p_shop uuid, p_since bigint default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_roles text[]; v_rev bigint; v_full boolean; v_ids jsonb := '{}';
begin
  select array_agg(x order by x) into v_roles
    from unnest(array['owner', 'manager', 'sales', 'viewer']) x where private.has_role(p_shop, array[x]);
  if v_roles is null then return null; end if;
  select coalesce((select s.rev from private.sync_state s where s.shop_id = p_shop), 0) into v_rev;
  -- A number above ours: this server was put back from an older copy.
  v_full := p_since is null or p_since > v_rev
    or (select count(*) from (select 1 from private.sync_changes c where c.shop_id = p_shop and c.rev > p_since limit 1001) x) > 1000;
  if not v_full then
    select coalesce(jsonb_object_agg(t.tbl, t.ids), '{}') into v_ids from (
      select c.tbl, jsonb_agg(c.row_id) ids from private.sync_changes c
      where c.shop_id = p_shop and c.rev > p_since group by c.tbl) t;
  end if;
  return jsonb_build_object('rev', v_rev, 'full', v_full, 'ids', v_ids,
    'scope', array_to_string(v_roles, ',') || ' ' || (now() at time zone 'Asia/Damascus')::date
      || ' ' || md5(coalesce((select string_agg(f.key, ',' order by f.key) from public.features f where private.feature_open(p_shop, f.key)), '')),
    'tables', (select coalesce(jsonb_agg(c.relname), '[]') from pg_catalog.pg_trigger t
      join pg_catalog.pg_class c on c.oid = t.tgrelid where t.tgname = 'zz_sync_note'));
end $$;
revoke all on function public.sync_changes(uuid, bigint) from public, anon;
grant execute on function public.sync_changes(uuid, bigint) to authenticated;

-- Stop and undo everything if any tool would open or close today.
do $$ begin
  if exists (select 1 from before_ b where b.was is distinct from private.feature_open(b.shop, b.key)) then
    raise exception 'a tool would change: nothing was applied';
  end if;
end $$;
commit;

select f.title_ar as "الأداة",
       case when private.feature_open(s.id, f.key) then 'مفتوحة' else 'مغلقة' end as "حالها الآن في المحل"
from public.shops s cross join public.features f order by f.sort;
