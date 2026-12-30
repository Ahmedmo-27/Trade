import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { after, before, beforeEach, test } from 'node:test';
import { createApp } from './app.mjs';

const listen = (server) =>
  new Promise((resolve) => {
    server.listen(0, '127.0.0.1', () =>
      resolve(`http://127.0.0.1:${server.address().port}`));
  });

const user = '11111111-1111-4111-8111-111111111111';
const id = '22222222-2222-4222-8222-222222222222';
const token = `h.${Buffer.from(JSON.stringify({ sub: user })).toString('base64url')}.s`;
const jpeg = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3]);

let calls, reply, baseUrl, app;
const notified = [];
const fakeSupabase = createServer(async (req, res) => {
  const chunks = [];
  for await (const chunk of req) chunks.push(chunk);
  const raw = Buffer.concat(chunks);
  const json = req.headers['content-type'] === 'application/json';
  calls.push({
    method: req.method, path: decodeURIComponent(req.url), headers: req.headers,
    body: json ? JSON.parse(raw) : raw,
  });
  res.writeHead(reply[0], { 'Content-Type': 'application/json' });
  res.end(Buffer.isBuffer(reply[1]) ? reply[1] : reply[1] === undefined ? '' : JSON.stringify(reply[1]));
});

before(async () => {
  app = createApp(await listen(fakeSupabase), 'publishable-key', {
    push: {
      secret: 'hook',
      findTokens: async (owner) => [`phone of ${owner}`],
      send: async (message) => (notified.push(message.token), 'sent'),
    },
  });
  baseUrl = await listen(app);
});
beforeEach(() => {
  calls = [];
  notified.length = 0;
  reply = [200, { id: 'p1', status: 'pending' }];
});
after(() => {
  app.close();
  fakeSupabase.close();
});

const send = (method, path, body, headers = { Authorization: `Bearer ${token}` }) =>
  fetch(baseUrl + path, {
    method,
    headers,
    body: body === undefined || typeof body === 'string' || Buffer.isBuffer(body)
      ? body : JSON.stringify(body),
  });
const post = (path, body, headers) => send('POST', path, body, headers);

const trade = { listing_ids: ['b', 'a'], versions: [2, 1] };

test('health check needs no sign-in', async () => {
  assert.equal((await fetch(`${baseUrl}/health`)).status, 200);
});

test('create forwards ordered listings as the signed-in user', async () => {
  const res = await post('/proposals', { ...trade, user_id: 'someone-else' });
  assert.equal(res.status, 200);
  assert.deepEqual(await res.json(), { id: 'p1', status: 'pending' });
  assert.equal(calls.length, 1);
  assert.equal(calls[0].path, '/rest/v1/rpc/create_proposal');
  assert.equal(calls[0].headers.authorization, `Bearer ${token}`);
  assert.equal(calls[0].headers.apikey, 'publishable-key');
  assert.deepEqual(calls[0].body, trade);
});

test('create forwards extra cash', async () => {
  assert.equal((await post('/proposals', { ...trade, cash: 500 })).status, 200);
  assert.deepEqual(calls[0].body, { ...trade, cash: 500 });
});

test('simultaneous callers keep their own tokens', async () => {
  const tokens = ['Bearer one', 'Bearer two', 'Bearer three'];
  await Promise.all(tokens.map((Authorization) =>
    post('/proposals', trade, { Authorization })));
  assert.deepEqual(
    calls.map((call) => call.headers.authorization).sort(), tokens.sort());
});

test('respond forwards the proposal and the decision', async () => {
  assert.equal((await post(`/proposals/${id}/respond`, { accept: false })).status, 200);
  assert.equal(calls[0].path, '/rest/v1/rpc/respond_to_proposal');
  assert.deepEqual(calls[0].body, { proposal_id: id, accept: false });
});

test('bad requests never reach Supabase', async () => {
  for (const [method, path] of [
    ['POST', '/proposals'], ['GET', '/proposals'], ['POST', '/listings'], ['GET', '/contacts'],
    ['GET', `/traders/${id}`], ['GET', `/traders/${id}/listings`],
    ['GET', '/reports'], ['POST', '/photos'], ['PUT', '/auth/user'], ['DELETE', `/favorites/${id}`],
  ]) assert.equal((await send(method, path, undefined, {})).status, 401, `${method} ${path}`);
  assert.equal((await post('/proposals', '{')).status, 400);
  assert.equal((await post('/proposals', 'null')).status, 400);
  assert.equal((await post('/listings', [])).status, 400);
  assert.equal((await post(`/proposals/${id}/respond`, { accept: 'false' })).status, 400);
  assert.equal((await post(`/proposals/${id}/cash`, { cash: '5' })).status, 400);
  assert.equal((await post('/proposals', { ...trade, cash: '500' })).status, 400);
  assert.equal((await post('/proposals', 'x'.repeat(200_000))).status, 413);
  assert.equal((await post('/other', {})).status, 404);
  // Nothing from the path or query can add a filter of its own.
  assert.equal((await send('DELETE', '/favorites/x&or=(a)')).status, 404);
  assert.equal((await send('PATCH', `/listings/${id}?version=1%26status=eq.x`, {})).status, 400);
  assert.equal((await send('PATCH', `/listings/${id}`, {})).status, 400);
  assert.equal(calls.length, 0);
});

