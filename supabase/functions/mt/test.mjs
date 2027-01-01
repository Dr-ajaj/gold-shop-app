// node --experimental-strip-types supabase/functions/mt/test.mjs
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { bucket, handle, most, safePath } from "./index.ts";

const jwt = (role) => `Bearer h.${Buffer.from(JSON.stringify({ role })).toString("base64url")}.s`;
const calls = [];
const net = (status = 206) => async (url, init) => {
  calls.push([url, init.headers.Range]);
  return new Response("abc", { status, headers: { "Content-Length": "3" } });
};
const good = "models/ur-en/indictrans2-bt_UkKC_Ph4SVqxtSbkfmVM2g/exported/model.uren.intgemm.alphas.bin.gz";
const ask = (q, { method = "GET", auth = jwt("authenticated"), status } = {}) => {
  calls.length = 0;
  return handle(new Request(`https://f/mt?${new URLSearchParams(q)}`, { method, headers: auth ? { Authorization: auth } : {} }), net(status));
};
const part = { path: good, from: 0, to: 9 };

const r = await ask(part);
assert.equal(r.status, 200);
assert.equal(await r.text(), "abc");
assert.equal(r.headers.get("Access-Control-Allow-Origin"), "*");
assert.deepEqual(calls, [[bucket + good, "bytes=0-9"]]);

// Every file the app knows passes the guard.
const list = readFileSync(new URL("../../../lib/data/chat/mt_models.dart", import.meta.url), "utf8");
const paths = [...list.matchAll(/'(models\/[^']+)'/g)].map((m) => m[1]);
assert.ok(paths.length >= 96, `${paths.length}`);
for (const p of paths) assert.equal(safePath(p), p);

for (const bad of [
  null, "", "models/", "db/models.json", `/${good}`, `https://evil.example/${good}`, `//evil.example/${good}`,
  good.replace(".gz", ""), good.replace(".gz", ".gz?x=1"), good.replace(".gz", ".gz#"), `${good}\n`, `x\n${good}`,
  "models/ur-en/../../db/exported/a.gz", "models/ur-en/../exported/a.gz", "models/ur-en/a..b/exported/a.gz", "models/ur-en/%2e%2e/exported/a.gz",
  "models/ur-en/x/exported/y/a.gz", "models/ur-en/x/other/a.gz", "models/ur-en/x\\y/exported/a.gz", "models/UR-en/x/exported/a.gz", "models/@evil/x/exported/a.gz",
  `models/ur-en/${"x".repeat(300)}/exported/a.gz`,
]) {
  assert.equal(safePath(bad), null, String(bad));
  assert.equal((await ask({ ...part, path: bad ?? "" })).status, 400);
  assert.equal(calls.length, 0, "nothing was asked for");
}
for (const x of [{ from: 5, to: 4 }, { from: -1, to: 4 }, { from: "a", to: 4 }, { from: 0, to: most }, { from: 0, to: "" }]) {
  assert.equal((await ask({ ...part, ...x })).status, 400);
}
assert.equal((await ask({ ...part, to: most - 1 })).status, 200);

assert.equal((await ask(part, { auth: null })).status, 401);
assert.equal((await ask(part, { auth: jwt("anon") })).status, 401, "the app's public key is nobody");
assert.equal((await ask(part, { auth: "Bearer x" })).status, 401);
for (const method of ["POST", "PUT", "DELETE", "HEAD"]) assert.equal((await ask(part, { method })).status, 405);
const pre = await ask({}, { method: "OPTIONS", auth: null });
assert.equal(pre.status, 204);
assert.match(pre.headers.get("Access-Control-Allow-Headers"), /authorization/);
assert.equal((await ask(part, { status: 200 })).status, 502, "the whole file is never passed on");
assert.equal((await ask(part, { status: 404 })).status, 404);
const down = await handle(new Request(`https://f/mt?${new URLSearchParams(part)}`, { headers: { Authorization: jwt("authenticated") } }), async () => { throw new TypeError("down"); });
assert.equal(down.status, 502);
assert.equal(down.headers.get("Access-Control-Allow-Origin"), "*");
console.log("ALL OK");
