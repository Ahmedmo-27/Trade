import assert from 'node:assert/strict';
import { Readable } from 'node:stream';
import { test } from 'node:test';
import { createApp } from './app.mjs';

const app = createApp('https://example.invalid', 'public-key');
function request(url, body, token = 'alice') {
  return new Promise((resolve) => {
    const req = Readable.from([JSON.stringify(body)]);
    req.url = url;
    req.method = 'POST';
    req.headers = token ? { authorization: 'Bearer ' + token } : {};
    app.emit('request', req, {
      writeHead(status) { this.status = status; },
      end(json) { resolve([this.status, JSON.parse(json)]); },
    });
  });
}

test('ordered preview ignores a supplied creator', async (t) => {
  const trade = { listing_ids: ['1', '2', '3'], versions: [3, 2, 1] };
  const rpc = t.mock.method(globalThis, 'fetch', async () => Response.json({ id: 'p' }));
  assert.deepEqual(await request('/proposals', { ...trade, user_id: 'bob' }), [200, { id: 'p' }]);
  const [url, options] = rpc.mock.calls[0].arguments;
  assert.equal(url.pathname, '/rest/v1/rpc/create_proposal');
  assert.equal(options.headers.Authorization, 'Bearer alice');
  assert.equal(options.headers.apikey, 'public-key');
  assert.deepEqual(JSON.parse(options.body), trade);
});

test('invalid requests stop before calling the database', async (t) => {
  const rpc = t.mock.method(globalThis, 'fetch', async () => Response.json({}));
  assert.equal((await request('/proposals', {}, null))[0], 401);
  assert.equal((await request('/proposals/22222222-2222-4222-8222-222222222222/respond', { accept: 'false' }))[0], 400);
  assert.equal(rpc.mock.callCount(), 0);
});

test('concurrent decisions keep their own identities and handle conflicts', async (t) => {
  const rpc = t.mock.method(globalThis, 'fetch', async () =>
    Response.json({ message: 'Expired', code: 'PT409' }, { status: 409 }));
  const results = await Promise.all(['bob', 'carol'].map(user =>
    request('/proposals/22222222-2222-4222-8222-222222222222/respond', { accept: false }, user)));
  assert.deepEqual(results[0], [409, { error: 'Expired', code: 'PT409' }]);
  assert.deepEqual(rpc.mock.calls.map(c => c.arguments[1].headers.Authorization).sort(),
    ['Bearer bob', 'Bearer carol']);
  assert.deepEqual(JSON.parse(rpc.mock.calls[0].arguments[1].body),
    { proposal_id: '22222222-2222-4222-8222-222222222222', accept: false });
});

test('upstream failures return a gateway error', async (t) => {
  t.mock.method(globalThis, 'fetch', async () => { throw new Error('offline'); });
  assert.equal((await request('/proposals/22222222-2222-4222-8222-222222222222/respond', { accept: true }))[0], 502);
});
