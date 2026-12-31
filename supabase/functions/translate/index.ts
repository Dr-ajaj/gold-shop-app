// 'translate': the words of a chat in the reader's language, through Microsoft
// Translator. Runs on the shop's own server with the shop's own account:
//   AZURE_TRANSLATOR_KEY     (secret; never in the app or the repo)
//   AZURE_TRANSLATOR_REGION  (secret; empty for a global resource)
// How it is put on a shop's server: README.md beside this file. Until then,
// and until the switch 'chat_translate' (v182) is opened from the hub, the apps
// show no translate button. Keeps and logs nothing.
//
// POST {shop, to, texts: [..]} with the caller's sign-in -> {texts: [..]}

const languages = new Set(["ar", "en", "tr", "fil", "hi", "ur", "bn", "so", "de", "zh", "ko", "id", "ne", "ml", "am", "ta", "fr", "es", "ru", "fa"]);
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

export async function handle(req: Request, env: (k: string) => string | undefined, get: typeof fetch): Promise<Response> {
  const answer = (status: number, body: unknown) =>
    new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const auth = req.headers.get("Authorization");
  if (req.method !== "POST" || !auth) return answer(401, { error: "sign in" });

  let shop: unknown, to: unknown, texts: unknown;
  try {
    ({ shop, to, texts } = await req.json());
  } catch {
    return answer(400, { error: "bad request" });
  }
  if (typeof shop !== "string" || typeof to !== "string" || !languages.has(to) || !Array.isArray(texts) ||
    texts.length < 1 || texts.length > 40 || texts.some((t) => typeof t !== "string" || t.length < 1 || t.length > 2000) ||
    texts.reduce((n, t) => n + t.length, 0) > 50000) { // Microsoft's own limit of one request
    return answer(400, { error: "bad request" });
  }

  // The database decides, as the caller: a member of this shop (or the
  // developer), and the switch open.
  let open: Response;
  try {
    open = await get(`${env("SUPABASE_URL")}/rest/v1/rpc/translate_open`, {
      method: "POST",
      headers: { Authorization: auth, apikey: env("SUPABASE_ANON_KEY") ?? "", "Content-Type": "application/json" },
      body: JSON.stringify({ p_shop: shop }),
    });
  } catch {
    return answer(502, { error: "database" });
  }
  if (!open.ok || (await open.json()) !== true) return answer(403, { error: "closed" });

  const key = env("AZURE_TRANSLATOR_KEY");
  if (!key) return answer(503, { error: "no account" });
  const region = env("AZURE_TRANSLATOR_REGION");
  let r: Response;
  try {
    r = await get(`https://api.cognitive.microsofttranslator.com/translate?api-version=3.0&to=${to === "zh" ? "zh-Hans" : to}`, {
      method: "POST",
      headers: {
        "Ocp-Apim-Subscription-Key": key,
        ...(region ? { "Ocp-Apim-Subscription-Region": region } : {}),
        "Content-Type": "application/json",
      },
      body: JSON.stringify(texts.map((Text) => ({ Text }))),
    });
  } catch {
    return answer(502, { error: "translator" });
  }
  // 401 = the key or its region is wrong: as if there were no account.
  if (r.status === 401) return answer(503, { error: "no account" });
  // 403 = the month's free characters are used up.
  if (!r.ok) return answer(r.status === 403 || r.status === 429 ? 429 : 502, { error: "translator" });
  const rows = await r.json();
  return answer(200, { texts: rows.map((x: { translations: { text: string }[] }) => x.translations[0].text) });
}

const deno = (globalThis as { Deno?: { serve: (h: (r: Request) => Promise<Response>) => void; env: { get: (k: string) => string | undefined } } }).Deno;
if (deno) deno.serve((r) => handle(r, (k) => deno.env.get(k), fetch));
