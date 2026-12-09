// TEMPORARY (2026-12-09): applies ONE migration file to this shop's database,
// in a single transaction, then reports what exists. Deployed, called once and
// DELETED by .github/workflows/apply-migration.yml.
// Auth: x-key whose sha256 equals KEY_HASH (random per run). Takes no SQL from
// the request: the file is baked in at deploy time.
import postgres from "npm:postgres@3.4.5";
const KEY_HASH = "__KEY_HASH__";
const MIGRATION = await Deno.readTextFile(new URL("./migration.sql", import.meta.url));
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
    where p.proname like 'storage_%' or p.proname = 'require_owner_or_developer' order by 2, 1`;
  const cfg = await sql`select key, value from public.app_config where key like 'storage_%'`;
  const jobs = await sql`select jobname, schedule from cron.job order by jobid`;
  const size = await sql`select pg_database_size(current_database())::bigint as bytes`;
  return new Response(JSON.stringify({ applied: true, fns, cfg, jobs, size: String(size[0].bytes) },
    (_k, v) => typeof v === "bigint" ? v.toString() : v), { headers: { "Content-Type": "application/json" } });
});
