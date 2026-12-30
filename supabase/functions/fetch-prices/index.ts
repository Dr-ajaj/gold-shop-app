// fetch-prices: server-side gold + USD/SYP fetch for ONE shop project
// (decision 2026-12-09: lives in each shop's own Supabase project).
//
// Callers:
//  - pg_cron every minute (v203, job fetch-prices-1m), with header x-cron-secret (Vault 'prices_cron_secret') → all shops.
//  - a signed-in member (the app's «تحديث» button) → only their shop(s);
//    if the server fetched < THROTTLE_S ago, the stored prices are kept (no new request to the sites).
// Writes rows to <schema>.price_snapshots exactly like the app does (one gold row
// source=sp_today, one fx row source=sp_today|telegram), so devices pick them up
// with their normal sync. Every run per shop is logged in <schema>.price_fetch_log.
// Safety: a price that jumps more than MAX_JUMP from the last stored one is
// rejected and the old price stays — unless the previous run saw the same new
// price (within 1%), so a real big move is accepted on the next run.
// Lira grams (2026-12-17): karats 24/21/18 also get syp_buy/syp_sell from the
// Syrian Precious Metals Authority (pma.gov.sy), same jump guard; switch
// `pma_prices` per shop (default on). When the authority can't be read, the
// last accepted official grams (≤ 36 h after the last pma:ok run) are carried, else
// the app shows USD × rate. When الليرة اليوم's gold can't be read, a gold row with
// the authority's grams alone is written (v203). The table keeps one row per kind
// a day (trigger price_keep_latest, v203); dollar sources per server: app_config
// `fx_sources` (Saudi-base server: ["site"], no Telegram).
import postgres from "npm:postgres@3.4.5";
import { createClient } from "npm:@supabase/supabase-js@2";
import {
  type Fx, type FxParse, type Gold, parsePma, parseSpFx, parseSpGold, pickFx, type PmaGold,
  PMA_FALLBACK_URL, PMA_KARATS, PMA_URL, SP_FX_URL, SP_GOLD_URL, telegramPreviewPosts, TG_URL,
} from "./parsers.ts";

const SCHEMA = Deno.env.get("PRICES_SCHEMA") ?? "public";
if (!/^[a-z_][a-z0-9_]*$/.test(SCHEMA)) throw new Error("bad PRICES_SCHEMA");
const THROTTLE_S = 90;
const MAX_JUMP = 0.15;
const UA = "Mozilla/5.0 (GoldShopApp)";

const sql = postgres(Deno.env.get("SUPABASE_DB_URL")!, { prepare: false, max: 1 });
const T = (t: string) => sql(`${SCHEMA}.${t}`);
// Browser (PWA) calls need CORS; native apps ignore these headers.
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (b: unknown, status = 200) =>
  new Response(JSON.stringify(b), { status, headers: { ...CORS, "Content-Type": "application/json" } });

// Why the last read of a URL failed (http status or error name), for the run note.
const why = new Map<string, string>();
async function get(url: string): Promise<string | null> {
  try {
    // The authority's site answers slowly (4-11 s seen); give it more time.
    const ms = url.startsWith("https://pma.gov.sy/") ? 25000 : 15000;
    const r = await fetch(url, { headers: { "User-Agent": UA }, signal: AbortSignal.timeout(ms) });
    if (!r.ok) why.set(url, "http" + r.status);
    return r.ok ? await r.text() : null;
  } catch (e) {
    why.set(url, String((e as Error)?.message ?? e).slice(0, 60).replace(/[()]/g, ""));
    return null;
  }
}

// One fetch per source per run, shared by all shops (cleared at the start of every request).
const memo = new Map<string, Promise<string | null>>();
const page = (u: string) => (memo.has(u) ? memo.get(u)! : (memo.set(u, get(u)), memo.get(u)!));

// The cron secret is generated inside the database (Vault) and never leaves it:
// pg_cron reads it from Vault to call us, and we read it from Vault to compare.
let _secret: string | null = null;
async function cronSecret(): Promise<string | null> {
  if (_secret) return _secret;
  const [r] = await sql`select decrypted_secret as s from vault.decrypted_secrets where name = 'prices_cron_secret'`;
  return (_secret = r?.s ?? null);
}

type Status = "ok" | "offline" | "format_changed" | "suspicious" | "cached";

async function fetchFx(src: "site" | "telegram"): Promise<FxParse | null> {
  const html = await page(src === "site" ? SP_FX_URL : TG_URL);
  if (html == null) return null; // offline
  return src === "site" ? parseSpFx(html) : pickFx(telegramPreviewPosts(html));
}

const jumped = (prev: number | null, next: number) => prev != null && prev > 0 && Math.abs(next - prev) / prev > MAX_JUMP;
const near = (a: unknown, b: number) => a != null && Math.abs(Number(a) - b) / b <= 0.01;

// ---- authority lira grams -------------------------------------------------
type PmaStatus = "ok" | "off" | "offline" | "format_changed" | "suspicious";

