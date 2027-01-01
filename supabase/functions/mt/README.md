# mt (Edge Function): the files of «ترجمة المحادثات»

The chats translate **on the device** with the translation files of Firefox (Mozilla, MPL-2.0). No account, no key, no
secret, no SQL. Mozilla's bucket sends no CORS headers, so a web page cannot download from it; this function passes the
bytes on, and only files named `models/<pair>/<model>/exported/<file>.gz` of that one bucket. The words of a chat never
come here.

1. **The function**, on the shop's own Supabase project, with «verify JWT» **on**:
   `supabase functions deploy mt --project-ref <the shop's ref>` (or `index.ts` pasted in the dashboard, named `mt`).
   It also refuses the app's public key: only someone who is signed in downloads.
2. **The switch** in the hub: the shop's tools → «ترجمة المحادثات» → on. Until then nobody sees the button. Only the web
   version has it.

A device downloads 15 to 38 MB for each direction, once (Arabic ↔ English 26 and 25 MB; from Urdu into Arabic 50 MB, from Urdu
and then English into Arabic). It counts in the shop's monthly traffic (egress) at Supabase.

- The pinned list: `lib/data/chat/mt_models.dart`, written by `tool/mt_models.py`.
- The engine and the worker: `web/mt/` (licence and source: `NOTICE.md` there).
- Tests: `node --experimental-strip-types supabase/functions/mt/test.mjs`; the whole road with real files, without a
  browser: `node --experimental-strip-types tool/mt_check.mjs [all]`.
