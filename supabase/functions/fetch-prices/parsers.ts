// Port of packages/gold_core/lib/src/sources/{sp_today,sp_today_fx,telegram_fx}.dart
// for the server. Keep in step with the Dart parsers: parsers_test.mjs runs the
// same cases and fixtures as gold_core/test/sources_test.dart.

export const KARATS = [24, 22, 21, 18, 14];
export const SP_GOLD_URL = "https://sp-today.com/en/gold/21k/usd";
export const SP_FX_URL = "https://sp-today.com/en/currency/us-dollar";
export const TG_URL = "https://t.me/s/sy2naw";
export const FX_POST_TITLE = "نشرة أسعار صرف العملات مقابل الليرة السورية";

export type KaratPrice = { usd_buy: number; usd_sell: number; syp_buy?: number; syp_sell?: number };
export type Gold = Record<string, KaratPrice>;
export type Fx = { buy: number; sell: number };
export type FxParse = { ok: true; fx: Fx } | { ok: false; kind: "format" | "missing" };

// ---- sp-today gold -------------------------------------------------------
const CARD = /<h3[^>]*>\s*(\d{2})\s*K\s*<\/h3>([\s\S]{0,1500}?)<\/a>/gi;
const USD = /\$\s*([\d,]+(?:\.\d+)?)/g;

/** null when karat 21 (or everything) is missing = format changed. */
export function parseSpGold(html: string): Gold | null {
  const t = html.replace(/<!--[\s\S]*?-->/g, "");
  const out: Gold = {};
  for (const m of t.matchAll(CARD)) {
    const k = parseInt(m[1], 10);
    if (!KARATS.includes(k) || out[k] !== undefined) continue;
    const v = [...m[2].matchAll(USD)].map((x) => Number(x[1].replace(/,/g, "")));
    if (v.length < 2 || !isFinite(v[0]) || !isFinite(v[1])) continue;
    const [buy, sell] = v;
    if (buy <= 0 || sell <= 0 || buy > 10000 || sell < buy) continue;
    out[k] = { usd_buy: buy, usd_sell: sell };
  }
  if (Object.keys(out).length === 0 || out[21] === undefined) return null;
  return out;
}

// ---- sp-today USD/SYP ----------------------------------------------------
const NUM = "([\\d,]+(?:\\.\\d+)?)";
const FX_CARD = new RegExp(`Buy\\s*${NUM}\\s*SYP \\(new\\)[\\s\\S]{0,120}?Sell\\s*${NUM}\\s*SYP \\(new\\)`);
const FX_FAQ = new RegExp(`${NUM} new SYP[^.]{0,40}?for buying and ${NUM} new SYP`);

export function parseSpFx(html: string): FxParse {
  const t = html
    .replace(/<!--[\s\S]*?-->|<script[\s\S]*?<\/script>|<style[\s\S]*?<\/style>/g, " ")
    .replace(/<[^>]+>/g, " ").replace(/&nbsp;/g, " ").replace(/\s+/g, " ");
  for (const re of [FX_CARD, FX_FAQ]) {
    const m = t.match(re);
    if (!m) continue;
    const buy = Number(m[1].replace(/,/g, "")), sell = Number(m[2].replace(/,/g, ""));
    if (!isFinite(buy) || !isFinite(sell) || buy <= 0 || sell <= 0 || sell < buy || sell > 100000) continue;
    return { ok: true, fx: { buy, sell } };
  }
  return { ok: false, kind: "format" };
}

// ---- Telegram «الليرة الآن» ----------------------------------------------
const AR = "٠١٢٣٤٥٦٧٨٩", FA = "۰۱۲۳۴۵۶۷۸۹";
export function normDigits(t: string): string {
  let s = "";
  for (const ch of t) {
    let i = AR.indexOf(ch);
    if (i < 0) i = FA.indexOf(ch);
    s += i >= 0 ? String(i) : ch;
  }
  return s;
}
const toNumLoose = (x: string) => {
  const n = Number(normDigits(x).replace(/[,٬\s]/g, "").replace("٫", "."));
  return isFinite(n) && x.trim() !== "" ? n : NaN;
};
const USD_LINE = /الدولار الأمريكي\s*[:：]\s*شراء\s*([\d.,٬]+)\s*\|\s*مبيع\s*([\d.,٬]+)/;
const OFF_TOPIC = /ذهب|الذهب|غرام|عيار|محروقات|بنزين|مازوت|غاز|فيول/;

