// TEMPORARY (2026-12-10): applies ONE migration file to this shop's database,
// in a single transaction, then reports what exists. Deployed, called once and
// DELETED by .github/workflows/apply-migration.yml.
// Auth: x-key whose sha256 equals KEY_HASH (random per run). Takes no SQL from
// the request: the file is baked in at deploy time.
import postgres from "npm:postgres@3.4.5";
const KEY_HASH = "__KEY_HASH__";
import MIGRATION from "./migration.ts";
const sql = postgres(Deno.env.get("SUPABASE_DB_URL")!, { prepare: false, max: 1 });
async function sha(s: string) {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
Deno.serve(async (req) => {
  const k = req.headers.get("x-key") ?? "";
  if (!k || (await sha(k)) !== KEY_HASH) return new Response("unauthorized", { status: 401 });
  try {
    await sql.begin(async (t) => { await t.unsafe(MIGRATION); });
  } catch (e) {
    return new Response(JSON.stringify({ applied: false, error: String(e) }), { status: 500 });
  }
  const fns = await sql`select p.proname, n.nspname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where p.proname in ('register_device','admin_devices','admin_set_device_block','device_blocked','support_send','support_thread','admin_support_inbox','admin_support_reply') order by 2, 1`;
  const tables = await sql`select table_name from information_schema.tables where table_schema = 'public' and table_name in ('client_devices','support_messages')`;
  const members = await sql`select count(*)::int as n from public.members where active`;
  const size = await sql`select pg_database_size(current_database())::bigint as bytes`;
  return new Response(JSON.stringify({ applied: true, fns, tables, members: members[0].n, size: String(size[0].bytes) },
    (_k, v) => typeof v === "bigint" ? v.toString() : v), { headers: { "Content-Type": "application/json" } });
});