/** Switch `pma_prices` (public.features, v152). Not there yet = on. */
async function pmaEnabled(shop: string): Promise<boolean> {
  if (SCHEMA !== "public") return true;
  try {
    const [f] = await sql`select 1 from public.features where key = 'pma_prices'`;
    if (!f) return true;
    const [r] = await sql`select private.feature_open(${shop}::uuid, 'pma_prices') as v`;
    return r?.v === true;
  } catch (_) {
    return true; // older shop server without feature switches
  }
}

/** One read per run for all shops: open-data file, then the bulletin. */
let _pma: Promise<{ gold: PmaGold | null; status: PmaStatus; why?: string }> | null = null;
function pmaFetch() {
  return (_pma ??= (async () => {
    let status: PmaStatus = "offline";
    for (const u of [PMA_URL, PMA_FALLBACK_URL]) {
      const t = await page(u);
      if (t == null) continue;
      const r = parsePma(t);
      if (r.ok) return { gold: r.gold, status: "ok" as PmaStatus };
      status = "format_changed";
    }
    return { gold: null, status, why: why.get(PMA_URL) ?? why.get(PMA_FALLBACK_URL) };
  })());
}

const pmaNote = (st: PmaStatus, v: number | null, w?: string) =>
  `pma:${st}${v != null ? " " + v : ""}${w ? " (" + w + ")" : ""}`;
const pmaPrev = (note: unknown) => {
  const m = typeof note === "string" ? note.match(/^pma:\S+ (\d+(?:\.\d+)?)/) : null;
  return m ? Number(m[1]) : null;
};

/** Dollar sources of this server, in order (v203): `app_config.fx_sources`,
 *  e.g. ["site"] on the Saudi-base server (no Telegram). Not set = the shop's
 *  `price_source` first and the other as fallback, as before. */
async function fxOrder(pref: unknown): Promise<("site" | "telegram")[]> {
  try {
    const [c] = await sql`select value from ${T("app_config")} where key = 'fx_sources'`;
    const v = Array.isArray(c?.value) ? (c.value as unknown[]).filter((x): x is "site" | "telegram" => x === "site" || x === "telegram") : [];
    if (v.length) return v;
  } catch (_) { /* no app_config on this server */ }
  return pref === "telegram" ? ["telegram", "site"] : ["site", "telegram"];
}

/** The authority's grams for this run, with the jump guard and the 36-hour
 *  hold of the last accepted ones. `fresh` is read from the log (the last
 *  `pma:ok` run), not from the row: a carried price is written again with a
 *  new time, so the row alone would keep it «fresh» for ever. */
async function pmaFor(shop: string, prevNote: unknown) {
  const [lastSyp] = await sql`select gold from ${T("price_snapshots")}
    where shop_id = ${shop} and source <> 'manual' and gold -> '21' ? 'syp_sell' order by taken_at desc limit 1`;
  const [lastOk] = await sql`select at > now() - interval '36 hours' as fresh from ${T("price_fetch_log")}
    where shop_id = ${shop} and note like 'pma:ok%' order by at desc limit 1`;
  const p = await pmaFetch();
  let status: PmaStatus = p.status, v21: number | null = null, use: PmaGold | null = null, carried = false;
  if (p.gold) {
    v21 = p.gold[21].syp_sell;
    const prev = lastSyp ? Number(lastSyp.gold?.["21"]?.syp_sell) : null;
    if (jumped(prev, v21) && !near(pmaPrev(prevNote), v21)) status = "suspicious";
    else use = p.gold;
  }
  if (!use && lastSyp && lastOk?.fresh) {
    // Keep the last accepted official grams (the authority publishes once a day).
    use = {};
    carried = true;
    for (const k of PMA_KARATS) {
      const v = lastSyp.gold?.[String(k)];
      if (v?.syp_buy != null && v?.syp_sell != null) use[k] = { syp_buy: Number(v.syp_buy), syp_sell: Number(v.syp_sell) };
    }
  }
  return { status, v21, use, carried, why: p.why };
}

