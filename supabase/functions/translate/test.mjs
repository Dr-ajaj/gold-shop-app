// node --experimental-strip-types supabase/functions/translate/test.mjs
import assert from "node:assert/strict";
import { handle } from "./index.ts";

const env = { SUPABASE_URL: "https://x", SUPABASE_ANON_KEY: "a", AZURE_TRANSLATOR_KEY: "k" };
const calls = [];
const net = (open, ms = 200) => async (url, init) => {
  calls.push(url);
  if (url.includes("translate_open")) return Response.json(open);
  return Response.json(JSON.parse(init.body).map((t) => ({ translations: [{ text: `<${t.Text}>` }] })), { status: ms });
};
const ask = (body, { open = true, e = env, ms, auth = "Bearer u" } = {}) => {
  calls.length = 0;
  return handle(new Request("https://f", { method: "POST", headers: auth ? { Authorization: auth } : {}, body: JSON.stringify(body) }), (k) => e[k], net(open, ms));
};
const good = { shop: "s", to: "ar", texts: ["a", "b"] };

assert.deepEqual(await (await ask(good)).json(), { texts: ["<a>", "<b>"] });
assert.equal((await ask(good, { auth: null })).status, 401);
assert.equal((await ask(good, { open: false })).status, 403);
assert.equal(calls.length, 1, "nothing went to the translator");
assert.equal((await ask(good, { e: { ...env, AZURE_TRANSLATOR_KEY: undefined } })).status, 503);
assert.equal(calls.length, 1);
assert.equal((await ask({ ...good, to: "xx" })).status, 400);
assert.equal((await ask({ ...good, texts: ["x".repeat(2001)] })).status, 400);
assert.equal((await ask({ ...good, texts: Array(26).fill("x".repeat(2000)) })).status, 400, "over Microsoft's limit of a request");
assert.equal((await ask({ ...good, texts: Array(25).fill("x".repeat(2000)) })).status, 200);
assert.equal((await ask(good, { ms: 403 })).status, 429);
assert.equal((await ask(good, { ms: 401 })).status, 503, "a wrong key or region");
const cut = await handle(new Request("https://f", { method: "POST", headers: { Authorization: "Bearer u" }, body: JSON.stringify(good) }), (k) => env[k], async () => { throw new TypeError("down"); });
assert.equal(cut.status, 502);
assert.equal(cut.headers.get("Access-Control-Allow-Origin"), "*", "the web app can read why");
console.log("ALL OK");
