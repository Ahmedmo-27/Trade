import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFileSync, readdirSync } from 'node:fs';
import { test } from 'node:test';
import { PGlite } from '@electric-sql/pglite';

// Only the Supabase identity boundary is simulated. Run actual migrations and RLS.
test('Trade migrations and account boundaries', async t => {
  const db = new PGlite();
  t.after(() => db.close());
  const rows = async (sql, ...params) => (await db.query(sql, params)).rows;
  const one = async (...args) => (await rows(...args))[0];
  await db.exec(`
    create role authenticated;
    create role anon;
    create schema auth;
    create table auth.users(id uuid primary key);
    create function auth.uid() returns uuid language sql stable as $$
      select current_setting('request.jwt.claim.sub', true)::uuid
    $$;
    grant usage on schema auth to authenticated;
    create table public.listings(id int primary key);
    insert into public.listings values (42);
  `);
  const migrations = new URL('../../supabase/migrations/', import.meta.url);
  for (const name of readdirSync(migrations).filter(f => f.endsWith('.sql')).sort()) {
    await db.exec(readFileSync(new URL(name, migrations), 'utf8'));
  }
  assert.deepEqual(await rows('select id from public.listings'), [{id:42}]);
  const users = Array.from({length:4}, () => randomUUID());
  for (const id of users) await rows('insert into auth.users values ($1)', id);
  await db.exec('set role authenticated');
  const login = i => rows("select set_config('request.jwt.claim.sub',$1,false)", users[i]);
  async function publish(i, have, want) {
    await login(i);
    return (await one('insert into app_listings(have,want) values ($1,$2) returning id', have, want)).id;
  }
  async function propose(...ids) {
    await login(0);
    return (await one('select create_proposal($1::uuid[], $2::int[]) as p',ids,ids.map(()=>1))).p;
  }
  async function reply(i, id, accept) {
    await login(i);
    return (await one('select respond_to_proposal($1,$2) as p',id,accept)).p.status;
  }
  const active = async () => (await rows("select id from app_listings where status='active'")).length;
  const fixtures = JSON.parse(readFileSync(new URL('../../docs/fixtures.json',import.meta.url)));
  const ids = [];
  for (const [i, f] of fixtures.entries()) ids.push(await publish(i,f.have,f.want));
  const [a,b,c,d] = ids;
  await t.test('a spoofed owner is rejected', async () => {
    await login(0);
    await assert.rejects(rows('insert into app_listings(owner_id,have,want) values ($1,$2,$3)',
      users[1], 'Spoofed', 'Item'), {code:'42501'});
    await assert.rejects(rows('update app_listings set owner_id=$1 where id=$2', users[1], a),
      {code:'42501'});
    assert.deepEqual(await rows("select id from app_listings where have='Spoofed'"), []);
  });
  await t.test('only owners can withdraw and stale previews fail', async () => {
    const spare = await publish(1,'Camera','PlayStation');
    const withdraw = () => rows("update app_listings set status='withdrawn' where id=$1 returning version",spare);
    await login(0);
    assert.deepEqual(await withdraw(),[]);
    await login(1);
    assert.deepEqual(await withdraw(),[{version:2}]);
    await login(0);
    assert.deepEqual(await rows('select id from app_listings where id=$1',spare),[]);
    await assert.rejects(propose(a,spare),{code:'PT409'});
  });
  await t.test('outsiders cannot read or answer a three-way offer, decline releases items', async () => {
    const p = await propose(a,b,c);
    await login(3);
    assert.deepEqual(await rows('select * from proposals'),[]);
    assert.deepEqual(await rows('select * from app_proposal_participants'),[]);
    await assert.rejects(reply(3,p.id,true),{code:'PT404'});
    assert.equal(await reply(1,p.id,true),'pending');
    assert.equal(await reply(2,p.id,false),'declined');
    assert.equal(await active(),4);
  });
  await t.test('unanimous three-way acceptance expires competing direct trade', async () => {
    const other = await propose(a,d);
    const p = await propose(a,b,c);
    assert.equal(await reply(1,p.id,true),'pending');
    assert.equal(await active(),4);
    assert.equal(await reply(2,p.id,true),'agreed');
    await login(3);
    assert.deepEqual(await rows('select id,status from proposals'),[{id:other.id,status:'expired'}]);
    assert.equal(await active(),1);
  });
  await t.test('direct trade commits both items', async () => {
    const fresh = await publish(0,'PlayStation','Camera');
    const p = await propose(fresh,d);
    assert.equal(await reply(3,p.id,true),'agreed');
    assert.equal(await active(),0);
  });
  await t.test('only the owner edits, and an edit expires pending proposals', async () => {
    const mine = await publish(0,'Book','Pen');
    const theirs = await publish(1,'Pen','Book');
    const offer = await propose(mine,theirs);
    const edit = id => rows("update app_listings set want='Pencil' where id=$1 returning version",id);
    await login(1);
    assert.deepEqual(await edit(mine),[]);
    await login(0);
    assert.deepEqual(await edit(mine),[{version:2}]);
    assert.equal((await one('select status from proposals where id=$1',offer.id)).status,'expired');
    await login(3);
    assert.deepEqual(await edit(d),[]);
  });
  for (const [action, change] of [
    ['edit', "update app_listings set want='Vase' where id=$1"],
    ['withdrawal', "update app_listings set status='withdrawn' where id=$1"],
  ]) {
    await t.test(`after an ${action}, the old match cannot be submitted or agreed`, async () => {
      const mine = await publish(0,'Clock','Lamp');
      const theirs = await publish(1,'Lamp','Clock');
      const offer = await propose(mine,theirs);
      assert.equal(offer.status,'pending');
      await login(1);
      await rows(change,theirs);
      // Account 2 can no longer agree the pending offer.
      await assert.rejects(reply(1,offer.id,true),{code:'PT409'});
      // Account 1 cannot submit the old match again.
      await assert.rejects(propose(mine,theirs),{code:'PT409'});
      assert.equal((await one('select status from proposals where id=$1',offer.id)).status,'expired');
      // What account 1 reads after a refresh.
      const seen = await rows("select want,status from app_listings where id=$1",theirs);
      assert.deepEqual(seen, action === 'edit' ? [{want:'Vase',status:'active'}] : []);
      await rows("update app_listings set status='withdrawn' where id=$1",mine);
    });
  }
});
