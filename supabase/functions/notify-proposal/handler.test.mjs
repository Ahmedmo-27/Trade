import assert from 'node:assert/strict';
import { test } from 'node:test';
import { handle } from './handler.mjs';

async function run({ secret = 's', decision = 'pending', result = 'sent', body } = {}) {
  const sent = [];
  const removed = [];
  const response = await handle(
    new Request('http://localhost', {
      method: 'POST',
      headers: { 'x-webhook-secret': secret },
      body: JSON.stringify(body ?? {
        type: 'INSERT',
        table: 'app_proposal_participants',
        record: { user_id: 'sara', item: 'Camera', proposal_id: 'p1', decision },
      }),
    }),
    {
      secret: 's',
      findTokens: async (id) => ({ sara: ['phone'], omar: ['tablet'], ali: ['own'] })[id] ?? [],
      findOthers: async (_, sender) => ['ali', 'sara', 'omar'].filter((id) => id !== sender),
      send: async (message) => (sent.push(message), result),
      removeToken: async (token) => removed.push(token),
    },
  );
  return { status: response.status, sent, removed };
}

test('tells the other trader about the offer', async () => {
  const { sent } = await run();
  assert.equal(sent.length, 1);
  assert.equal(sent[0].token, 'phone');
  assert.match(sent[0].notification.body, /Camera/);
});

test('tells the creator about a request for cash', async () => {
  const { sent } = await run({
    body: {
      type: 'UPDATE',
      table: 'app_proposal_participants',
      record: { user_id: 'sara', item: 'Camera', proposal_id: 'p1', decision: 'pending' },
    },
  });
  assert.equal(sent.length, 1);
  assert.match(sent[0].notification.body, /cash on top of your Camera/);
});

test('does not notify the sender', async () => {
  assert.equal((await run({ decision: 'accepted' })).sent.length, 0);
});

test('rejects a caller without the secret', async () => {
  const { status, sent } = await run({ secret: 'wrong' });
  assert.equal(status, 403);
  assert.equal(sent.length, 0);
});

test('forgets a phone that no longer exists', async () => {
  assert.deepEqual((await run({ result: 'unregistered' })).removed, ['phone']);
});

test('tells everyone else about a message, without its text', async () => {
  const { sent } = await run({
    body: { type: 'INSERT', table: 'messages', record: { proposal_id: 'p1', sender_id: 'ali', body: 'Private' } },
  });
  assert.deepEqual(sent.map((message) => message.token), ['phone', 'tablet']);
  assert.ok(!JSON.stringify(sent).includes('Private'));
});
