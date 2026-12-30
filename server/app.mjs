import { createServer } from 'node:http';
import { randomUUID } from 'node:crypto';
import { notify } from './push.mjs';

const MAX_BODY = 20_000;
const MAX_PHOTO = 5 * 1024 * 1024;
const BUCKET = 'listing-photos';
const ID = '([0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12})';

class HttpError extends Error {
  constructor(status, message, code) {
    super(message);
    Object.assign(this, { status, code });
  }
}

// Trust the bytes, not the caller's Content-Type.
function imageType(bytes) {
  const starts = (at, ...values) => values.every((value, i) => bytes[at + i] === value);
  if (starts(0, 0xff, 0xd8, 0xff)) return 'image/jpeg';
  if (starts(0, 0x89, 0x50, 0x4e, 0x47)) return 'image/png';
  if (starts(0, 0x52, 0x49, 0x46, 0x46) && starts(8, 0x57, 0x45, 0x42, 0x50)) return 'image/webp';
  return null;
}

async function readBody(req, limit, message) {
  const chunks = [];
  let size = 0;
  for await (const chunk of req) {
    size += chunk.length;
    if (size <= limit) chunks.push(Buffer.from(chunk));
  }
  if (size > limit) throw new HttpError(413, message);
  return Buffer.concat(chunks);
}

async function readJson(req) {
  let body;
  try {
    body = JSON.parse(await readBody(req, MAX_BODY, 'Body too large'));
  } catch (error) {
    if (error instanceof HttpError) throw error;
    throw new HttpError(400, 'Body must be JSON');
  }
  if (body === null || typeof body !== 'object' || Array.isArray(body)) {
    throw new HttpError(400, 'Body must be a JSON object');
  }
  return body;
}

// The caller's ID, only for naming their folder. Supabase verifies the token itself.
function userIdOf(token) {
  try {
    return JSON.parse(Buffer.from(token.split('.')[1], 'base64url')).sub;
  } catch {
    throw new HttpError(401, 'Sign in first');
  }
}

const wholeNumber = (value, name) => {
  if (!/^\d{1,9}$/.test(value ?? '')) throw new HttpError(400, `${name} must be a whole number`);
  return value;
};

/**
 * The app's only backend. Supabase holds the data behind it.
 * `push` ({ secret, ...see push.mjs }) turns on phone notifications.
 */
