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
  const users = Array.from({length:4}, () => randomUUID());
  for (const id of users) await rows('insert into auth.users values ($1)', id);
  const login = i => rows("select set_config('request.jwt.claim.sub',$1,false)", users[i]);
  const names = readdirSync(migrations).filter(f => f.endsWith('.sql')).sort();
  const migrate = name => db.exec(readFileSync(new URL(name, migrations), 'utf8'));
  for (const name of names.slice(0, 2)) await migrate(name);
  // The shared database already holds trades when the later migrations arrive.
  const older = [];
  for (const [i, have, want] of [[0,'Kite','Rope'],[1,'Rope','Kite']]) {
    await login(i);
    older.push((await one('insert into app_listings(have,want) values ($1,$2) returning id', have, want)).id);
  }
  const olderOffer = (await one('select create_proposal($1::uuid[], $2::int[]) as p', older, [1,1])).p;
  for (const name of names.slice(2)) await migrate(name);
  assert.deepEqual(await rows('select id from public.listings'), [{id:42}]);
  assert.deepEqual(await rows('select version from app_listings'), [{version:1},{version:1}]);
  assert.equal((await one('select status from proposals')).status, 'pending');
  const cases = JSON.parse(readFileSync(new URL('../../test/fixtures/match_cases.json', import.meta.url)));
  for (const c of cases) {
    const {fits} = await one(`select private.listing_fits(
      jsonb_populate_record(null::public.app_listings, $1),
      jsonb_populate_record(null::public.app_listings, $2)) as fits`, c.giver, c.receiver);
    assert.equal(fits, c.fits, c.name);
  }
  await db.exec('set role authenticated');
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
  await t.test('an older pending offer can still be agreed', async () => {
    assert.equal(await reply(0,olderOffer.id,true),'agreed');
  });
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
  const columns = ['have','want','category','condition','description','photos',
    'want_category','want_item','want_min_condition','area','faults','specs','included'];
  const defaults = {photos:[],specs:{},included:[]};
  async function publishItem(i, item) {
    await login(i);
    return (await one(`insert into app_listings(${columns}) values (${columns.map((_,n) => '$'+(n+1))}) returning id`,
      ...columns.map(c => item[c] ?? defaults[c] ?? null))).id;
  }
  const canon = {have:'Canon EOS R50',category:'Cameras',condition:'like_new',description:'Two years old',
    want:'Any phone',want_category:'Phones'};
  const phone = {have:'Pixel 9',category:'Phones',condition:'good',description:'Small scratch',
    want:'Any camera',want_category:'Cameras',want_min_condition:'like_new'};
  await t.test('invalid details are rejected', async () => {
    for (const bad of [{category:'Boats'},{condition:'used'},{area:' '},{faults:'x'.repeat(301)},
      {included:['Kitten']},{included:[null]},{specs:[]},{specs:{Lens:1}},{specs:{Lens:['a']}},{specs:{Lens:null}},
      {specs:{Lens:'x'.repeat(1000)}},{photos:['https://example.com/a.jpg']},
      {photos:Array(6).fill(`${users[0]}/${users[0]}`)},{want_category:null,want_min_condition:'new'}]) {
      await assert.rejects(publishItem(0,{...canon,...bad}),{code:'23514'},JSON.stringify(bad));
    }
  });
  await t.test('an item below the wanted condition cannot be proposed', async () => {
    const mine = await publishItem(0,{...canon,condition:'good'});
    await assert.rejects(propose(mine,await publishItem(1,phone)),{code:'PT409'});
  });
  await t.test('an older app editing only the text clears the old limits', async () => {
    const id = await publishItem(0,phone);
    const row = await one(`update app_listings set want='Drum' where id=$1
      returning want_category,want_item,want_min_condition`,id);
    assert.deepEqual(row,{want_category:null,want_item:null,want_min_condition:null});
  });
  await t.test('contacts open on agreement and everyone confirms receipt', async () => {
    const photo = `${users[2]}/${randomUUID()}`;
    const extra = {area:'Maadi',faults:'',specs:{Lens:'18-45mm'},included:['Charger']};
    const mine = await publishItem(2,{...canon,...extra,photos:[photo]});
    const theirs = await publishItem(3,phone);
    for (const i of [2,3]) {
      await login(i);
      await rows('insert into trader_contacts(name,phone) values ($1,$2)','Trader '+i,'+20 100 000 000'+i);
    }
    await assert.rejects(rows('insert into trader_contacts(user_id,name,phone) values ($1,$2,$3)',
      users[1],'Fake','01000000000'),{code:'42501'});
    const contacts = async i => {
      await login(i);
      return (await rows('select name from trader_contacts order by name')).map(r => r.name);
    };
    const received = async (i, id) => {
      await login(i);
      return (await one('select confirm_received($1) as p',id)).p.participants.map(p => p.received_at !== null);
    };
    await login(2);
    const offer = (await one('select create_proposal($1::uuid[], $2::int[]) as p',[mine,theirs],[1,1])).p;
    assert.deepEqual(offer.participants[0].details,
      {category:'Cameras',condition:'like_new',description:'Two years old',photos:[photo],...extra});
    assert.deepEqual(await contacts(3),['Trader 3']);
    await assert.rejects(received(2,offer.id),{code:'PT409'});
    assert.equal(await reply(3,offer.id,true),'agreed');
    assert.deepEqual(await contacts(2),['Trader 2','Trader 3']);
    assert.deepEqual(await contacts(3),['Trader 2','Trader 3']);
    // Account 1 agreed an earlier trade with account 2, but never with account 3.
    assert.deepEqual(await contacts(1),['Trader 2']);
    assert.deepEqual(await rows("update trader_contacts set name='Hacked' returning name"),[]);
    await assert.rejects(received(1,offer.id),{code:'PT404'});
    assert.deepEqual(await received(2,offer.id),[true,false]);
    assert.deepEqual(await received(2,offer.id),[true,false]);
    assert.deepEqual(await received(3,offer.id),[true,true]);
  });
});
