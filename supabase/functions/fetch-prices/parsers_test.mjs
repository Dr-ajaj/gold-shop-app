// node --experimental-strip-types supabase/functions/fetch-prices/parsers_test.mjs
// Same cases as packages/gold_core/test/sources_test.dart.
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
import { parseSpGold, parseSpFx, pickFx, telegramPreviewPosts, FX_POST_TITLE, parsePma } from "./parsers.ts";
const fx = (n) => readFileSync(new URL(`../../../packages/gold_core/test/fixtures/${n}`, import.meta.url), "utf8");
let n = 0; const t = (name, f) => { f(); n++; console.log("ok -", name); };

t("sp-today USD page: every karat buy/sell", () => {
  const g = parseSpGold(fx("sp_today_21k_usd.html"));
  assert.ok(g);
  for (const k of [24, 22, 21, 18, 14]) assert.ok(g[k], `karat ${k}`);
  assert.equal(g[21].usd_buy, 103.0); assert.equal(g[21].usd_sell, 105.0); assert.equal(g[24].usd_sell, 120.5);
});
t("sp-today changed markup → format error", () => assert.equal(parseSpGold("<html><p>redesigned</p></html>"), null));
t("telegram preview → newest currency post", () => {
  const posts = telegramPreviewPosts(fx("telegram_sy2naw.html"));
  assert.ok(posts.length > 0); assert.equal(pickFx(posts).ok, true);
});
const post = (s) => `<div class="tgme_widget_message_text js-message_text" dir="auto">${s}</div>`;
t("telegram synthetic page order", () => {
  const html = post(`${FX_POST_TITLE}<br/>الدولار الأمريكي: شراء 150 | مبيع 151 (ل.س جديدة)`) +
    post(`${FX_POST_TITLE}<br/>الدولار الأمريكي: شراء 154.25 | مبيع 154.75 (ل.س جديدة)`);
  assert.deepEqual(pickFx(telegramPreviewPosts(html)), { ok: true, fx: { buy: 154.25, sell: 154.75 } });
});
t("sp-today USD page → buy/sell (new SYP)", () => {
  const html = '<div><p class="x">Buy</p><p><span class="a">159.00</span><span>SYP (new)</span></p>' +
    '<p>15,900 old</p></div><div><p>Sell</p><p><span>159.75</span><span>SYP (new)</span></p></div>';
  assert.deepEqual(parseSpFx(html), { ok: true, fx: { buy: 159.0, sell: 159.75 } });
  const faq = "The current US Dollar (USD) exchange rate in General is 1,590.50 new SYP (159,050 old) for buying and 1,600 new SYP (160,000 old) for selling.";
  assert.deepEqual(parseSpFx(faq), { ok: true, fx: { buy: 1590.5, sell: 1600 } });
  assert.deepEqual(parseSpFx("<p>redesigned</p>"), { ok: false, kind: "format" });
});
t("telegram: gold / fuel posts are ignored, USD row is read", () => {
  const html = post("الدولار الأمريكي: شراء 150 | مبيع 151") +
    post("سعر غرام الذهب عيار 21<br/>الدولار الأمريكي: شراء 999 | مبيع 999") + post("أسعار المحروقات: بنزين 1.2");
  assert.deepEqual(pickFx(telegramPreviewPosts(html)), { ok: true, fx: { buy: 150, sell: 151 } });
});
// Authority (pma.gov.sy) samples, shapes as served on 2026-12-17.
const pmaRow = (id, item, cur, buy, sale) => ({ item_id: id, item, currency_id: cur, buy, sale, updated_at: "2026-12-17 07:31:09" });
t("authority prices.json → SYP grams 24/21/18 (USD rows ignored)", () => {
  const j = { dataset: "prices", count: 8, data: [
    pmaRow(13, "ذهب عيار 24", 1, "18900.00", "19200.00"), pmaRow(13, "ذهب عيار 24", 5, "119.00", "121.00"),
    pmaRow(12, "ذهب عيار 21", 1, "16350.00", "16650.00"), pmaRow(12, "ذهب عيار 21", 5, "103.00", "105.00"),
    pmaRow(11, "ذهب عيار 18", 1, "13950.00", "14250.00"), pmaRow(20, "فضة", 1, "230.00", "240.00"),
  ] };
  const r = parsePma(JSON.stringify(j));
  assert.equal(r.ok, true);
  assert.deepEqual(r.gold, { 24: { syp_buy: 18900, syp_sell: 19200 }, 21: { syp_buy: 16350, syp_sell: 16650 }, 18: { syp_buy: 13950, syp_sell: 14250 } });
});
t("authority bulletin.json → same grams; silver skipped", () => {
  const it = (id, name, metal, purity, b, s) => ({ id, name, metal, purity, prices: [{ currency_id: 1, buy: b, sale: s }, { currency_id: 5, buy: 1, sale: 2 }] });
  const j = { currencies: [], items: [it(12, "ذهب عيار 21", "gold", 21, 16350, 16650), it(20, "فضة", "silver", null, 230, 240)] };
  const r = parsePma(JSON.stringify(j));
  assert.deepEqual(r, { ok: true, gold: { 21: { syp_buy: 16350, syp_sell: 16650 } }, updatedAt: null });
});
t("authority: no 21 / bad file / sell < buy → format error", () => {
  assert.deepEqual(parsePma("<html>maintenance</html>"), { ok: false, kind: "format" });
  assert.deepEqual(parsePma(JSON.stringify({ data: [pmaRow(13, "ذهب عيار 24", 1, "18900", "19200")] })), { ok: false, kind: "format" });
  assert.deepEqual(parsePma(JSON.stringify({ data: [pmaRow(12, "ذهب عيار 21", 1, "16650", "16350")] })), { ok: false, kind: "format" });
});
console.log(`${n}/9 passed`);
