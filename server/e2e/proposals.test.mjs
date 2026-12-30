// KAN-48. Runs against a local Supabase only, because it signs up new accounts.
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { after, before, beforeEach, test } from 'node:test';
import { createClient } from '@supabase/supabase-js';
import { createApp } from '../app.mjs';

const { SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY } = process.env;
assert.ok(SUPABASE_URL && SUPABASE_PUBLISHABLE_KEY, 'Set up server/.env.e2e first');
assert.match(new URL(SUPABASE_URL).hostname, /^(127\.0\.0\.1|localhost)$/,
  'Use a local Supabase for these tests');

const app = createApp(SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY);
let baseUrl;
let a, b, c, outsider;

const ok = ({ data, error }) => {
  assert.ifError(error);
  return data;
};

async function signUp() {
  const supabase = createClient(SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { user, session } = ok(await supabase.auth.signUp({
    email: `${randomUUID()}@example.com`,
    password: randomUUID(),
  }));
  return { supabase, id: user.id, token: session.access_token };
}

before(async () => {
  await new Promise((resolve) => app.listen(0, '127.0.0.1', resolve));
  baseUrl = `http://127.0.0.1:${app.address().port}`;
  [a, b, c, outsider] = await Promise.all([signUp(), signUp(), signUp(), signUp()]);
});
after(() => app.close());

// Fresh item names keep each test's listings apart.
let x, y, z;
beforeEach(() => {
  [x, y, z] = ['X', 'Y', 'Z'].map((name) => `${name} ${randomUUID()}`);
});

const list = async (user, have, want) =>
  ok(await user.supabase.from('app_listings').insert({ have, want }).select().single());

async function post(user, path, body) {
  const res = await fetch(baseUrl + path, {
    method: 'POST',
    headers: { Authorization: `Bearer ${user.token}` },
    body: JSON.stringify(body),
  });
  return { status: res.status, body: await res.json() };
}
const propose = (user, listings) => post(user, '/proposals', {
  listing_ids: listings.map((l) => l.id),
  versions: listings.map((l) => l.version),
});
const respond = (user, proposal, accept) =>
  post(user, `/proposals/${proposal.id}/respond`, { accept });

async function proposed(user, listings) {
  const res = await propose(user, listings);
  assert.equal(res.status, 200, JSON.stringify(res.body));
  return res.body;
}
async function answered(user, proposal, accept) {
  const res = await respond(user, proposal, accept);
  assert.equal(res.status, 200, JSON.stringify(res.body));
  return res.body;
}
const read = async (user, proposal) => ok(await user.supabase.from('proposals')
  .select('*, participants:app_proposal_participants(*)').eq('id', proposal.id).single());
// Completed listings are private. Read each through its owner.
const listingStatuses = (listings) => Promise.all(listings.map(async (listing) => {
  const owner = [a, b, c, outsider].find(user => user.id === listing.owner_id);
  const row = ok(await owner.supabase.from('app_listings')
    .select('status').eq('id', listing.id).single());
  return row.status;
}));

const directPair = async () => [await list(a, x, y), await list(b, ` ${y.toUpperCase()} `, x)];

test('a direct trade is agreed and commits both listings', async () => {
  const pair = await directPair();
  const proposal = await proposed(a, pair);
  assert.equal(proposal.creator_id, a.id);
  assert.deepEqual(proposal.participants.map((p) => [p.user_id, p.decision, p.item]),
    [[a.id, 'accepted', pair[0].have], [b.id, 'pending', pair[1].have]]);

  assert.equal((await answered(b, proposal, true)).status, 'agreed');
  assert.deepEqual(await listingStatuses(pair), ['committed', 'committed']);
});

test('a three-way trade waits for the last recipient', async () => {
  const cycle = [await list(a, x, z), await list(b, y, x), await list(c, z, y)];
  assert.equal((await propose(a, [...cycle].reverse())).status, 409);

  // a gives x to b, b gives y to c, c gives z to a.
  const proposal = await proposed(a, cycle);
  assert.equal((await answered(b, proposal, true)).status, 'pending');
  assert.deepEqual(await listingStatuses(cycle), ['active', 'active', 'active']);
  assert.equal((await answered(c, proposal, true)).status, 'agreed');
  assert.deepEqual(await listingStatuses(cycle), ['committed', 'committed', 'committed']);
});

test('a decline frees the listings for a fresh proposal', async () => {
  const pair = await directPair();
  const declined = await answered(b, await proposed(a, pair), false);
  assert.equal(declined.status, 'declined');
  assert.ok(declined.status_reason);
  assert.deepEqual(await listingStatuses(pair), ['active', 'active']);

  const second = await proposed(b, pair);
  assert.notEqual(second.id, declined.id);
  assert.equal((await answered(a, second, true)).status, 'agreed');
});

test('proposing a pending trade again returns it, from any starting point', async () => {
  const pair = await directPair();
  const [first, retry, other] = await Promise.all([
    proposed(a, pair), proposed(a, pair), proposed(b, [...pair].reverse())]);
  assert.equal(retry.id, first.id);
  assert.equal(other.id, first.id);
});

test('an outsider cannot read, propose or vote', async () => {
  const pair = await directPair();
  const proposal = await proposed(a, pair);
  for (const [table, column] of [['proposals', 'id'], ['app_proposal_participants', 'proposal_id']]) {
    assert.deepEqual(
      ok(await outsider.supabase.from(table).select().eq(column, proposal.id)), []);
  }
  assert.equal((await respond(outsider, proposal, true)).status, 404);
  assert.equal((await propose(outsider, pair)).status, 403);
  assert.equal((await read(a, proposal)).status, 'pending');
});

test('nobody can write to the tables or call the functions signed out', async () => {
  const proposal = await proposed(a, await directPair());
  const denied = (result) => assert.equal(result.error?.code, '42501');
  denied(await a.supabase.from('proposals')
    .insert({ creator_id: a.id, cycle_key: 'x' }));
  denied(await a.supabase.from('proposals').update({ status: 'agreed' }).eq('id', proposal.id));
  denied(await a.supabase.from('proposals').delete().eq('id', proposal.id));
  denied(await b.supabase.from('app_proposal_participants')
    .update({ decision: 'accepted' }).eq('proposal_id', proposal.id));

  const signedOut = createClient(SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY);
  denied(await signedOut.rpc('respond_to_proposal', { proposal_id: proposal.id, accept: true }));
  denied(await signedOut.from('proposals').select());
});

test('a second vote is rejected, also when both arrive together', async () => {
  const cycle = [await list(a, x, z), await list(b, y, x), await list(c, z, y)];
  const proposal = await proposed(a, cycle);
  const votes = await Promise.all([respond(b, proposal, true), respond(b, proposal, false)]);
  assert.deepEqual(votes.map((v) => v.status).sort(), [200, 409]);
  assert.equal((await respond(a, proposal, false)).status, 409);
});

test('a direct offer does not have to match', async () => {
  await proposed(a, [await list(a, x, y), await list(b, z, y)]);
});

test('invalid trades are rejected', async () => {
  const pair = await directPair();
  const stale = { ...pair[0], version: pair[0].version + 1 };
  assert.equal((await propose(a, [stale, pair[1]])).status, 409);
  assert.equal((await propose(a, [pair[0]])).status, 400);
  assert.equal((await propose(a, [pair[0], pair[0]])).status, 400);
  assert.equal((await propose(a, [await list(a, y, x), pair[0]])).status, 400);
});

test('an edited or withdrawn listing blocks agreement', async () => {
  for (const change of [{ have: 'Something else' }, { status: 'withdrawn' }]) {
    const pair = await directPair();
    const proposal = await proposed(a, pair);
    ok(await a.supabase.from('app_listings').update(change).eq('id', pair[0].id));
    assert.equal((await respond(b, proposal, true)).status, 409);
    const expired = await read(b, proposal);
    assert.equal(expired.status, 'expired');
    assert.ok(expired.status_reason);
    assert.equal((await listingStatuses(pair))[1], 'active');
  }
});

test('only one of two final approvals sharing a listing commits', async () => {
  for (let round = 0; round < 20; round++) {
    const item = (name) => `${name} ${randomUUID()}`;
    const [mine, theirs] = [item('mine'), item('theirs')];
    const shared = await list(a, mine, theirs);
    const rivals = [await list(b, theirs, mine), await list(c, theirs, mine)];
    const proposals = await Promise.all(rivals.map((r) => proposed(a, [shared, r])));

    const votes = await Promise.all(
      [b, c].map((user, i) => respond(user, proposals[i], true)));
    assert.deepEqual(votes.map((v) => v.status).sort(), [200, 409]);

    const winner = votes.findIndex((v) => v.status === 200);
    assert.equal(votes[winner].body.status, 'agreed');
    const loser = await read(a, proposals[1 - winner]);
    assert.equal(loser.status, 'expired');
    assert.deepEqual(loser.participants.map((p) => p.decision).sort(), ['accepted', 'pending']);
    assert.deepEqual(await listingStatuses([shared, rivals[winner], rivals[1 - winner]]),
      ['committed', 'committed', 'active']);
  }
});

test('separate trades that expire the same proposals do not deadlock', async () => {
  for (let round = 0; round < 20; round++) {
    const item = (name) => `${name} ${randomUUID()}`;
    // a and b each own two listings; every a/b pair below is a valid match.
    const [p, q] = [item('p'), item('q')];
    const [a1, a2, b1, b2] = [
      await list(a, p, q), await list(a, p, q), await list(b, q, p), await list(b, q, p)];
    const [t1, t2, cross1, cross2] = await Promise.all(
      [[a1, b1], [a2, b2], [a1, b2], [a2, b1]].map((pair) => proposed(a, pair)));

    const results = await Promise.all([answered(b, t1, true), answered(b, t2, true)]);
    assert.deepEqual(results.map((r) => r.status), ['agreed', 'agreed']);
    for (const cross of [cross1, cross2]) {
      assert.equal((await read(a, cross)).status, 'expired');
    }
  }
});

test('only the owner can withdraw and nobody can self-commit', async () => {
  const row = await list(a, x, y);
  const changed = ok(await b.supabase.from('app_listings')
    .update({ status: 'withdrawn' }).eq('id', row.id).select());
  assert.deepEqual(changed, []);
  const invalid = await a.supabase.from('app_listings')
    .update({ status: 'committed' }).eq('id', row.id);
  assert.ok(invalid.error);
  const closed = ok(await a.supabase.from('app_listings')
    .update({ status: 'withdrawn' }).eq('id', row.id).select().single());
  assert.equal(closed.version, row.version + 1);
  assert.deepEqual(ok(await b.supabase.from('app_listings').select().eq('id', row.id)), []);
});

test('direct Flutter RPC uses the same ordered proposal contract', async () => {
  const pair = await directPair();
  const proposal = ok(await a.supabase.rpc('create_proposal', {
    listing_ids: pair.map(row => row.id),
    versions: pair.map(row => row.version),
  }));
  assert.equal(proposal.status, 'pending');
  assert.deepEqual(proposal.participants.map(p => p.listing_id), pair.map(row => row.id));
  const closed = ok(await b.supabase.rpc('respond_to_proposal', {
    proposal_id: proposal.id, accept: true,
  }));
  assert.equal(closed.status, 'agreed');
  assert.deepEqual(await listingStatuses(pair), ['committed', 'committed']);
});
