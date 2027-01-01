// The whole road of the chat translation without a browser: the app's worker
// (web/mt/mt-worker.js) in a Node worker -> the 'mt' function -> Mozilla's
// bucket -> the engine. Needs the internet; downloads each pair it is asked for.
//
//   node --experimental-strip-types tool/mt_check.mjs [all]
//
// Behind a proxy: NODE_USE_ENV_PROXY=1.
import assert from "node:assert/strict";
import { createServer } from "node:http";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { Worker, isMainThread, parentPort } from "node:worker_threads";

const here = new URL("../web/mt/", import.meta.url);

if (!isMainThread) {
  // What a browser's worker has and Node's lacks.
  const vm = await import("node:vm");
  const { createRequire } = await import("node:module");
  const ask = (op, key, bytes) => new Promise((ok) => {
    const id = Math.random();
    const on = (m) => m.cache === id && (parentPort.off("message", on), ok(m.value));
    parentPort.on("message", on);
    parentPort.postMessage({ cache: id, op, key, bytes });
  });
  const real = globalThis.fetch;
  Object.assign(globalThis, {
    self: globalThis,
    location: { href: new URL("mt-worker.js", here).href },
    postMessage: (m) => parentPort.postMessage(m),
    importScripts: (f) => vm.runInThisContext(readFileSync(new URL(f, here), "utf8"), { filename: f }),
    fetch: (u, o) => String(u).startsWith("file:") ? Promise.resolve(new Response(readFileSync(fileURLToPath(u)))) : real(u, o),
    caches: { open: async () => ({
      match: async (k) => { const b = await ask("get", k); return b && new Response(b); },
      put: async (k, r) => ask("put", k, new Uint8Array(await r.arrayBuffer())),
      delete: async (k) => ask("delete", k),
    }) },
    require: createRequire(import.meta.url), __dirname: fileURLToPath(here), __filename: "",
  });
  vm.runInThisContext(readFileSync(new URL("mt-worker.js", here), "utf8"), { filename: "mt-worker.js" });
  parentPort.on("message", (data) => data.cache === undefined && globalThis.onmessage({ data }));
} else {
  const { handle } = await import("../supabase/functions/mt/index.ts");
  let cut = 0, asked = 0;
  const server = createServer(async (q, s) => {
    asked++;
    if (cut > 0 && asked % 2 === 0) return cut--, q.socket.destroy(); // a bad connection
    const r = await handle(new Request(`http://x${q.url}`, { method: q.method, headers: q.headers }), fetch);
    s.writeHead(r.status, Object.fromEntries(r.headers));
    s.end(r.body ? Buffer.from(await r.arrayBuffer()) : undefined);
  }).listen(0, "127.0.0.1");
  await new Promise((ok) => server.once("listening", ok));
  const url = `http://127.0.0.1:${server.address().port}/mt`;
  const headers = { Authorization: `Bearer h.${Buffer.from('{"role":"authenticated"}').toString("base64url")}.s` };

  const models = {};
  let pair;
  for (const l of readFileSync(new URL("../lib/data/chat/mt_models.dart", import.meta.url), "utf8").split("\n")) {
    const p = l.match(/^  '([\w-]+)': \[/), f = l.match(/MtFile\('(\w+)', '([^']+)', (\d+), '(\w+)'\)/);
    if (p) models[(pair = p[1])] = [];
    if (f) models[pair].push({ role: f[1], path: f[2], size: +f[3], sha: f[4] });
  }

  const cache = new Map();
  const open = () => {
    const w = new Worker(fileURLToPath(import.meta.url), { execArgv: process.execArgv });
    const waits = new Map();
    let n = 0;
    w.on("error", (e) => { throw e; });
    w.on("message", (m) => {
      if (m.cache !== undefined) {
        let value;
        if (m.op === "get") value = cache.get(m.key);
        if (m.op === "put") cache.set(m.key, m.bytes);
        if (m.op === "delete") cache.delete(m.key);
        return w.postMessage({ cache: m.cache, value });
      }
      const x = waits.get(m.id);
      if (m.got !== undefined) return x.steps.push(m.got);
      m.error ? x.no(new Error(m.error)) : x.ok([m.ok, x.steps]);
    });
    return { call: (m) => new Promise((ok, no) => (waits.set(++n, { ok, no, steps: [] }), w.postMessage({ id: n, ...m }))), end: () => w.terminate() };
  };
  const sizeOf = (p) => models[p].reduce((n, f) => n + f.size, 0);
  const get = async (p) => {
    const w = open();
    const [, steps] = await w.call({ cmd: "fetch", files: models[p], url, headers });
    assert.equal(steps.at(-1), sizeOf(p), "the bar ends full");
    await w.end();
  };
  const run = async (p, texts) => {
    if (!models[p].every((f) => [...cache.keys()].some((k) => k.endsWith(f.path)))) await get(p);
    const w = open(), t = Date.now();
    const [out] = await w.call({ cmd: "translate", files: models[p], texts });
    const a = Date.now();
    await w.call({ cmd: "translate", files: models[p], texts });
    console.log(`\n${p} (${(sizeOf(p) / 1e6).toFixed(1)} MB, first ${a - t} ms, then ${Date.now() - a} ms, memory ${(process.memoryUsage().rss / 1e6).toFixed(0)} MB)`);
    texts.forEach((x, i) => console.log(`  ${JSON.stringify(x)} -> ${JSON.stringify(out[i])}`));
    await w.end();
    return out;
  };
  const bad = async (m, code) => {
    const w = open();
    await assert.rejects(w.call(m), { message: code });
    await w.end();
  };

  // Not downloaded, no sign-in, a file that is not the pinned one, a connection that breaks.
  await bad({ cmd: "translate", files: models["ur-en"], texts: ["x"] }, "missing");
  await bad({ cmd: "fetch", files: models["ur-en"], url, headers: {} }, "signin");
  await bad({ cmd: "fetch", files: [{ ...models["ur-en"][2], sha: "0".repeat(64) }], url, headers }, "file");
  assert.equal(cache.size, 0, "a wrong file is not kept");
  await bad({ cmd: "fetch", files: models["ur-en"], url: "http://127.0.0.1:1/mt", headers }, "network");
  cut = 3;
  await get("ur-en");
  assert.equal(cut, 0);
  assert.equal([...cache.keys()].filter((k) => k.includes(".part")).length, 0);

  const before = asked;
  await get("ur-en");
  assert.equal(asked, before, "downloaded once");

  const ar = await run("en-ar", ["Good morning, is the 21 karat bracelet still available?", "Please bring the invoice to the shop tomorrow at 5 pm.", "ok 👍\n\nThe total is 1,250.50 SAR", "12 g", "Thanks"]);
  await run("ar-en", ["صباح الخير، هل السوار عيار 21 ما زال متوفراً؟", "أرسل لي الفاتورة من فضلك وسعر الغرام اليوم.", ar[1], "تمام"]);
  await run("en-ar", await run("ur-en", ["السلام علیکم، کیا آج دکان کھلی ہے؟", "میں کل دس بجے آؤں گا، براہ کرم سونے کی انگوٹھی تیار رکھیں۔"]));
  await run("en-ar", await run("hi-en", ["नमस्ते, क्या दुकान आज खुली है?", "कृपया मुझे सोने की कीमत बताइए।"]));
  await run("en-hi", await run("ar-en", ["متى يصل الطلب؟"]));
  if (process.argv[2] === "all") {
    for (const p of Object.keys(models).filter((p) => p.startsWith("en-"))) {
      const there = await run(p, ["Good morning, is the 21 karat bracelet still available?"]);
      assert.notEqual(there[0], "");
      assert.match((await run(`${p.slice(3)}-en`, there))[0], /21/);
    }
  }
  console.log("\nALL OK");
  process.exit(0);
}
