// PhysSense station server, for Cloudflare Workers.
//
// Holds the OpenAQ key so that the app does not have to. It answers only the
// two questions the app asks, and keeps answers for half an hour because
// OpenAQ allows 60 calls a minute for all users together.
//
// The key is the secret OPENAQ_API_KEY in the Worker's settings. Never put it
// in this file.
//
// Edit worker.template.js or docs/PRIVACY_POLICY.md, then run
// tool/build_server.py to make worker.js.

const KEEP_SECONDS = 1800;

// Below OpenAQ's 60, because each Cloudflare location counts on its own.
const CALLS_PER_MINUTE = 50;

let minute = 0;
let calls = 0;
let pausedUntil = 0;

/** The OpenAQ address for a request, or null if the app never asks for it. */
function upstreamUrl(url, now) {
  if (url.pathname === '/v1/stations') {
    // One decimal is about 11 km, so a whole city shares one answer.
    const pattern = /^-?\d{1,3}\.\d$/;
    const lat = url.searchParams.get('lat') ?? '';
    const lon = url.searchParams.get('lon') ?? '';
    if (!pattern.test(lat) || !pattern.test(lon)) return null;
    if (Math.abs(lat) > 90 || Math.abs(lon) > 180) return null;
    return `https://api.openaq.org/v3/locations?coordinates=${lat},${lon}&radius=25000&limit=1000`;
  }
  const sensor = /^\/v1\/sensors\/(\d{1,10})\/hours$/.exec(url.pathname);
  if (sensor) {
    // Whole hours, so that requests within an hour share one answer.
    const from = new Date((Math.floor(now / 3600000) - 26) * 3600000);
    return `https://api.openaq.org/v3/sensors/${sensor[1]}/hours?datetime_from=${from.toISOString()}&limit=100`;
  }
  return null;
}

function problem(status, text, headers = {}) {
  return new Response(JSON.stringify({ error: text }), {
    status,
    headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', ...headers },
  });
}

async function answer(request, env, ctx) {
  if (request.method !== 'GET') return problem(405, 'Only GET is allowed.');
  const url = new URL(request.url);
  if (url.pathname === '/privacy') {
    return new Response(PRIVACY_PAGE, {
      headers: {
        'Content-Type': 'text/html; charset=utf-8',
        'Content-Security-Policy': "default-src 'none'; style-src 'unsafe-inline'",
        'Cache-Control': 'public, max-age=3600',
      },
    });
  }
  const now = Date.now();
  const upstream = upstreamUrl(url, now);
  if (!upstream) return problem(404, 'Not found.');
  if (!env.OPENAQ_API_KEY) return problem(503, 'The server has no OpenAQ key yet.');

  const cache = caches.default;
  const cacheKey = new Request(`${url.origin}/cache?for=${encodeURIComponent(upstream)}`);
  const kept = await cache.match(cacheKey);
  if (kept) return kept;

  const thisMinute = Math.floor(now / 60000);
  if (thisMinute !== minute) {
    minute = thisMinute;
    calls = 0;
  }
  if (now < pausedUntil || calls >= CALLS_PER_MINUTE) {
    return problem(503, 'Busy. Try again in a minute.', { 'Retry-After': '60' });
  }
  calls++;

  let reply;
  try {
    // Only the key is added: nothing about the caller is passed on.
    reply = await fetch(upstream, {
      headers: { 'X-API-Key': env.OPENAQ_API_KEY },
      signal: AbortSignal.timeout(8000),
    });
  } catch {
    return problem(502, 'OpenAQ did not answer.');
  }
  if (reply.status === 429) pausedUntil = now + 60000;
  if (!reply.ok) return problem(502, `OpenAQ answered ${reply.status}.`);

  const response = new Response(reply.body, {
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': `public, max-age=${KEEP_SECONDS}`,
    },
  });
  ctx.waitUntil(cache.put(cacheKey, response.clone()));
  return response;
}

export default {
  async fetch(request, env, ctx) {
    const response = await answer(request, env, ctx);
    // Lets the web version of PhysSense read the answers in a browser. They
    // are public and the same for everyone, so any website may.
    const open = new Response(response.body, response);
    open.headers.set('Access-Control-Allow-Origin', '*');
    return open;
  },
};

const PRIVACY_PAGE = /* PRIVACY_PAGE */ '';
