// 'mt': hands the browser the public translation files of Firefox (Mozilla,
// MPL-2.0), which their own bucket serves without CORS headers. No account and
// no key; nothing is kept or logged, and no words of a chat ever come here: the
// device translates by itself (web/mt/mt-worker.js).
//
// GET ?path=models/<pair>/<model>/exported/<file>.gz&from=0&to=2097151
// -> those bytes of the file (both ends included, at most 4 MB at a time: a slow
// connection never meets the time limit of a function).
//
// Deployed with «verify JWT» ON; the sign-in must also be a person's, because
// the public key of the app passes that check too.

export const bucket = "https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data/";
export const most = 4 * 1024 * 1024;

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
  "Access-Control-Max-Age": "86400",
};

/** models/<pair>/<model>/exported/<file>.gz with plain names only, or null. */
export function safePath(p: string | null): string | null {
  if (!p || p.length > 300) return null;
  const ok = /^models\/[a-z]{2,3}(?:_[a-z]{2,8})?-[a-z]{2,3}(?:_[a-z]{2,8})?\/[A-Za-z0-9][A-Za-z0-9._-]*\/exported\/[A-Za-z0-9][A-Za-z0-9._-]*\.gz$/;
  return ok.test(p) && !p.includes("..") ? p : null;
}

/** The gateway has checked the signature; this only reads who it is. */
function person(auth: string | null): boolean {
  try {
    const part = auth!.replace(/^Bearer /i, "").split(".")[1].replace(/-/g, "+").replace(/_/g, "/");
    return JSON.parse(atob(part)).role === "authenticated";
  } catch {
    return false;
  }
}

export async function handle(req: Request, get: typeof fetch): Promise<Response> {
  const no = (status: number, error: string) =>
    new Response(JSON.stringify({ error }), { status, headers: { ...cors, "Content-Type": "application/json" } });
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  if (req.method !== "GET") return no(405, "method");
  if (!person(req.headers.get("Authorization"))) return no(401, "sign in");

  const q = new URL(req.url).searchParams;
  const path = safePath(q.get("path"));
  const num = (k: string) => /^\d{1,10}$/.test(q.get(k) ?? "") ? Number(q.get(k)) : NaN;
  const from = num("from"), to = num("to");
  if (!path || !(to >= from) || to - from >= most) return no(400, "bad request");

  let r: Response;
  try {
    r = await get(bucket + path, { headers: { Range: `bytes=${from}-${to}`, "Accept-Encoding": "identity" }, redirect: "error" });
  } catch {
    return no(502, "source");
  }
  if (r.status !== 206) {
    await r.body?.cancel();
    return no(r.status === 404 || r.status === 416 ? 404 : 502, "source");
  }
  const size = r.headers.get("Content-Length");
  return new Response(r.body, {
    status: 200,
    headers: { ...cors, "Content-Type": "application/octet-stream", "Cache-Control": "private, no-store", ...(size ? { "Content-Length": size } : {}) },
  });
}

const deno = (globalThis as { Deno?: { serve: (h: (r: Request) => Promise<Response>) => void } }).Deno;
if (deno) deno.serve((r) => handle(r, fetch));