export function parseFxPost(text: string): FxParse | null {
  const t = normDigits(text);
  const m = t.match(USD_LINE);
  if (!t.includes(FX_POST_TITLE)) {
    if (OFF_TOPIC.test(t) || !m) return null;
    const buy = toNumLoose(m[1]), sell = toNumLoose(m[2]);
    return buy > 0 && sell > 0 ? { ok: true, fx: { buy, sell } } : null;
  }
  if (!m) return { ok: false, kind: "format" };
  const buy = toNumLoose(m[1]), sell = toNumLoose(m[2]);
  return buy > 0 && sell > 0 ? { ok: true, fx: { buy, sell } } : { ok: false, kind: "format" };
}

/** Posts newest → oldest; the first currency post wins. */
export function pickFx(posts: string[]): FxParse {
  for (const p of posts) {
    const r = parseFxPost(p);
    if (r) return r;
  }
  return { ok: false, kind: "missing" };
}

/** Post texts of a t.me/s/<channel> page, newest first. */
export function telegramPreviewPosts(html: string): string[] {
  const re = /<div class="tgme_widget_message_text[^"]*"[^>]*>([\s\S]*?)<\/div>/g;
  const posts: string[] = [];
  for (const m of html.matchAll(re)) {
    posts.push(
      m[1].replace(/<br\s*\/?>/g, "\n").replace(/<[^>]+>/g, "")
        .replace(/&amp;/g, "&").replace(/&quot;/g, '"').replace(/&#39;/g, "'")
        .replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&nbsp;/g, " "),
    );
  }
  return posts.reverse();
}

// ---- Syrian Precious Metals Authority (pma.gov.sy) — official SYP grams ----
// Decision 2026-12-17 (د. محمد): the lira gram price of 24/21/18 comes from the
// authority's own open data instead of USD gram × dollar rate. The dollar and
// the USD grams keep their sources. 22 and 14 are not published (stay USD × rate).
export const PMA_URL = "https://pma.gov.sy/open-data/prices.json";
export const PMA_FALLBACK_URL = "https://pma.gov.sy/prices/bulletin.json";
export const PMA_KARATS = [24, 21, 18];
const PMA_SYP = 1; // currency_id of the (new) Syrian lira in the authority's data

export type SypGram = { syp_buy: number; syp_sell: number };
export type PmaGold = Record<string, SypGram>;
export type PmaParse = { ok: true; gold: PmaGold; updatedAt: string | null } | { ok: false; kind: "format" };

const karatOf = (name: unknown, purity: unknown): number | null => {
  if (typeof purity === "number") return purity;
  const m = typeof name === "string" ? name.match(/عيار\s*(\d{2})/) : null;
  return m ? parseInt(m[1], 10) : null;
};
const okPair = (b: number, s: number) => isFinite(b) && isFinite(s) && b > 0 && s > 0 && s >= b && s < 10_000_000;

/** prices.json ({data:[{item, currency_id, buy, sale, updated_at}]}) or
 *  bulletin.json ({items:[{name, purity, prices:[{currency_id, buy, sale}]}]}).
 *  Needs karat 21 in SYP, else a format error (the app then keeps USD × rate). */
export function parsePma(text: string): PmaParse {
  let j: any;
  try { j = JSON.parse(text); } catch (_) { return { ok: false, kind: "format" }; }
  const out: PmaGold = {};
  let updatedAt: string | null = null;
  const put = (k: number | null, buy: unknown, sale: unknown, at: unknown) => {
    if (k == null || !PMA_KARATS.includes(k) || out[k] !== undefined) return;
    const b = Number(buy), s = Number(sale);
    if (!okPair(b, s)) return;
    out[k] = { syp_buy: b, syp_sell: s };
    if (k === 21 && typeof at === "string") updatedAt = at;
  };
  if (Array.isArray(j?.data)) {
    for (const r of j.data) if (r?.currency_id === PMA_SYP) put(karatOf(r.item, null), r.buy, r.sale, r.updated_at);
  } else if (Array.isArray(j?.items)) {
    for (const it of j.items) {
      if (it?.metal != null && it.metal !== "gold") continue;
      const p = Array.isArray(it?.prices) ? it.prices.find((x: any) => x?.currency_id === PMA_SYP) : null;
      if (p) put(karatOf(it.name, it.purity), p.buy, p.sale, p.updated_at);
    }
  }
  if (out[21] === undefined) return { ok: false, kind: "format" };
  return { ok: true, gold: out, updatedAt };
}
