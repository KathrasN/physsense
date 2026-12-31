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

const PRIVACY_PAGE = "<!DOCTYPE html><html lang=\"en\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"><title>PhysSense privacy policy</title><style>:root{color-scheme:light dark}body{font:17px/1.55 system-ui,sans-serif;max-width:42rem;margin:0 auto;padding:2rem 1.25rem 4rem;overflow-wrap:anywhere}h1,h2,h3{line-height:1.2}h2{margin-top:2.2em}</style></head><body><h1>PhysSense privacy policy</h1>\n<p><strong>Effective date:</strong> 31 December 2026</p>\n<p><strong>App:</strong> PhysSense (Android <code>com.physsense.phys_sense</code>, iOS <code>com.physsense.physSense</code>) and its web version</p>\n<p><strong>Published by:</strong> Kathras</p>\n<p><strong>Contact:</strong> restingphilosopher@gmail.com</p>\n<h2>Summary</h2>\n<ul>\n<li>PhysSense uses sensors, the microphone, the camera and location only while it is open on your screen.</li>\n<li>If you allow location, it sends coordinates rounded to about 1 km to Open-Meteo, and your area (about 11 km) to PhysSense's own server, to look up outdoor conditions. It makes no other network requests unless you open a link.</li>\n<li>Sound is analysed in memory and never saved or sent.</li>\n<li>There are no accounts, ads, analytics or tracking. The server keeps no record of who asked.</li>\n</ul>\n<h2>What the app uses</h2>\n<p>The app explains each permission before the system asks for it. You can refuse any of them; only the features that need it stop working.</p>\n<h3>Location</h3>\n<p>Once you allow location, the app follows your position for as long as it is open on your screen, and stops when you leave it. It uses the position in three ways:</p>\n<ol>\n<li><strong>Outdoor conditions.</strong> Latitude and longitude are rounded to two decimals, about 1 km, and sent to Open-Meteo. They are rounded to one decimal, about 11 km, and sent to PhysSense's server. The nearest measuring station is then picked on your phone. This happens when the app opens, when you refresh, about every 10 minutes, and when you have moved more than 1 km.</li>\n<li><strong>Altitude.</strong> The altitude in the position fix is processed on your phone and is not sent.</li>\n<li><strong>True north.</strong> On Android, the phone works out the difference between magnetic and true north at your position. Nothing is sent.</li>\n</ol>\n<p>Approximate location is enough for outdoor conditions. The app keeps recent positions in memory only and does not build a location history. It never asks for location in the background.</p>\n<p>On Android 9 and earlier, the system also requires location permission before an app can read mobile signal strength.</p>\n<h3>Microphone</h3>\n<p>The microphone runs only after you start it. It stops when you stop it, switch to another tab or leave the app. Short blocks of sound are analysed in memory to work out sound level and frequencies, and are then discarded. Sound is never written to a file or sent.</p>\n<h3>Motion, steps and other sensors</h3>\n<p>Pressure, light, acceleration, rotation, magnetic field, step counts, heat state, battery temperature and signal strength are read on your phone and are not sent anywhere. Android asks for activity permission before the app can count steps. iOS asks for motion permission before it can count steps or read the barometer.</p>\n<h3>Web version</h3>\n<p>The web version runs in your browser and follows this policy with these differences:</p>\n<ul>\n<li>It uses only location, the microphone and the motion sensors. Your browser asks before it shares them. iPhones always ask for motion; many other browsers share it without asking.</li>\n<li>It cannot read air pressure, light, magnetic field, steps, heat, battery temperature or signal strength, and does not use the camera.</li>\n<li>Opening the page downloads it from GitHub Pages, so GitHub sees your IP address and standard request headers, as any website does. See <a href=\"https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement\">GitHub's privacy statement</a>. After that, the page contacts only Open-Meteo and PhysSense's server.</li>\n<li>It sets no cookies. Settings are kept in your browser's storage for the site. Clear the site's data in your browser to remove them.</li>\n<li>Exported files go to your browser's share sheet or downloads folder.</li>\n</ul>\n<h3>Camera (iOS only, optional)</h3>\n<p>If you turn on the camera light estimate, the app runs the camera to read its exposure settings: ISO, shutter time and aperture. Camera frames are discarded as they arrive. No photo or video is saved or sent. The Android app does not use the camera.</p>\n<h2>What other computers receive</h2>\n<h3>Open-Meteo</h3>\n<p>Requests go over HTTPS to <code>api.open-meteo.com</code> and <code>air-quality-api.open-meteo.com</code>. Each contains:</p>\n<ul>\n<li>latitude and longitude, rounded to two decimals</li>\n<li>the names of the values requested, such as temperature or PM2.5</li>\n</ul>\n<p>Open-Meteo states that its server logs may contain IP addresses and coordinates and are deleted after 90 days. See <a href=\"https://open-meteo.com/en/terms\">Open-Meteo's terms and privacy information</a>.</p>\n<h3>PhysSense's server</h3>\n<p>The server runs on Cloudflare. Requests go over HTTPS and contain your area, rounded to one decimal, and the numbers of sensors at up to three stations near you. Those stations can suggest which part of a city you are in.</p>\n<p>The server passes the area and sensor numbers to OpenAQ, without your IP address or anything else about you. It keeps OpenAQ's answers for about 30 minutes so that others nearby can use them. It does not store who asked. Cloudflare handles your IP address to deliver the answer and to protect its network; see <a href=\"https://www.cloudflare.com/privacypolicy/\">Cloudflare's privacy policy</a>. See also <a href=\"https://docs.openaq.org/about/terms\">OpenAQ's terms</a>.</p>\n<h3>Both</h3>\n<p>As with any website, Open-Meteo and the server see your IP address and standard request headers. The app adds no name, account or device identifier.</p>\n<h2>What is stored on your phone</h2>\n<ul>\n<li><strong>Settings:</strong> microphone trim and the kind of device it was matched to, accelerometer calibration, sea-level pressure, units, the camera light choice and whether you accepted the first-run notice and finished or skipped the setup. Android backup and device transfer are turned off for the app. On iOS, settings may be included in your device backups.</li>\n<li><strong>Outdoor data and history graphs:</strong> in memory only, gone when the app closes.</li>\n<li><strong>Recordings:</strong> in memory until you export them. They contain sensor readings, times and outdoor values, but no sound, coordinates or station names. Values such as altitude and weather could still hint at where you were.</li>\n<li><strong>Exported files:</strong> when you export, the app writes a file to its temporary storage and opens the system share sheet. You choose where it goes. The app deletes earlier exports when you make a new one, so the latest file can remain until then, or until the system clears temporary files.</li>\n</ul>\n<h2>Your choices</h2>\n<ul>\n<li>Change permissions at any time in your phone's settings.</li>\n<li>Reset the app's settings on its Settings screen.</li>\n<li>Uninstall the app to remove everything it stored on the phone. Files you shared elsewhere, and any device backups, are not affected.</li>\n</ul>\n<p>The publisher holds no data about you, so there is nothing for it to look up or delete. For the logs of Open-Meteo or Cloudflare, contact them.</p>\n<h2>Children</h2>\n<p>PhysSense is a general-audience app. It has no accounts, ads or social features and does not knowingly collect personal information from children.</p>\n<h2>Changes</h2>\n<p>If the app's handling of data changes, this policy and its effective date will be updated.</p>\n<h2>Contact</h2>\n<ul>\n<li>Email: restingphilosopher@gmail.com</li>\n</ul></body></html>";