test('a trader profile and their active listings are read as the caller', async () => {
  reply = [200, { id, name: 'Sara', photo: null, reports: 1 }];
  assert.deepEqual(await (await send('GET', `/traders/${id}`)).json(), reply[1]);
  assert.equal(calls[0].path, '/rest/v1/rpc/trader_profile');
  assert.deepEqual(calls[0].body, { trader: id });
  assert.equal(calls[0].headers.authorization, `Bearer ${token}`);
  reply = [200, []];
  assert.equal((await send('GET', `/traders/${id}/listings`)).status, 200);
  assert.match(calls[1].path, new RegExp(`owner_id=eq.${id}&status=eq.active`));
  reply = [200, null];
  assert.equal((await send('GET', `/traders/${id}`)).status, 404);
});

test('Supabase errors keep their status and code', async () => {
  reply = [403, { code: '42501', message: 'Not a participant' }];
  const res = await post(`/proposals/${id}/respond`, { accept: true });
  assert.equal(res.status, 403);
  assert.deepEqual(await res.json(), { error: 'Not a participant', code: '42501' });
});

test('an unreachable Supabase is a 502', async () => {
  const offline = createApp('http://127.0.0.1:1', 'publishable-key');
  const url = await listen(offline);
  const headers = { Authorization: `Bearer ${token}` };
  const results = await Promise.all([
    fetch(`${url}/proposals`, { method: 'POST', headers, body: JSON.stringify(trade) }),
    fetch(`${url}/photos/${user}/${id}`),
  ]);
  offline.close();
  assert.deepEqual(results.map((res) => res.status), [502, 502]);
});

test('sign-in goes through Supabase Auth and keeps its error code', async () => {
  reply = [400, { code: 400, error_code: 'invalid_credentials', msg: 'Invalid login credentials' }];
  const res = await post('/auth/login', { email: 'a@b.c', password: 'x', extra: 1 }, {});
  assert.equal(res.status, 400);
  assert.deepEqual(await res.json(),
    { error: 'Invalid login credentials', code: 'invalid_credentials' });
  assert.equal(calls[0].path, '/auth/v1/token?grant_type=password');
  assert.deepEqual(calls[0].body, { email: 'a@b.c', password: 'x' });
});

test('guests read listings without a token, and only listings', async () => {
  reply = [200, [{ id }]];
  const res = await send('GET', '/listings?offset=250&limit=250', undefined, {});
  assert.deepEqual(await res.json(), [{ id }]);
  assert.equal(calls[0].headers.authorization, undefined);
  assert.match(calls[0].path, /offset=250&limit=250$/);
});

test('a listing changed elsewhere is a conflict', async () => {
  reply = [200, []];
  assert.equal((await send('PATCH', `/listings/${id}?version=3`, { have: 'Camera' })).status, 409);
  assert.match(calls[0].path, new RegExp(`id=eq.${id}&version=eq.3&status=eq.active`));
  reply = [200, [{ id, status: 'withdrawn' }]];
  assert.equal((await send('DELETE', `/listings/${id}?version=3`)).status, 200);
  assert.deepEqual(calls[1].body, { status: 'withdrawn' });
});

test('an empty reply from the database is still a success', async () => {
  reply = [200, undefined];
  const res = await send('PUT', '/contacts', { name: 'Aly', phone: '01012345678', user_id: id });
  assert.equal(res.status, 200);
  assert.equal(await res.json(), null);
  assert.deepEqual(calls[0].body, { user_id: user, name: 'Aly', phone: '01012345678' });
});

test('a photo is stored in the sender\'s folder and can be viewed', async () => {
  const res = await post('/photos', jpeg);
  assert.equal(res.status, 201);
  const { key } = await res.json();
  assert.match(key, new RegExp(`^${user}/[0-9a-f-]{36}$`));
  assert.equal(calls[0].path, `/storage/v1/object/listing-photos/${key}`);
  assert.equal(calls[0].headers['content-type'], 'image/jpeg');
  assert.deepEqual(calls[0].body, jpeg);

  reply = [200, jpeg];
  const photo = await fetch(`${baseUrl}/photos/${key}`);
  assert.equal(photo.headers.get('content-type'), 'image/jpeg');
  assert.deepEqual(Buffer.from(await photo.arrayBuffer()), jpeg);
  // Supabase Storage answers 400 for a missing file.
  reply = [400, { message: 'Object not found' }];
  assert.equal((await fetch(`${baseUrl}/photos/${key}`)).status, 404);
});

test('other files and large photos are refused', async () => {
  assert.equal((await post('/photos', '<script>')).status, 415);
  assert.equal((await post('/photos', Buffer.concat([jpeg, Buffer.alloc(5 * 1024 * 1024)]))).status, 413);
  assert.equal(calls.length, 0);
});

test('only the database can send notifications', async () => {
  const event = {
    type: 'INSERT', table: 'app_proposal_participants',
    record: { user_id: 'sara', item: 'Camera', proposal_id: id, decision: 'pending' },
  };
  assert.equal((await post('/notifications', event, {})).status, 403);
  assert.equal((await post('/notifications', event, { 'x-webhook-secret': 'wrong' })).status, 403);
  assert.deepEqual(notified, []);
  assert.equal((await post('/notifications', event, { 'x-webhook-secret': 'hook' })).status, 200);
  assert.deepEqual(notified, ['phone of sara']);
});
