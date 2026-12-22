// TEMPORARY read-only health check (approved by the developer 2026-12-22).
// Deployed, called once and DELETED by .github/workflows/db-check.yml.
// Fixed SELECTs, each in a READ ONLY transaction. Counts and definitions only:
// no names, phones, amounts or any row content.
import postgres from "npm:postgres@3.4.5";
const KEY_HASH = "__KEY_HASH__";
const sql = postgres(Deno.env.get("SUPABASE_DB_URL")!, { prepare: false, max: 1 });
async function sha(s: string) {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
const Q: Record<string, string> = {
  debt_payments_columns: `select string_agg(column_name, ',' order by ordinal_position) v from information_schema.columns where table_schema='public' and table_name='debt_payments'`,
  stamp_sets_created_at: `select position('new.created_at' in pg_get_functiondef('private.stamp'::regproc)) > 0 v`,
  stamp_triggers: `select string_agg(tgrelid::regclass::text || ':' || tgenabled::text, ',') v from pg_trigger where tgfoid = 'private.stamp'::regproc`,
  has_role_checks_device: `select position('device_blocked' in pg_get_functiondef('private.has_role'::regproc)) > 0 v`,
  debt_payments: `select count(*)::int n, max(paid_at)::date last from public.debt_payments`,
  customer_debts: `select count(*)::int n, max(created_at)::date last from public.customer_debts`,
  sales_on_debt: `select count(*)::int n from public.sales where debt_usd > 0 and deleted_at is null`,
  sales: `select count(*)::int n, min(created_at)::date first, max(created_at)::date last from public.sales`,
  sale_payments: `select count(*)::int n from public.sale_payments`,
  sales_received_no_payment_lines: `select count(*)::int n from public.sales s where received_usd > 0 and deleted_at is null and not exists (select 1 from public.sale_payments p where p.sale_id = s.id)`,
  purchases: `select count(*)::int n from public.purchases`,
  customers: `select count(*)::int n from public.customers`,
  expenses: `select count(*)::int n from public.expenses`,
  price_snapshots: `select count(*)::int n from public.price_snapshots`,
  activity_log: `select count(*)::int n, min(at)::date first from public.activity_log`,
  blocked_devices: `select count(*)::int n from public.client_devices where blocked`,
  tables_without_rls: `select coalesce(string_agg(relname, ','), '') v from pg_class where relnamespace='public'::regnamespace and relkind='r' and not relrowsecurity`,
  storage_buckets: `select count(*)::int n from storage.buckets`,
  api_role_config: `select coalesce(string_agg(c, ';'), '') v from pg_roles r, unnest(r.rolconfig) c where r.rolname='authenticator'`,
  cron_jobs: `select string_agg(jobname, ',') v from cron.job`,
  db_bytes: `select pg_database_size(current_database())::text v`,
};
Deno.serve(async (req) => {
  const k = req.headers.get("x-probe-key") ?? "";
  if (!k || (await sha(k)) !== KEY_HASH) return new Response("unauthorized", { status: 401 });
  const out: Record<string, unknown> = {};
  for (const [name, q] of Object.entries(Q)) {
    try {
      out[name] = (await sql.begin("read only", (t) => t.unsafe(q)))[0];
    } catch (e) {
      out[name] = { error: String(e).slice(0, 160) };
    }
  }
  return Response.json(out);
});
