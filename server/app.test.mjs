import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { after, before, beforeEach, test } from 'node:test';
import { createApp } from './app.mjs';

const listen = (server) =>
  new Promise((resolve) => {
    server.listen(0, '127.0.0.1', () =>
      resolve(`http://127.0.0.1:${server.address().port}`));
  });

let calls;
let reply;
let baseUrl;
let app;
const fakeSupabase = createServer(async (req, res) => {
  let body = '';
  for await (const chunk of req) body += chunk;
  calls.push({ path: req.url, headers: req.headers, body: JSON.parse(body) });
  res.writeHead(reply[0], { 'Content-Type': 'application/json' });
  res.end(JSON.stringify(reply[1]));
});

before(async () => {
  app = createApp(await listen(fakeSupabase), 'publishable-key');
  baseUrl = await listen(app);
});
beforeEach(() => {
  calls = [];
  reply = [200, { id: 'p1', status: 'pending' }];
});
after(() => {
  app.close();
  fakeSupabase.close();
});

const post = (path, body, headers = { Authorization: 'Bearer user-token' }) =>
  fetch(baseUrl + path, {
    method: 'POST',
    headers,
    body: typeof body === 'string' ? body : JSON.stringify(body),
  });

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
  assert.equal(calls[0].headers.authorization, 'Bearer user-token');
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
  assert.equal((await post('/proposals/p1/respond', { accept: false })).status, 200);
  assert.equal(calls[0].path, '/rest/v1/rpc/respond_to_proposal');
  assert.deepEqual(calls[0].body, { proposal_id: 'p1', accept: false });
});

test('bad requests never reach Supabase', async () => {
  assert.equal((await post('/proposals', trade, {})).status, 401);
  assert.equal((await post('/proposals', '{')).status, 400);
  assert.equal((await post('/proposals', 'null')).status, 400);
  assert.equal((await post('/proposals/p1/respond', { accept: 'false' })).status, 400);
  assert.equal((await post('/proposals', { ...trade, cash: '500' })).status, 400);
  assert.equal((await post('/proposals', 'x'.repeat(200_000))).status, 413);
  assert.equal((await post('/other', {})).status, 404);
  assert.equal(calls.length, 0);
});

test('Supabase errors keep their status and code', async () => {
  reply = [403, { code: '42501', message: 'Not a participant' }];
  const res = await post('/proposals/p1/respond', { accept: true });
  assert.equal(res.status, 403);
  assert.deepEqual(await res.json(), { error: 'Not a participant', code: '42501' });
});

test('an unreachable Supabase is a 502', async () => {
  const offline = createApp('http://127.0.0.1:1', 'publishable-key');
  const url = await listen(offline);
  const res = await fetch(`${url}/proposals`, {
    method: 'POST',
    headers: { Authorization: 'Bearer user-token' },
    body: JSON.stringify(trade),
  });
  offline.close();
  assert.equal(res.status, 502);
});
