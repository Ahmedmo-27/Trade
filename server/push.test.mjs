import assert from 'node:assert/strict';
import { test } from 'node:test';
import { notify, pushFromEnv } from './push.mjs';

const offer = {
  type: 'INSERT',
  table: 'app_proposal_participants',
  record: { user_id: 'sara', item: 'Camera', proposal_id: 'p1', decision: 'pending' },
};

async function run(event, result = 'sent') {
  const sent = [];
  const removed = [];
  await notify(event, {
    findTokens: async (id) => ({ sara: ['phone'], omar: ['tablet'], ali: ['own'] })[id] ?? [],
    findOthers: async (_, sender) => ['ali', 'sara', 'omar'].filter((id) => id !== sender),
    send: async (message) => (sent.push(message), result),
    removeToken: async (token) => removed.push(token),
  });
  return { sent, removed };
}

test('tells the other trader about the offer', async () => {
  const { sent } = await run(offer);
  assert.equal(sent.length, 1);
  assert.equal(sent[0].token, 'phone');
  assert.match(sent[0].notification.body, /Camera/);
});

test('tells the creator about a request for cash', async () => {
  const { sent } = await run({ ...offer, type: 'UPDATE' });
  assert.equal(sent.length, 1);
  assert.match(sent[0].notification.body, /cash on top of your Camera/);
});

test('does not notify the sender or for other tables', async () => {
  assert.equal((await run({ ...offer, record: { ...offer.record, decision: 'accepted' } })).sent.length, 0);
  assert.equal((await run({ ...offer, table: 'reports' })).sent.length, 0);
});

test('forgets a phone that no longer exists', async () => {
  assert.deepEqual((await run(offer, 'unregistered')).removed, ['phone']);
});

test('tells everyone else about a message, without its text', async () => {
  const { sent } = await run({
    type: 'INSERT', table: 'messages', record: { proposal_id: 'p1', sender_id: 'ali', body: 'Private' },
  });
  assert.deepEqual(sent.map((message) => message.token), ['phone', 'tablet']);
  assert.ok(!JSON.stringify(sent).includes('Private'));
});

test('stays off until every setting is there', () => {
  assert.equal(pushFromEnv({ SUPABASE_URL: 'https://x.invalid', WEBHOOK_SECRET: 's' }), undefined);
});
