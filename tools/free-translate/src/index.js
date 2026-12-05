// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

// Kuchie's free Google Cloud translation: the app sends what it would send
// to Cloud Vision and Cloud Translation, and this Worker passes it on with
// the owner's key until FREE_UNTIL. The key never leaves the Worker; pages
// and text are passed through and never stored.

import { DurableObject } from 'cloudflare:workers';

import {
  MAX_BODY_BYTES,
  TRANSLATE_PATH,
  VISION_PATH,
  checkTranslate,
  checkVision,
  readLimits,
  status,
  utcDay,
} from './rules.js';

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (request.method === 'GET' && url.pathname === '/status') {
      return json(200, status(env));
    }
    if (request.method !== 'POST') return googleError(404, 'Not found');
    if (url.pathname !== VISION_PATH && url.pathname !== TRANSLATE_PATH) {
      return googleError(404, 'Not found');
    }

    const state = status(env);
    if (!state.active) {
      return googleError(
        403,
        "Kuchie's free translation has ended. Add your own Google Cloud key.",
        { 'X-Kuchie-Free': 'ended' },
      );
    }

    const device = request.headers.get('X-Kuchie-Device') ?? '';
    if (!/^[0-9a-f]{32}$/.test(device)) {
      return googleError(400, 'Update Kuchie to use free translation.');
    }
    const size = Number(request.headers.get('Content-Length') ?? 0);
    if (size > MAX_BODY_BYTES) return googleError(413, 'Request too large');

    let body;
    try {
      body = await request.json();
    } catch {
      return googleError(400, 'Not JSON');
    }
    const checked =
      url.pathname === VISION_PATH
        ? checkVision(body)
        : checkTranslate(body, env);
    if (typeof checked === 'string') return googleError(400, checked);

    const quota = env.QUOTA.get(env.QUOTA.idFromName('quota'));
    const usage = {
      day: utcDay(),
      device,
      ip: await ipTag(request.headers.get('CF-Connecting-IP') ?? ''),
      images: checked.images,
      chars: checked.chars,
    };
    const limits = readLimits(env);
    const reserved = await quota.reserve(usage, limits);
    if (!reserved) {
      return googleError(
        429,
        "Today's free translation is used up. It comes back at 00:00 UTC, " +
          'or add your own Google Cloud key.',
        { 'X-Kuchie-Free': 'limit' },
      );
    }

    const upstream =
      url.pathname === VISION_PATH ? env.VISION_URL : env.TRANSLATE_URL;
    let answer;
    try {
      answer = await fetch(upstream, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json; charset=utf-8',
          'X-Goog-Api-Key': env.GOOGLE_API_KEY,
        },
        body: JSON.stringify(checked.body),
      });
    } catch {
      await quota.release(usage);
      return googleError(502, 'Could not reach Google');
    }
    // Google's refusals are not counted against the day.
    if (!answer.ok) await quota.release(usage);
    if (answer.status === 400 || answer.status === 401 || answer.status === 403) {
      // Never pass on a refusal of the owner's key: the app would tell the
      // reader to check a key they do not have.
      const text = await answer.text();
      if (/api key|permission|billing/i.test(text)) {
        return googleError(503, 'Free translation is unavailable right now.');
      }
      return new Response(text, {
        status: answer.status,
        headers: { 'Content-Type': 'application/json; charset=utf-8' },
      });
    }
    return new Response(answer.body, {
      status: answer.status,
      headers: { 'Content-Type': 'application/json; charset=utf-8' },
    });
  },
};

/// The address, hashed with the day so it cannot be followed across days
/// and is never stored as it is.
async function ipTag(ip) {
  const data = new TextEncoder().encode(`${utcDay()}|${ip}`);
  const hash = new Uint8Array(await crypto.subtle.digest('SHA-256', data));
  return [...hash.slice(0, 12)]
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

function json(status, value, headers = {}) {
  return new Response(JSON.stringify(value), {
    status,
    headers: { 'Content-Type': 'application/json; charset=utf-8', ...headers },
  });
}

/// An error shaped like Google's, which the app already reads.
function googleError(code, message, headers = {}) {
  return json(code, { error: { code, message } }, headers);
}

/// Today's use, for the whole service, per device and per address. One
/// instance, so a check and its count never race.
export class Quota extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.sql = ctx.storage.sql;
    this.sql.exec(
      `CREATE TABLE IF NOT EXISTS usage (
        day TEXT NOT NULL,
        who TEXT NOT NULL,
        images INTEGER NOT NULL DEFAULT 0,
        chars INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (day, who)
      )`,
    );
  }

  /// Counts [usage] when it fits every limit; false, counting nothing,
  /// when it does not.
  reserve(usage, limits) {
    const { day, device, ip, images, chars } = usage;
    this.sql.exec('DELETE FROM usage WHERE day < ?', day);
    const rows = [
      ['all', limits.dayImages, limits.dayChars],
      [`d:${device}`, limits.deviceImages, limits.deviceChars],
      [`i:${ip}`, limits.ipImages, limits.ipChars],
    ];
    for (const [who, maxImages, maxChars] of rows) {
      const used = this.sql
        .exec('SELECT images, chars FROM usage WHERE day = ? AND who = ?', day, who)
        .toArray()[0] ?? { images: 0, chars: 0 };
      if (used.images + images > maxImages || used.chars + chars > maxChars) {
        return false;
      }
    }
    for (const [who] of rows) {
      this.sql.exec(
        `INSERT INTO usage (day, who, images, chars) VALUES (?, ?, ?, ?)
         ON CONFLICT (day, who) DO UPDATE SET
           images = images + excluded.images,
           chars = chars + excluded.chars`,
        day,
        who,
        images,
        chars,
      );
    }
    return true;
  }

  /// Gives back what [reserve] counted for a request Google refused.
  release(usage) {
    const { day, device, ip, images, chars } = usage;
    for (const who of ['all', `d:${device}`, `i:${ip}`]) {
      this.sql.exec(
        `UPDATE usage SET images = MAX(images - ?, 0), chars = MAX(chars - ?, 0)
         WHERE day = ? AND who = ?`,
        images,
        chars,
        day,
        who,
      );
    }
  }
}