async function runShop(shop: string) {
  // The USD gold guard reads the last row that has a USD gram (not an authority-only one).
  const [lastGold] = await sql`select (gold->'21'->>'usd_sell')::numeric as v from ${T("price_snapshots")}
    where shop_id = ${shop} and source <> 'manual' and gold -> '21' ? 'usd_sell' order by taken_at desc limit 1`;
  const [lastFx] = await sql`select usd_sell as v from ${T("price_snapshots")}
    where shop_id = ${shop} and source <> 'manual' and usd_sell is not null order by taken_at desc limit 1`;
  const [pref] = await sql`select value #>> '{}' as v from ${T("shop_settings")} where shop_id = ${shop} and key = 'price_source'`;
  const [prevRun] = await sql`select gold21, fx_sell, note from ${T("price_fetch_log")}
    where shop_id = ${shop} and gold_status <> 'cached' order by at desc limit 1`;

  // Gold
  let goldStatus: Status | undefined;
  const gHtml = await page(SP_GOLD_URL);
  let gold: Gold | null = gHtml == null ? null : parseSpGold(gHtml);
  if (gHtml == null) goldStatus = "offline";
  else if (!gold) goldStatus = "format_changed";
  else if (jumped(lastGold?.v != null ? Number(lastGold.v) : null, gold[21].usd_sell) && !near(prevRun?.gold21, gold[21].usd_sell)) goldStatus = "suspicious";
  // Lira grams from the authority: merged into the same gold row; when
  // الليرة اليوم can't be read (offline / format changed), a gold row with
  // the authority's grams alone is written (the backup, v203), so the lira
  // price keeps moving. A «suspicious» USD price writes nothing, as before.
  let pmaStatus: PmaStatus = "off", pma21: number | null = null, pmaWhy: string | undefined;
  const spDown = goldStatus === "offline" || goldStatus === "format_changed";
  if ((goldStatus === undefined || spDown) && (await pmaEnabled(shop))) {
    const p = await pmaFor(shop, prevRun?.note);
    pmaStatus = p.status;
    pma21 = p.v21;
    pmaWhy = p.why;
    if (gold && goldStatus === undefined && p.use) {
      for (const k of PMA_KARATS) if (gold[k] && p.use[k]) gold[k] = { ...gold[k], ...p.use[k] };
    } else if (spDown && p.use && !p.carried) {
      // Lira grams only, no USD keys: the app reads a missing USD gram as 0
      // and then shows the authority's lira gram (its backup rule).
      const only: PmaGold = {};
      for (const k of PMA_KARATS) if (p.use[k]) only[k] = p.use[k];
      if (only[21]) {
        await sql`insert into ${T("price_snapshots")} (shop_id, source, gold) values (${shop}, 'sp_today', ${sql.json(only)})`;
        gold = null;
      }
    }
  }
  if (gold && goldStatus === undefined) {
    await sql`insert into ${T("price_snapshots")} (shop_id, source, gold) values (${shop}, 'sp_today', ${sql.json(gold)})`;
    goldStatus = "ok";
  }

  // USD/SYP: this server's sources in order (fxOrder).
  const order = await fxOrder(pref?.v);
  let fxStatus: Status = "offline", fxSource: string | null = null, fx: Fx | null = null;
  for (const src of order) {
    const r = await fetchFx(src);
    if (r?.ok) { fx = r.fx; fxSource = src === "site" ? "sp_today" : "telegram"; break; }
    if (fxStatus === "offline" && r && !r.ok && r.kind === "format") fxStatus = "format_changed";
  }
  if (fx) {
    if (jumped(lastFx?.v != null ? Number(lastFx.v) : null, fx.sell) && !near(prevRun?.fx_sell, fx.sell)) fxStatus = "suspicious";
    else {
      await sql`insert into ${T("price_snapshots")} (shop_id, source, gold, usd_buy, usd_sell)
        values (${shop}, ${fxSource}, '{}'::jsonb, ${fx.buy}, ${fx.sell})`;
      fxStatus = "ok";
    }
  }
  return { goldStatus: goldStatus!, fxStatus, fxSource, gold21: gold?.[21] ?? null, fx, pmaStatus, pma21, pmaWhy };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  memo.clear();
  why.clear();
  _pma = null;
  const given = req.headers.get("x-cron-secret");
  const isCron = !!given && given === (await cronSecret());
  let shops: string[];
  let mode: "cron" | "user";
  if (isCron) {
    mode = "cron";
    shops = (await sql`select id from ${T("shops")}`).map((r) => r.id);
  } else {
    mode = "user";
    const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
    const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!);
    const { data } = await sb.auth.getUser(token);
    if (!data?.user) return json({ error: "sign in required" }, 401);
    shops = (await sql`select shop_id from ${T("members")} where user_id = ${data.user.id} and active`).map((r) => r.shop_id);
    if (shops.length === 0) return json({ error: "not a member" }, 403);
  }

  const results: Record<string, unknown> = {};
  for (const shop of shops) {
    if (mode === "user") {
      const [recent] = await sql`select 1 from ${T("price_fetch_log")} where shop_id = ${shop}
        and at > now() - make_interval(secs => ${THROTTLE_S}) and gold_status <> 'cached' limit 1`;
      if (recent) {
        await sql`insert into ${T("price_fetch_log")} (shop_id, mode, gold_status, fx_status) values (${shop}, ${mode}, 'cached', 'cached')`;
        results[shop] = { goldStatus: "cached", fxStatus: "cached" };
        continue;
      }
    }
    try {
      const r = await runShop(shop);
      await sql`insert into ${T("price_fetch_log")} (shop_id, mode, gold_status, fx_status, fx_source, gold21, fx_sell, note)
        values (${shop}, ${mode}, ${r.goldStatus}, ${r.fxStatus}, ${r.fxSource}, ${r.gold21?.usd_sell ?? null}, ${r.fx?.sell ?? null},
          ${pmaNote(r.pmaStatus, r.pma21, r.pmaWhy)})`;
      results[shop] = r;
    } catch (e) {
      await sql`insert into ${T("price_fetch_log")} (shop_id, mode, gold_status, fx_status, note)
        values (${shop}, ${mode}, 'error', 'error', ${String(e).slice(0, 300)})`;
      results[shop] = { error: true };
    }
  }
  return json({ mode, results });
});
