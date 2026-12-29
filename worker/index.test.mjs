import assert from 'node:assert/strict';
import { test } from 'node:test';
import worker from './index.mjs';

const user = '11111111-1111-4111-8111-111111111111';
const jpeg = new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3]);

function setup(t, authStatus = 200) {
  const stored = new Map();
  const env = {
    SUPABASE_URL: 'https://example.invalid',
    PHOTOS: {
      put: async (key, body, options) => stored.set(key, { body, ...options }),
      get: async (key) => stored.get(key) ?? null,
    },
  };
  const auth = t.mock.method(globalThis, 'fetch', async () =>
    Response.json({ id: user }, { status: authStatus }));
  const send = (path, options) =>
    worker.fetch(new Request('https://photos.invalid' + path, options), env);
  const post = (body, headers = { Authorization: 'Bearer token', apikey: 'public' }) =>
    send('/', { method: 'POST', body, headers });
  return { stored, auth, send, post };
}

test('a signed-in upload can be viewed', async (t) => {
  const { auth, send, post } = setup(t);
  const res = await post(jpeg);
  assert.equal(res.status, 201);
  const { key } = await res.json();
  assert.match(key, new RegExp(`^${user}/[0-9a-f-]{36}$`));
  assert.deepEqual(auth.mock.calls[0].arguments[1].headers,
    { Authorization: 'Bearer token', apikey: 'public' });
  const photo = await send('/' + key);
  assert.equal(photo.headers.get('Content-Type'), 'image/jpeg');
  assert.deepEqual(new Uint8Array(await photo.arrayBuffer()), jpeg);
});

test('signed-out uploads store nothing', async (t) => {
  const { stored, post } = setup(t, 401);
  assert.equal((await post(jpeg, {})).status, 401);
  assert.equal((await post(jpeg)).status, 401);
  assert.equal(stored.size, 0);
});

test('other files and large photos are refused', async (t) => {
  const { stored, post } = setup(t);
  assert.equal((await post('<script>', { Authorization: 'Bearer token', 'Content-Type': 'image/png' })).status, 415);
  const large = new Uint8Array(5 * 1024 * 1024 + 1);
  large.set(jpeg);
  assert.equal((await post(large)).status, 413);
  assert.equal(stored.size, 0);
});

test('unknown keys and methods are not found', async (t) => {
  const { send } = setup(t);
  assert.equal((await send('/missing')).status, 404);
  assert.equal((await send('/')).status, 404);
  assert.equal((await send('/key', { method: 'DELETE' })).status, 404);
});
