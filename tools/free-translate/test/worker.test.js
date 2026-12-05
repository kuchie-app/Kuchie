// Runs the Worker locally against a stand-in for Google: npm test.

import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { after, before, test } from 'node:test';
import { unstable_dev } from 'wrangler';

import { checkTranslate, checkVision, status } from '../src/rules.js';

const seen = [];
let google;
let worker;
let failNext = null;
// Each run starts with an empty day.
const state = mkdtempSync(join(tmpdir(), 'kuchie-free-'));

before(async () => {
  google = createServer((req, res) => {
    let raw = '';
    req.on('data', (c) => (raw += c));
    req.on('end', () => {
      const body = JSON.parse(raw);
      seen.push({ url: req.url, key: req.headers['x-goog-api-key'], body });
      if (failNext) {
        const { code, message } = failNext;
        failNext = null;
        res.writeHead(code, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({ error: { code, message } }));
        return;
      }
      res.writeHead(200, { 'Content-Type': 'application/json' });
      if (req.url.startsWith('/vision')) {
        res.end(JSON.stringify({ responses: body.requests.map(() => ({})) }));
      } else {
        res.end(
          JSON.stringify({
            data: { translations: body.q.map((t) => ({ translatedText: `T:${t}` })) },
          }),
        );
      }
    });
  });
  await new Promise((r) => google.listen(0, '127.0.0.1', r));
  const base = `http://127.0.0.1:${google.address().port}`;
  worker = await unstable_dev('src/index.js', {
    config: 'wrangler.toml',
    experimental: { disableExperimentalWarning: true },
    logLevel: 'error',
    persistTo: state,
    vars: {
      GOOGLE_API_KEY: 'test-key',
      VISION_URL: `${base}/vision`,
      TRANSLATE_URL: `${base}/translate`,
      DAILY_IMAGES: '5',
      DAILY_CHARS: '1000',
      DEVICE_DAILY_IMAGES: '3',
      DEVICE_DAILY_CHARS: '20',
    },
  });
});

after(async () => {
  await worker?.stop();
  google?.close();
  rmSync(state, { recursive: true, force: true });
});

const deviceA = 'a'.repeat(32);
const deviceB = 'b'.repeat(32);

const vision = (device, count = 1, extra = {}) =>
  worker.fetch('/v1/images:annotate', {
    method: 'POST',
    headers: { 'X-Kuchie-Device': device, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      requests: Array.from({ length: count }, () => ({
        image: { content: 'AAAA' },
        features: [{ type: 'DOCUMENT_TEXT_DETECTION' }],
        ...extra,
      })),
    }),
  });

const translate = (device, q, extra = {}) =>
  worker.fetch('/language/translate/v2', {
    method: 'POST',
    headers: { 'X-Kuchie-Device': device, 'Content-Type': 'application/json' },
    body: JSON.stringify({ q, target: 'en', format: 'text', ...extra }),
  });

test('status says until when', async () => {
  const res = await worker.fetch('/status');
  assert.deepEqual(await res.json(), { active: true, until: '2027-03-01' });
});

test('vision passes through with the key, never from the app', async () => {
  const res = await vision(deviceA, 2);
  assert.equal(res.status, 200);
  assert.equal((await res.json()).responses.length, 2);
  const call = seen.at(-1);
  assert.equal(call.key, 'test-key');
  assert.equal(call.url, '/vision');
});

test('standard by default; Translation LLM only in the owner project', async () => {
  const res = await translate(deviceA, ['hi']);
  assert.equal(res.status, 200);
  assert.equal((await res.json()).data.translations[0].translatedText, 'T:hi');
  assert.equal(seen.at(-1).body.model, undefined);

  assert.equal((await translate(deviceA, ['a'], { model: 'translation-llm' })).status, 200);
  assert.equal(
    seen.at(-1).body.model,
    'projects/kuchie/locations/us-central1/models/general/translation-llm',
  );
  // The app cannot name another project.
  const other = await translate(deviceA, ['a'], {
    model: 'projects/x/locations/us-central1/models/general/translation-llm',
  });
  assert.equal(other.status, 400);
});

test('a device over its limit is refused, others still get through', async () => {
  // deviceA used 2 of 3 images.
  const over = await vision(deviceA, 2);
  assert.equal(over.status, 429);
  assert.equal(over.headers.get('X-Kuchie-Free'), 'limit');
  const ok = await vision(deviceA, 1);
  assert.equal(ok.status, 200);
  const other = await vision(deviceB, 1);
  assert.equal(other.status, 200);
});

test('the whole day is capped across devices', async () => {
  // 4 of 5 images used today.
  const res = await vision('c'.repeat(32), 2);
  assert.equal(res.status, 429);
  assert.equal((await vision('c'.repeat(32), 1)).status, 200);
  assert.equal((await vision('d'.repeat(32), 1)).status, 429);
});

test('characters count per device', async () => {
  assert.equal((await translate(deviceB, ['x'.repeat(18)])).status, 200);
  assert.equal((await translate(deviceB, ['x'.repeat(5)])).status, 429);
});

test("a refusal of the owner's key is not passed on", async () => {
  failNext = { code: 400, message: 'API key not valid. Please pass a valid API key.' };
  const res = await translate('e'.repeat(32), ['ok']);
  assert.equal(res.status, 503);
  assert.doesNotMatch(await res.text(), /API key/);
});

test('a refused request is not counted', async () => {
  failNext = { code: 400, message: 'Invalid Value' };
  const device = 'f'.repeat(32);
  assert.equal((await translate(device, ['x'.repeat(15)])).status, 400);
  assert.equal((await translate(device, ['x'.repeat(15)])).status, 200);
});

test('no device id, no service', async () => {
  assert.equal((await vision('nope')).status, 400);
});

test('image addresses are refused', () => {
  assert.equal(
    checkVision({
      requests: [
        { image: { source: { imageUri: 'https://x' } }, features: [{ type: 'TEXT_DETECTION' }] },
      ],
    }),
    'Images must be uploaded',
  );
  assert.equal(
    checkVision({
      requests: [{ image: { content: 'A' }, features: [{ type: 'LABEL_DETECTION' }] }],
    }),
    'Only text detection',
  );
});

test('without LLM_PROJECT, Translation LLM is refused', () => {
  assert.equal(
    checkTranslate({ q: ['a'], target: 'en', model: 'translation-llm' }, {}),
    'Translation LLM is not available',
  );
});

test('too much text is refused', () => {
  assert.equal(checkTranslate({ q: ['x'.repeat(30001)], target: 'en' }), 'Too much text');
});

test('the free period ends after its last day, or when turned off', () => {
  const env = { ENABLED: 'true', FREE_UNTIL: '2027-03-01', GOOGLE_API_KEY: 'k' };
  assert.equal(status(env, new Date('2027-03-01T23:59:00Z')).active, true);
  assert.deepEqual(status(env, new Date('2027-03-02T00:00:00Z')), { active: false });
  assert.equal(status({ ...env, ENABLED: 'false' }).active, false);
  assert.equal(status({ ...env, GOOGLE_API_KEY: '' }).active, false);
});
