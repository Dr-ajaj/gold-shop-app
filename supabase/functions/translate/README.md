# translate (Edge Function): «ترجمة المحادثات»

The words of a chat in the reader's language, through Microsoft Translator (Azure), on the shop's **own** server with the
shop's **own** account. The app, the hub, the table row (`features.chat_translate`, v182) and `translate_open` are already
there; the button appears by itself once the three steps are done. Until then nobody sees it.

1. **The owner's step: a Translator account.** portal.azure.com → Create a resource → «Translator» → pricing tier
   **Free F0** → Create → the resource → **Keys and Endpoint**: note KEY 1 and Location/Region.
2. **The two secrets**, in the shop's Supabase project: Edge Functions → Secrets → `AZURE_TRANSLATOR_KEY` = KEY 1 and
   `AZURE_TRANSLATOR_REGION` = the region as written there (such as `westeurope`; left out for a «Global» resource).
   Typed by the owner; never in chat, in the app or in the repo.
3. **The function**, with «verify JWT» off (it asks the database itself, as the caller, whether he may):
   `supabase functions deploy translate --no-verify-jwt --project-ref <the shop's ref>`
   (or `index.ts` pasted in the dashboard → Edge Functions → Deploy a new function, named `translate`).
4. **The switch** in the hub: the shop's tools → «ترجمة المحادثات» → on.

What the reader sees: no account or a wrong key/region → «الترجمة غير مفعّلة لهذا المحل بعد»; the month's free letters used
up → «انتهى رصيد الترجمة لهذا الشهر»; no answer → «تعذّرت الترجمة، حاول بعد قليل».

Test: `node --experimental-strip-types supabase/functions/translate/test.mjs`
