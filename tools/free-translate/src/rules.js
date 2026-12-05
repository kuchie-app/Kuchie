// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

// What the free Worker accepts and when it runs, kept apart from the
// Worker so it can be tested in Node.

export const VISION_PATH = '/v1/images:annotate';
export const TRANSLATE_PATH = '/language/translate/v2';

// Vision takes 16 images per request; Kuchie sends at most that.
const MAX_IMAGES_PER_REQUEST = 16;
const MAX_CHARS_PER_REQUEST = 30000;
export const MAX_BODY_BYTES = 24 * 1024 * 1024;
const VISION_FEATURES = new Set(['DOCUMENT_TEXT_DETECTION', 'TEXT_DETECTION']);

/// Whether the free period runs, and until which day (inclusive, UTC).
export function status(env, now = new Date()) {
  const until = /^\d{4}-\d{2}-\d{2}$/.test(env.FREE_UNTIL ?? '')
    ? env.FREE_UNTIL
    : null;
  const active =
    env.ENABLED === 'true' &&
    until !== null &&
    typeof env.GOOGLE_API_KEY === 'string' &&
    env.GOOGLE_API_KEY.length > 0 &&
    utcDay(now) <= until;
  return active ? { active, until } : { active: false };
}

/// Only text detection on uploaded images: an image address would make
/// Google fetch any URL with the owner's key.
export function checkVision(body) {
  const requests = body?.requests;
  if (!Array.isArray(requests) || requests.length === 0) return 'No images';
  if (requests.length > MAX_IMAGES_PER_REQUEST) return 'Too many images';
  const clean = [];
  for (const item of requests) {
    const content = item?.image?.content;
    if (typeof content !== 'string' || content.length === 0) {
      return 'Images must be uploaded';
    }
    const features = item.features;
    if (
      !Array.isArray(features) ||
      features.length !== 1 ||
      !VISION_FEATURES.has(features[0]?.type)
    ) {
      return 'Only text detection';
    }
    const entry = {
      image: { content },
      features: [{ type: features[0].type }],
    };
    const hints = item.imageContext?.languageHints;
    if (Array.isArray(hints) && hints.every((h) => typeof h === 'string')) {
      entry.imageContext = { languageHints: hints.slice(0, 3) };
    }
    clean.push(entry);
  }
  return { body: { requests: clean }, images: clean.length, chars: 0 };
}

/// The standard model, or Translation LLM in the owner's project
/// (LLM_PROJECT) when the app asks for it: the app never names a project.
/// Without LLM_PROJECT a request for it is refused, and the app falls back
/// to the standard model.
export function checkTranslate(body, env = {}) {
  const q = typeof body?.q === 'string' ? [body.q] : body?.q;
  if (!Array.isArray(q) || q.length === 0 || q.length > 128) {
    return 'Send 1 to 128 texts';
  }
  if (!q.every((t) => typeof t === 'string')) return 'Texts must be strings';
  const chars = q.reduce((sum, t) => sum + t.length, 0);
  if (chars > MAX_CHARS_PER_REQUEST) return 'Too much text';
  if (typeof body.target !== 'string' || body.target.length > 16) {
    return 'No target language';
  }
  const clean = { q, target: body.target, format: 'text' };
  if (typeof body.source === 'string' && body.source.length <= 16) {
    clean.source = body.source;
  }
  if (body.model !== undefined) {
    const project = env.LLM_PROJECT ?? '';
    if (body.model !== 'translation-llm' || !/^[a-z][a-z0-9-]{4,29}$/.test(project)) {
      return 'Translation LLM is not available';
    }
    const location = env.LLM_LOCATION || 'us-central1';
    clean.model =
      `projects/${project}/locations/${location}/models/general/translation-llm`;
  }
  return { body: clean, images: 0, chars };
}

export function readLimits(env) {
  const n = (value, fallback) => {
    const parsed = Number(value);
    return Number.isFinite(parsed) && parsed >= 0 ? parsed : fallback;
  };
  return {
    dayImages: n(env.DAILY_IMAGES, 1000),
    dayChars: n(env.DAILY_CHARS, 90000),
    deviceImages: n(env.DEVICE_DAILY_IMAGES, 200),
    deviceChars: n(env.DEVICE_DAILY_CHARS, 20000),
    ipImages: n(env.IP_DAILY_IMAGES, 400),
    ipChars: n(env.IP_DAILY_CHARS, 40000),
  };
}

export function utcDay(now = new Date()) {
  return now.toISOString().slice(0, 10);
}