export function createApp(supabaseUrl, publishableKey, { push } = {}) {
  // Runs as the caller, so auth.uid() and row-level security apply in Postgres.
  async function supabase(token, method, path, { body, prefer, type = 'application/json' } = {}) {
    let response;
    try {
      response = await fetch(new URL(path, supabaseUrl), {
        method,
        redirect: 'error',
        signal: AbortSignal.timeout(12000),
        headers: {
          apikey: publishableKey,
          ...(token && { Authorization: 'Bearer ' + token }),
          ...(body !== undefined && { 'Content-Type': type }),
          ...(prefer && { Prefer: prefer }),
        },
        body: body === undefined || Buffer.isBuffer(body) ? body : JSON.stringify(body),
      });
      const text = await response.text();
      const result = text ? JSON.parse(text) : null;
      if (response.ok) return result;
      throw new HttpError(response.status,
        result?.message ?? result?.msg ?? result?.error_description ?? 'Request failed',
        result?.error_code ?? result?.code);
    } catch (error) {
      if (error instanceof HttpError) throw error;
      throw new HttpError(502, 'Supabase is unreachable');
    }
  }

  const rest = (token, method, path, options) => supabase(token, method, '/rest/v1/' + path, options);
  const rpc = (token, fn, args) => rest(token, 'POST', 'rpc/' + fn, { body: args });
  const auth = (token, method, path, body) => supabase(token, method, '/auth/v1/' + path, { body });
  const row = { prefer: 'return=representation' };

  // No row matches when the listing was edited, traded or belongs to someone else.
  async function changeListing(token, id, version, body) {
    const rows = await rest(token, 'PATCH',
      `app_listings?id=eq.${id}&version=eq.${wholeNumber(version, 'version')}&status=eq.active`,
      { body, ...row });
    if (!rows.length) throw new HttpError(409, 'This listing has changed. Refresh and try again.');
    return rows[0];
  }

  async function uploadPhoto({ token, req }) {
    const body = await readBody(req, MAX_PHOTO, 'Photo is over 5 MB');
    const type = imageType(body);
    if (!type) throw new HttpError(415, 'Use a JPEG, PNG or WebP photo');
    const key = `${userIdOf(token)}/${randomUUID()}`;
    await supabase(token, 'POST', `/storage/v1/object/${BUCKET}/${key}`, { body, type });
    return [201, { key }];
  }

  async function photo({ params: [owner, name] }) {
    let response;
    try {
      response = await fetch(
        new URL(`/storage/v1/object/public/${BUCKET}/${owner}/${name}`, supabaseUrl),
        { redirect: 'error', signal: AbortSignal.timeout(20000) });
      if (!response.ok) {
        await response.body?.cancel();
        throw new HttpError(response.status >= 500 ? 502 : 404, 'Photo not found');
      }
      const bytes = Buffer.from(await response.arrayBuffer());
      return [200, bytes, {
        'Content-Type': imageType(bytes) ?? 'application/octet-stream',
        'X-Content-Type-Options': 'nosniff',
        // A key is never reused, so its photo never changes.
        'Cache-Control': 'public, max-age=31536000, immutable',
      }];
    } catch (error) {
      if (error instanceof HttpError) throw error;
      throw new HttpError(502, 'Supabase is unreachable');
    }
  }

  // Called by the database trigger in supabase/webhook.sql, not by the app.
  async function notifications({ req, json }) {
    if (!push?.secret || req.headers['x-webhook-secret'] !== push.secret) {
      throw new HttpError(403, 'Forbidden');
    }
    await notify(await json(), push);
    return { ok: true };
  }

  // [method, path, handler, who]. Everyone must sign in unless who says otherwise:
  // 'anyone' ignores the token, 'guest' uses it when there is one.
  const routes = [
    ['GET', '/health', () => ({ ok: true }), 'anyone'],
    ['POST', '/notifications', notifications, 'anyone'],

    ['POST', '/auth/signup', async ({ json }) => {
      const { email, password, data } = await json();
      return auth(null, 'POST', 'signup', { email, password, data });
    }, 'anyone'],
    ['POST', '/auth/login', async ({ json }) => {
      const { email, password } = await json();
      return auth(null, 'POST', 'token?grant_type=password', { email, password });
    }, 'anyone'],
    ['POST', '/auth/refresh', async ({ json }) => {
      const { refresh_token } = await json();
      return auth(null, 'POST', 'token?grant_type=refresh_token', { refresh_token });
    }, 'anyone'],
    ['POST', '/auth/logout', ({ token }) => auth(token, 'POST', 'logout?scope=local')],
    ['GET', '/auth/user', ({ token }) => auth(token, 'GET', 'user')],
    ['PUT', '/auth/user', async ({ token, json }) => {
      const { email, password, current_password, data } = await json();
      return auth(token, 'PUT', 'user', { email, password, current_password, data });
    }],

    ['GET', '/listings', ({ token, query }) => rest(token, 'GET',
      'app_listings?select=*&order=created_at.desc,id.desc'
      + `&offset=${wholeNumber(query.get('offset') ?? '0', 'offset')}`
      + `&limit=${wholeNumber(query.get('limit') ?? '250', 'limit')}`), 'guest'],
    ['POST', '/listings', async ({ token, json }) =>
      [201, (await rest(token, 'POST', 'app_listings', { body: await json(), ...row }))[0]]],
    ['PATCH', `/listings/${ID}`, async ({ token, params, query, json }) =>
      changeListing(token, params[0], query.get('version'), await json())],
    ['DELETE', `/listings/${ID}`, ({ token, params, query }) =>
      changeListing(token, params[0], query.get('version'), { status: 'withdrawn' })],

    ['GET', '/proposals', ({ token }) => rest(token, 'GET',
      'proposals?select=*,participants:app_proposal_participants(*)'
      + '&order=created_at.desc&participants.order=position.asc')],
    ['POST', '/proposals', async ({ token, json }) => {
      const { listing_ids, versions, cash } = await json();
      if (!Array.isArray(listing_ids) || !Array.isArray(versions)) {
        throw new HttpError(400, 'listing_ids and versions must be lists');
      }
      if (cash !== undefined && !Number.isInteger(cash)) {
        throw new HttpError(400, 'cash must be a whole number');
      }
      // Undefined cash is left out of the JSON, so plain offers are unchanged.
      return rpc(token, 'create_proposal', { listing_ids, versions, cash });
    }],
    ['POST', `/proposals/${ID}/respond`, async ({ token, params, json }) => {
      const { accept } = await json();
      if (typeof accept !== 'boolean') throw new HttpError(400, 'accept must be true or false');
      return rpc(token, 'respond_to_proposal', { proposal_id: params[0], accept });
    }],
    ['POST', `/proposals/${ID}/cash`, async ({ token, params, json }) => {
      const { cash } = await json();
      if (!Number.isInteger(cash)) throw new HttpError(400, 'cash must be a whole number');
      return rpc(token, 'request_cash', { proposal_id: params[0], cash });
    }],
    ['POST', `/proposals/${ID}/received`, ({ token, params }) =>
      rpc(token, 'confirm_received', { proposal_id: params[0] })],
    // shortcut: only the latest 200 messages, add paging if chats grow longer.
    ['GET', `/proposals/${ID}/messages`, ({ token, params }) => rest(token, 'GET',
      `messages?select=*&proposal_id=eq.${params[0]}&order=id.desc&limit=200`)],
    ['POST', `/proposals/${ID}/messages`, async ({ token, params, json }) => {
      const { body } = await json();
      return [201, (await rest(token, 'POST', 'messages',
        { body: { proposal_id: params[0], body }, ...row }))[0]];
    }],

    ['GET', `/traders/${ID}`, async ({ token, params }) => {
      const profile = await rpc(token, 'trader_profile', { trader: params[0] });
      if (!profile) throw new HttpError(404, 'Trader not found');
      return profile;
    }],
    // Row-level security leaves out the listings of blocked traders.
    ['GET', `/traders/${ID}/listings`, ({ token, params }) => rest(token, 'GET',
      `app_listings?select=*&owner_id=eq.${params[0]}&status=eq.active&order=created_at.desc,id.desc`)],

    ['GET', '/contacts', ({ token }) => rest(token, 'GET', 'trader_contacts?select=*')],
    ['PUT', '/contacts', async ({ token, json }) => {
      const { name, phone } = await json();
      return rest(token, 'POST', 'trader_contacts?on_conflict=user_id', {
        body: { user_id: userIdOf(token), name, phone },
        prefer: 'resolution=merge-duplicates',
      });
    }],

    ['GET', '/favorites', ({ token }) => rest(token, 'GET', 'favorites?select=listing_id')],
    ['PUT', `/favorites/${ID}`, ({ token, params }) => rest(token, 'POST', 'favorites',
      { body: { listing_id: params[0] }, prefer: 'resolution=ignore-duplicates' })],
    ['DELETE', `/favorites/${ID}`, ({ token, params }) =>
      rest(token, 'DELETE', `favorites?listing_id=eq.${params[0]}`)],

    ['GET', '/blocks', ({ token }) => rest(token, 'GET',
      'blocked_users?select=blocked_id,label&order=created_at.desc')],
    ['POST', '/blocks', async ({ token, json }) => {
      const { other, label } = await json();
      return rpc(token, 'block_trader', { other, label });
    }],
    ['DELETE', `/blocks/${ID}`, ({ token, params }) =>
      rest(token, 'DELETE', `blocked_users?blocked_id=eq.${params[0]}`)],

    ['GET', '/admin', async ({ token }) => ({ admin: await rpc(token, 'is_admin', {}) })],
    ['GET', '/reports', ({ token }) => rest(token, 'GET',
      'reports?select=*,listing:app_listings(*)&status=eq.open&order=created_at.asc')],
    ['POST', '/reports', async ({ token, json }) => {
      const { other, reason, details, about_listing, about_proposal } = await json();
      return rpc(token, 'report_trader', { other, reason, details, about_listing, about_proposal });
    }],
    ['POST', `/reports/${ID}/review`, async ({ token, params, json }) => {
      const { remove_listing } = await json();
      if (typeof remove_listing !== 'boolean') {
        throw new HttpError(400, 'remove_listing must be true or false');
      }
      return rpc(token, 'review_report', { report_id: params[0], remove_listing });
    }],

    ['POST', '/device-tokens', async ({ token, json }) =>
      rpc(token, 'register_device_token', { device_token: (await json()).token })],
    ['DELETE', '/device-tokens', async ({ token, json }) =>
      rpc(token, 'remove_device_token', { device_token: (await json()).token })],

    ['POST', '/photos', uploadPhoto],
    ['GET', `/photos/${ID}/${ID}`, photo, 'anyone'],
  ].map(([method, path, handler, who]) =>
    ({ method, pattern: new RegExp(`^${path}$`), handler, who }));

  async function handle(req) {
    const url = new URL(req.url, 'http://localhost');
    for (const { method, pattern, handler, who } of routes) {
      const match = method === req.method && url.pathname.match(pattern);
      if (!match) continue;
      const token = req.headers.authorization?.match(/^Bearer (\S+)$/i)?.[1];
      if (!token && !who) throw new HttpError(401, 'Sign in first');
      const result = await handler({
        req,
        token: who === 'anyone' ? null : token,
        params: match.slice(1),
        query: url.searchParams,
        json: () => readJson(req),
      });
      // A handler returns the body alone, or [status, body, headers].
      return Array.isArray(result) && Number.isInteger(result[0]) ? result : [200, result];
    }
    throw new HttpError(404, 'Not found');
  }

  return createServer(async (req, res) => {
    let status, body, headers;
    try {
      [status, body, headers] = await handle(req);
    } catch (error) {
      if (!(error instanceof HttpError)) console.error(error);
      [status, body] = error instanceof HttpError
        ? [error.status, { error: error.message, code: error.code }]
        : [500, { error: 'Server error' }];
    }
    res.writeHead(status, headers ?? { 'Content-Type': 'application/json' });
    res.end(Buffer.isBuffer(body) ? body : JSON.stringify(body ?? null));
  });
}
