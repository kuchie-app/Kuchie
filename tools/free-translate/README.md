# Kuchie free translation

A Cloudflare Worker that lets Kuchie use Google Cloud Vision and Translation
with the owner's key for a limited time. The app never holds the key.

- Only text detection, the standard model and Translation LLM in `LLM_PROJECT`.
- Daily limits for the whole service, per device and per address (`wrangler.toml`).
- Ends after `FREE_UNTIL`; `ENABLED = "false"` turns it off at once.
- Pages and text are passed to Google and never stored.

## Deploy

Needs Node 20 or later and a free Cloudflare account.

```bash
cd tools/free-translate
npm install
npx wrangler login
npx wrangler secret put GOOGLE_API_KEY
npx wrangler deploy
```

Restrict the key in Google Cloud to Cloud Vision API and Cloud Translation API
only (no app restriction: the Worker calls from Cloudflare). Add a budget alert
on the billing account.

Put the deployed address in `kuchieFreeTranslateUrl`
(`lib/src/features/manga_book/presentation/reader/translation/google_cloud_translate.dart`).

## Test

```bash
npm test
```

Runs the Worker locally against a stand-in for Google.
