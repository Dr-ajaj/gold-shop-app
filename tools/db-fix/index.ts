// TEMPORARY: applies v156 (approved by the developer 2026-12-24) to Dar Dahab.
// Deployed, called once and DELETED by .github/workflows/db-fix.yml. Replaces
// private.has_role() only, and only if the live one is the expected old version.
import postgres from "npm:postgres@3.4.5";
const KEY_HASH = "__KEY_HASH__";
const OLD = "8a8539a87bdf7af96e2d9adf9837d358"; // md5 of the body, spaces removed
const FIX = "-- v156 (2026-12-24, approved by the developer): a blocked device could still\n-- read and write. v142 added device_blocked() to is_member() only, while the\n-- RLS policies (and require_owner) check has_role(). Same check here.\n-- The check is written inline (same rule as device_blocked) because has_role\n-- runs once per row: a nested function call made big reads much slower.\n-- Server only, no app change; safe to paste twice.\ncreate or replace function private.has_role(p_shop uuid, p_roles text[])\nreturns boolean language sql stable security definer set search_path = '' as $$\n  select exists (select 1 from public.members m\n    where m.shop_id = p_shop and m.user_id = (select auth.uid()) and m.active\n      and not m.blocked_by_developer and private.member_in_date(m.access_until)\n      and m.role = any (p_roles))\n    and private.license_ok(p_shop)\n    and (not exists (select 1 from public.client_sessions c\n           join public.client_devices d on d.device_id = c.device_id\n           where c.session_id = private.session_id() and d.blocked)\n         or private.is_developer());\n$$;\n";
const STATE = `select md5(regexp_replace(prosrc, '\\s+', '', 'g')) m, prosrc ~ 'client_devices' fixed,
  to_regprocedure('private.device_blocked()') is not null devices,
  (select count(*)::int from public.client_devices where blocked) blocked
  from pg_proc where oid = 'private.has_role(uuid,text[])'::regprocedure`;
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
      const before = (await t.unsafe(STATE))[0];
      if (before.fixed) return { result: "already fixed", blocked: before.blocked };
      if (!before.devices) return { result: "not applied: no device blocking on this server" };
      if (before.m !== OLD) return { result: "not applied: live function differs", md5: before.m };
      await t.unsafe(FIX);
      if (!(await t.unsafe(STATE))[0].fixed) throw new Error("fix not visible");
      return { result: "applied", blocked: before.blocked };
    });
    return Response.json(out);
  } catch (e) {
    return Response.json({ result: "failed", error: String(e).slice(0, 200) });
  }
});
