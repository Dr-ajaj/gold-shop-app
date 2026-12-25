// TEMPORARY: applies v170 only (approved by the developer 2026-12-25) to Dar Dahab.
// Deployed, called once and DELETED by .github/workflows/db-fix.yml.
import postgres from "npm:postgres@3.4.5";
const KEY_HASH = "__KEY_HASH__";
const FIX = ["-- v170: \u00ab\u062a\u0633\u062c\u064a\u0644 \u0627\u0644\u062e\u0631\u0648\u062c \u0645\u0646 \u0643\u0644 \u0627\u0644\u0623\u062c\u0647\u0632\u0629\u00bb for the shop owner, and a live\n-- \u00ab\u0622\u062e\u0631 \u0638\u0647\u0648\u0631\u00bb per device. Deleting the auth session stops the refresh token;\n-- the app asks device_ping() and signs itself out without waiting for that.\n\n-- False = this session was signed out. Also keeps the device's last_seen fresh.\ncreate or replace function private.device_ping() returns boolean\nlanguage plpgsql security definer set search_path = '' as $$\ndeclare s uuid := private.session_id(); u uuid := (select auth.uid());\nbegin\n  if u is null then raise exception 'not signed in' using errcode = '42501'; end if;\n  if s is null then return true; end if;\n  if not exists (select 1 from auth.sessions x where x.id = s and x.user_id = u) then return false; end if;\n  update public.client_devices d set last_seen = now() from public.client_sessions c\n  where c.session_id = s and c.user_id = u and d.device_id = c.device_id and d.user_id = u;\n  return true;\nend $$;\n\n-- Every member of the shop, on every device, except the session asking.\n-- The developer's sessions are never the owner's to end.\ncreate or replace function private.owner_sign_out_all(p_shop uuid) returns jsonb\nlanguage plpgsql security definer set search_path = '' as $$\nbegin\n  perform private.require_shop_owner(p_shop);\n  if private.session_id() is null then raise exception 'no session' using errcode = '42501'; end if;\n  delete from auth.sessions s\n  using public.members m\n  where m.shop_id = p_shop and m.user_id = s.user_id\n    and not private.is_developer_email(m.email)\n    and s.id <> private.session_id();\n  return private.devices_json(p_shop);\nend $$;\n\nrevoke execute on function private.device_ping(), private.owner_sign_out_all(uuid) from public, anon;\ngrant execute on function private.device_ping(), private.owner_sign_out_all(uuid) to authenticated;\n\ncreate or replace function public.device_ping() returns boolean\nlanguage sql security invoker set search_path = '' as $$ select private.device_ping(); $$;\ncreate or replace function public.owner_sign_out_all(p_shop uuid) returns jsonb\nlanguage sql security invoker set search_path = '' as $$ select private.owner_sign_out_all(p_shop); $$;\nrevoke execute on function public.device_ping(), public.owner_sign_out_all(uuid) from public, anon;\ngrant execute on function public.device_ping(), public.owner_sign_out_all(uuid) to authenticated;\nnotify pgrst, 'reload schema';\n\ncreate or replace function public.server_version() returns int\nlanguage sql immutable set search_path = '' as $$ select 170 $$;\n"];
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
      const has = (await t.unsafe(`select to_regprocedure('public.device_ping()') is not null s, to_regclass('public.shop_device_rules') is not null r, public.server_version() v`))[0];
      if (has.s) return { result: "already fixed" };
      if (!has.r || has.v !== 169) return { result: "not applied: live differs " + has.v };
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
      // The owner's live sessions must stay after the check of the new call.
      await t`select set_config('request.jwt.claims', ${JSON.stringify({ sub: owner.user_id, role: "authenticated", aal: "aal1" })}, true)`;
      await t.unsafe("set local role authenticated");
      const ping = (await t.unsafe("select public.device_ping() p"))[0].p;
      await t.unsafe("reset role");
      if (ping !== true) throw new Error("ping");
      const v = (await t.unsafe("select public.server_version() v"))[0].v;
      return { result: "applied", version: v, same_rows: true, owner_view_same: true };
    });
    return Response.json(out);
  } catch (e) {
    return Response.json({ result: "failed", error: String(e).slice(0, 300) });
  }
});
