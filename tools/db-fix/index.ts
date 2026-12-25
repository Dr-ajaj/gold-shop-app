// TEMPORARY: applies v169 only (approved by the developer 2026-12-25) to Dar Dahab.
// Deployed, called once and DELETED by .github/workflows/db-fix.yml.
import postgres from "npm:postgres@3.4.5";
const KEY_HASH = "__KEY_HASH__";
const FIX = ["-- v169: what changed since the last sync. A device used to download every row\n-- of the shop every 30 seconds; it now asks sync_changes() and fetches only the\n-- records listed there. Adds triggers only: no table or number of the shop\n-- changes, and an app without it keeps the full download.\ncreate table if not exists private.sync_state (\n  shop_id uuid primary key references public.shops(id) on delete cascade,\n  rev bigint not null default 0\n);\ncreate table if not exists private.sync_changes (\n  shop_id uuid not null references public.shops(id) on delete cascade,\n  tbl text not null,\n  row_id uuid not null,\n  rev bigint not null,\n  primary key (shop_id, tbl, row_id)\n);\ncreate index if not exists sync_changes_rev_idx on private.sync_changes (shop_id, rev);\n\n-- One number per shop, up by one per transaction. Runs at commit (deferred), so\n-- the row of sync_state is the last lock a transaction takes: no deadlocks, and\n-- a device that saw number N has nothing below N still on its way.\n-- Arguments: name to record under, column holding the record's id ('' = the\n-- table is read as a whole).\ncreate or replace function private.note_change() returns trigger\nlanguage plpgsql security definer set search_path = '' as $$\ndeclare\n  r jsonb := case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end;\n  v_shop uuid := (r->>'shop_id')::uuid;\n  v_id uuid := coalesce(nullif(r->>tg_argv[1], '')::uuid, '00000000-0000-0000-0000-000000000000');\n  v_mine text := coalesce(current_setting('app.sync_rev', true), '');\n  v_rev bigint;\nbegin\n  if split_part(v_mine, ' ', 1) = v_shop::text then\n    v_rev := split_part(v_mine, ' ', 2)::bigint;\n  else\n    -- The shop itself is being deleted: nothing to note.\n    if not exists (select 1 from public.shops s where s.id = v_shop) then return null; end if;\n    insert into private.sync_state as s (shop_id, rev) values (v_shop, 1)\n      on conflict (shop_id) do update set rev = s.rev + 1 returning s.rev into v_rev;\n    perform set_config('app.sync_rev', v_shop::text || ' ' || v_rev, true);\n  end if;\n  insert into private.sync_changes as c (shop_id, tbl, row_id, rev) values (v_shop, tg_argv[0], v_id, v_rev)\n    on conflict (shop_id, tbl, row_id) do update set rev = excluded.rev where c.rev <> excluded.rev;\n  return null;\nend $$;\nrevoke all on function private.note_change() from public;\n\n-- A later migration that adds a synced table calls this for it. A table without\n-- it is still downloaded whole.\ncreate or replace function private.sync_track(p_table text, p_as text default null, p_id text default 'id') returns void\nlanguage plpgsql set search_path = '' as $$\nbegin\n  if to_regclass('public.' || quote_ident(p_table)) is null then return; end if;\n  execute format('drop trigger if exists zz_sync_note on public.%I', p_table);\n  execute format('create constraint trigger zz_sync_note after insert or update or delete on public.%I\n    deferrable initially deferred for each row execute function private.note_change(%L, %L)', p_table, coalesce(p_as, p_table), p_id);\nend $$;\nrevoke all on function private.sync_track(text, text, text) from public;\n\nselect private.sync_track(t) from unnest(array['sales', 'purchases', 'customers', 'debt_payments', 'customer_debts',\n  'expenses', 'cash_closes', 'members', 'scrap_purchases', 'workshops', 'workshop_moves', 'shop_orders']) t;\nselect private.sync_track('sale_payments', 'sales', 'sale_id'); -- payments are read with their sale\nselect private.sync_track(t, null, '') from unnest(array['shop_settings', 'stock_opening', 'price_snapshots']) t;\n\n-- {rev, scope, tables, full, ids: {table: [id, \u2026]}}, or null for an account\n-- that may not read this shop. `scope` changes when what the account may see\n-- does (its role, and the day: \u00absales\u00bb sees today only); `full` = read all.\ncreate or replace function public.sync_changes(p_shop uuid, p_since bigint default null) returns jsonb\nlanguage plpgsql stable security definer set search_path = '' as $$\ndeclare\n  v_roles text[]; v_rev bigint; v_full boolean; v_ids jsonb := '{}';\nbegin\n  select array_agg(x order by x) into v_roles\n    from unnest(array['owner', 'manager', 'sales', 'viewer']) x where private.has_role(p_shop, array[x]);\n  if v_roles is null then return null; end if;\n  select coalesce((select s.rev from private.sync_state s where s.shop_id = p_shop), 0) into v_rev;\n  -- A number above ours: this server was put back from an older copy.\n  v_full := p_since is null or p_since > v_rev\n    or (select count(*) from (select 1 from private.sync_changes c where c.shop_id = p_shop and c.rev > p_since limit 1001) x) > 1000;\n  if not v_full then\n    select coalesce(jsonb_object_agg(t.tbl, t.ids), '{}') into v_ids from (\n      select c.tbl, jsonb_agg(c.row_id) ids from private.sync_changes c\n      where c.shop_id = p_shop and c.rev > p_since group by c.tbl) t;\n  end if;\n  return jsonb_build_object('rev', v_rev, 'full', v_full, 'ids', v_ids,\n    'scope', array_to_string(v_roles, ',') || ' ' || (now() at time zone 'Asia/Damascus')::date,\n    'tables', (select coalesce(jsonb_agg(c.relname), '[]') from pg_catalog.pg_trigger t\n      join pg_catalog.pg_class c on c.oid = t.tgrelid where t.tgname = 'zz_sync_note'));\nend $$;\nrevoke all on function public.sync_changes(uuid, bigint) from public, anon;\ngrant execute on function public.sync_changes(uuid, bigint) to authenticated;\n\ncreate or replace function public.server_version() returns int\nlanguage sql immutable set search_path = '' as $$ select 169 $$;\nrevoke all on function public.server_version() from public, anon;\ngrant execute on function public.server_version() to authenticated;\n"];
const TABLES = ["sales","sale_payments","purchases","scrap_purchases","expenses","customers","customer_debts","debt_payments","cash_closes"];
const sql = postgres(Deno.env.get("SUPABASE_DB_URL")!, { prepare: false, max: 1 });
async function sha(s: string) {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
Deno.serve(async (req) => {
  const k = req.headers.get("x-probe-key") ?? "";
  if (!k || (await sha(k)) !== KEY_HASH) return new Response("unauthorized", { status: 401 });
  try {
    const out = await sql.begin(async (t) => {
      await t.unsafe("set local lock_timeout = '5s'");
      const has = (await t.unsafe(`select to_regprocedure('public.sync_changes(uuid,bigint)') is not null s,
        public.server_version() v`))[0];
      if (has.s) return { result: "already fixed" };
      if (has.v !== 168) return { result: "not applied: live differs " + has.v };
      // Rows and content (without the new columns) must be the same after.
      const NEW = "'{deleted_at,pay_method,pay_currency,pay_rate}'::text[]";
      const print = async () => {
        const o: Record<string, string> = {};
        for (const x of TABLES) {
          const r = (await t.unsafe(`select count(*)::int n, md5(coalesce(string_agg(h, '' order by h), '')) m
            from (select md5((to_jsonb(x) - ${NEW})::text) h from public.${x} x) y`))[0];
          o[x] = r.n + ":" + r.m;
        }
        return o;
      };
      // What the owner sees through the access rules.
      const owner = (await t.unsafe(`select user_id, shop_id from public.members where role = 'owner' and active limit 1`))[0];
      if (!owner) throw new Error("no owner");
      const seen = async () => {
        await t`select set_config('request.jwt.claims', ${JSON.stringify({ sub: owner.user_id, role: "authenticated", aal: "aal1" })}, true)`;
        await t.unsafe("set local role authenticated");
        const o: Record<string, number> = {};
        for (const x of TABLES) o[x] = (await t.unsafe(`select count(*)::int n from public.${x}`))[0].n;
        await t.unsafe("reset role");
        return o;
      };
      const a = await print(), sa = await seen();
      for (const f of FIX) await t.unsafe(f);
      const b = await print(), sb = await seen();
      if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error("rows changed");
      if (JSON.stringify(sa) !== JSON.stringify(sb)) throw new Error("owner sees something else");
      const v = (await t.unsafe("select public.server_version() v"))[0].v;
      // A touched sale shows in sync_changes; the touch itself is rolled back.
      let noted = false;
      try {
        await t.savepoint(async (p) => {
          const x = (await p.unsafe(`update public.sales set created_at = created_at
            where id = (select id from public.sales where shop_id = '${owner.shop_id}' limit 1) returning id`))[0];
          await p.unsafe("set constraints all immediate");
          await p`select set_config('request.jwt.claims', ${JSON.stringify({ sub: owner.user_id, role: "authenticated", aal: "aal1" })}, true)`;
          await p.unsafe("set local role authenticated");
          const c = (await p.unsafe(`select public.sync_changes('${owner.shop_id}', 0) c`))[0].c;
          noted = !x || (c.full === false && c.ids.sales.includes(x.id));
          throw new Error("undo");
        });
      } catch (e) {
        if (!String(e).includes("undo")) throw e;
      }
      if (!noted) throw new Error("change not noted");
      if (JSON.stringify(await print()) !== JSON.stringify(a)) throw new Error("rows changed by check");
      return { result: "applied", version: v, same_rows: true, owner_view_same: true, change_noted: true };
    });
    return Response.json(out);
  } catch (e) {
    return Response.json({ result: "failed", error: String(e).slice(0, 300) });
  }
});
