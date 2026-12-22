// TEMPORARY: applies v155 (approved by the developer 2026-12-22) to Dar Dahab.
// Deployed, called once and DELETED by .github/workflows/db-fix.yml. Replaces
// private.stamp() only, and only if the live one is the expected old version.
import postgres from "npm:postgres@3.4.5";
const KEY_HASH = "__KEY_HASH__";
const OLD = "e3f1a080a9c6b9a1543c9e22d5d2bf69"; // md5 of the body, spaces removed
const FIX = "-- v155: debt payments were refused by the server. private.stamp() wrote\n-- new.created_at on every insert, but debt_payments has no such column\n-- (it uses paid_at), so the insert raised 42703. Write it only where the\n-- column exists. Safe to run twice.\ncreate or replace function private.stamp() returns trigger\nlanguage plpgsql set search_path = '' as $$\ndeclare r jsonb := to_jsonb(new); u uuid := (select auth.uid());\nbegin\n  if tg_op = 'INSERT' then\n    if u is not null then new.created_by := u; end if;\n    if r ? 'created_at' then\n      new.created_at := coalesce(new.created_at, now());\n    end if;\n  else\n    if r ? 'updated_at' then\n      new.updated_at := now();\n      new.updated_by := u;\n    end if;\n  end if;\n  return new;\nend $$;\n";
const STATE = `select md5(regexp_replace(prosrc, '\\s+', '', 'g')) m, prosrc ~ 'r \\? ''created_at''' fixed
  from pg_proc where oid = 'private.stamp'::regproc`;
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
      if (before.fixed) return { result: "already fixed" };
      if (before.m !== OLD) return { result: "not applied: live function differs", md5: before.m };
      await t.unsafe(FIX);
      if (!(await t.unsafe(STATE))[0].fixed) throw new Error("fix not visible");
      return { result: "applied" };
    });
    return Response.json(out);
  } catch (e) {
    return Response.json({ result: "failed", error: String(e).slice(0, 200) });
  }
});
