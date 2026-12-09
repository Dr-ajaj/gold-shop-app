// TEMPORARY read-only probe (2026-12-09): measures the shop DB size per table.
// Deployed, called once and DELETED by .github/workflows/db-size-probe.yml.
// Auth: x-probe-key whose sha256 equals KEY_HASH (a random key made per run).
// Runs a fixed SELECT inside a READ ONLY transaction; takes no SQL from outside.
import postgres from "npm:postgres@3.4.5";
const KEY_HASH = "__KEY_HASH__";
const sql = postgres(Deno.env.get("SUPABASE_DB_URL")!, { prepare: false, max: 1 });
async function sha(s: string) {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
Deno.serve(async (req) => {
  const k = req.headers.get("x-probe-key") ?? "";
  if (!k || (await sha(k)) !== KEY_HASH) return new Response("unauthorized", { status: 401 });
  const out = await sql.begin("read only", async (t) => {
    const db = await t`select pg_database_size(current_database())::bigint as bytes`;
    const schemas = await t`select n.nspname as schema, sum(pg_total_relation_size(c.oid))::bigint as bytes
      from pg_class c join pg_namespace n on n.oid = c.relnamespace where c.relkind in ('r','m','t')
      group by 1 order by 2 desc`;
    const tables = await t`select n.nspname as schema, c.relname as tbl, pg_total_relation_size(c.oid)::bigint as bytes,
      c.reltuples::bigint as approx_rows from pg_class c join pg_namespace n on n.oid = c.relnamespace
      where c.relkind in ('r','m') order by 3 desc limit 40`;
    const snaps = await t`select count(*)::int as n, min(taken_at) as first, max(taken_at) as last from public.price_snapshots`;
    return { db: db[0], schemas, tables, price_snapshots: snaps[0] } as Record<string, unknown>;
  });
  const opt = async (q: () => Promise<unknown[]>) => { try { return (await q())[0]; } catch (e) { return { error: String(e).slice(0, 200) }; } };
  out.price_fetch_log = await opt(() => sql`select count(*)::int as n, min(at) as first from public.price_fetch_log`);
  out.cron_runs = await opt(() => sql`select count(*)::int as n, min(start_time) as first from cron.job_run_details`);
  out.net_responses = await opt(() => sql`select count(*)::int as n from net._http_response`);
  return new Response(JSON.stringify(out, (_k, v) => typeof v === "bigint" ? v.toString() : v), {
    headers: { "Content-Type": "application/json" } });
});
