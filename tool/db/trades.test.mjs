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
    create table auth.users(id uuid primary key, raw_user_meta_data jsonb);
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
  await t.test('guests read active listings and nothing else', async () => {
    const withdrawn = await publish(0,'Tent','Stove');
    await rows("update app_listings set status='withdrawn' where id=$1",withdrawn);
    const visible = await active();
    await rows("select set_config('request.jwt.claim.sub',null,false)");
    await db.exec('set role anon');
    try {
      const seen = await rows('select * from app_listings');
      assert.equal(seen.length,visible);
      assert.ok(seen.every(row => row.status === 'active'));
      for (const sql of ["insert into app_listings(have,want) values ('Tent','Stove')",
        "update app_listings set want='Pan'",'delete from app_listings','select * from proposals',
        'select * from app_proposal_participants','select * from trader_contacts',
        `select create_proposal(array['${a}','${d}']::uuid[], array[1,1])`]) {
        await assert.rejects(rows(sql),{code:'42501'},sql);
      }
    } finally {
      await db.exec('set role authenticated');
    }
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
    'want_category','want_item','want_min_condition','area','destination','faults','specs','included'];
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
    for (const bad of [{category:'Boats'},{condition:'used'},{area:' '},{destination:' '},{faults:'x'.repeat(301)},
      {included:['Kitten']},{included:[null]},{specs:[]},{specs:{Lens:1}},{specs:{Lens:['a']}},{specs:{Lens:null}},
      {specs:{Lens:'x'.repeat(1000)}},{photos:['https://example.com/a.jpg']},
      {photos:Array(6).fill(`${users[0]}/${users[0]}`)},{want_category:null,want_min_condition:'new'}]) {
      await assert.rejects(publishItem(0,{...canon,...bad}),{code:'23514'},JSON.stringify(bad));
    }
  });
  await t.test('a three-way loop must still match', async () => {
    const mine = await publishItem(0,{...canon,condition:'good'});
    const theirs = await publishItem(1,{...phone,want:'Any book',want_category:'Books',want_min_condition:null});
    const wants = {...canon,have:'Clean Code',category:'Books',want:'Any camera',want_category:'Cameras'};
    // Give, receive: canon to the book owner, book to the phone owner, phone to the canon owner.
    const strict = await publishItem(2,{...wants,want_min_condition:'like_new'});
    await assert.rejects(propose(mine,strict,theirs),{code:'PT409'});
    const relaxed = await publishItem(2,wants);
    assert.equal((await propose(mine,relaxed,theirs)).status,'pending');
  });
  await t.test('anyone can offer on any listing, and the owner decides', async () => {
    const mine = await publishItem(0,{...canon,have:'Kettle',category:'Appliances'});
    const theirs = await publishItem(1,{...phone,have:'Trek Marlin 5',category:'Bicycles'});
    const offer = await propose(mine,theirs);
    assert.equal(offer.status,'pending');
    assert.equal(await reply(1,offer.id,true),'agreed');
    await login(2);
    assert.deepEqual(await rows('select id from app_listings where id=any($1::uuid[])',[mine,theirs]),[]);
  });
  await t.test('an older app editing only the text clears the old limits', async () => {
    const id = await publishItem(0,phone);
    const row = await one(`update app_listings set want='Drum' where id=$1
      returning want_category,want_item,want_min_condition`,id);
    assert.deepEqual(row,{want_category:null,want_item:null,want_min_condition:null});
  });
  await t.test('contacts open on agreement and everyone confirms receipt', async () => {
    const photo = `${users[2]}/${randomUUID()}`;
    const extra = {area:'Maadi',destination:'Dokki',faults:'',specs:{Lens:'18-45mm'},included:['Charger']};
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
  await t.test('cash is offered, requested once and then accepted by the payer', async () => {
    const mine = await publish(0,'Mug','Jar');
    const theirs = await publish(1,'Jar','Mug');
    const third = await publish(2,'Pot','Lid');
    const offer = async (cash, ids=[mine,theirs]) => {
      await login(0);
      return (await one('select create_proposal($1::uuid[],$2::int[],$3) as p',ids,ids.map(()=>1),cash)).p;
    };
    const ask = async (i, id, cash) => {
      await login(i);
      return (await one('select request_cash($1,$2) as p',id,cash)).p;
    };
    for (const cash of [-1,10000000,null]) await assert.rejects(offer(cash),{code:'PT400'});
    await assert.rejects(offer(5,[mine,theirs,third]),{code:'PT400'});
    const p = await offer(200);
    assert.equal(p.cash,200);
    assert.equal((await offer(200)).id,p.id);
    assert.equal((await propose(mine,theirs)).id,p.id);
    await assert.rejects(offer(300),{code:'PT409'});
    await assert.rejects(ask(0,p.id,300),{code:'PT403'});
    await assert.rejects(ask(2,p.id,300),{code:'PT404'});
    for (const cash of [100,200,10000000,null]) await assert.rejects(ask(1,p.id,cash),{code:'PT400'});
    await login(1);
    await assert.rejects(rows('update proposals set cash=9 where id=$1',p.id),{code:'42501'});
    const asked = await ask(1,p.id,500);
    assert.deepEqual([asked.status,asked.cash,...asked.participants.map(x => x.decision)],
      ['pending',500,'pending','accepted']);
    await assert.rejects(ask(1,p.id,600),{code:'PT409'});
    await assert.rejects(reply(1,p.id,true),{code:'PT409'});
    assert.equal(await reply(0,p.id,true),'agreed');
    await assert.rejects(ask(1,p.id,600),{code:'PT409'});
    await login(2);
    await rows("update app_listings set status='withdrawn' where id=$1",third);
    await db.exec('set role anon');
    await assert.rejects(rows('select request_cash($1,1)',p.id),{code:'42501'});
    await db.exec('set role authenticated');
  });
  await t.test('favorites are private', async () => {
    const theirs = await publish(1,'Lamp','Vase');
    await login(0);
    await rows('insert into favorites(listing_id) values ($1)',theirs);
    await assert.rejects(rows('insert into favorites(user_id,listing_id) values ($1,$2)',users[1],theirs),{code:'42501'});
    assert.equal((await rows('select * from favorites')).length,1);
    await login(1);
    assert.deepEqual(await rows('select * from favorites'),[]);
  });
  await t.test('only the traders chat, and only while a trade is open', async () => {
    const mine = await publish(0,'Chess set','Drum kit');
    const theirs = await publish(1,'Drum kit','Chess set');
    const offer = await propose(mine,theirs);
    const send = async (i, body) => {
      await login(i);
      return rows('insert into messages(proposal_id,body) values ($1,$2)',offer.id,body);
    };
    const read = async i => {
      await login(i);
      return (await rows('select body from messages where proposal_id=$1 order by id',offer.id)).map(m => m.body);
    };
    await send(0,'Is it new?');
    await send(1,'Yes');
    assert.deepEqual(await read(0),['Is it new?','Yes']);
    assert.deepEqual(await read(2),[]);
    await assert.rejects(send(2,'Hello'),{code:'42501'});
    await assert.rejects(send(0,'  '),{code:'23514'});
    await login(0);
    await assert.rejects(rows('insert into messages(proposal_id,body,sender_id) values ($1,$2,$3)',
      offer.id,'Forged',users[1]),{code:'42501'});
    await assert.rejects(rows("insert into messages(proposal_id,body,created_at) values ($1,'Old',now())",offer.id),{code:'42501'});
    await assert.rejects(rows("update messages set body='Changed'"),{code:'42501'});
    assert.equal(await reply(1,offer.id,false),'declined');
    await assert.rejects(send(0,'Wait'),{code:'42501'});
    assert.deepEqual(await read(1),['Is it new?','Yes']);
  });
  await t.test('a block works both ways and closes shared offers', async () => {
    const [x,y,z] = [await publish(0,'Rug','Radio'), await publish(1,'Clock','Rug'), await publish(2,'Radio','Clock')];
    const offer = await propose(x,y,z);
    const sees = async (i, id) => {
      await login(i);
      return (await rows('select id from app_listings where id=$1',id)).length === 1;
    };
    await login(1);
    await rows('select block_trader($1,$2)',users[2],'Owner of Radio');
    await rows('select block_trader($1,$2)',users[2],'Owner of Radio');
    await assert.rejects(rows('select block_trader($1,$2)',users[1],'Me'),{code:'PT400'});
    await assert.rejects(rows('insert into blocked_users(blocker_id,blocked_id,label) values ($1,$2,$3)',
      users[0],users[1],'Forged'),{code:'42501'});
    assert.equal((await one('select status from proposals where id=$1',offer.id)).status,'expired');
    assert.equal(await sees(1,z),false);
    assert.equal(await sees(2,y),false);
    assert.equal(await sees(1,y),true);
    assert.equal(await sees(0,z),true);
    // The person who was blocked is not told, and cannot lift it.
    await login(2);
    assert.deepEqual(await rows('select * from blocked_users'),[]);
    assert.deepEqual(await rows('delete from blocked_users returning *'),[]);
    // Account 0 blocked nobody, but the other two cannot share a loop.
    await assert.rejects(propose(x,y,z),{message:'This trade is not available'});
    await login(1);
    await rows('delete from blocked_users');
    assert.equal(await sees(2,y),true);
    assert.equal((await propose(x,y,z)).status,'pending');
  });
  await t.test('a block stops the chat of an agreed trade, which can still be finished', async () => {
    const offer = await propose(await publish(0,'Tent','Stove'),await publish(1,'Stove','Tent'));
    assert.equal(await reply(1,offer.id,true),'agreed');
    await login(1);
    await rows('select block_trader($1,$2)',users[0],'Owner of Tent');
    for (const i of [0,1]) {
      await login(i);
      await assert.rejects(rows('insert into messages(proposal_id,body) values ($1,$2)',offer.id,'Hi'),{code:'42501'});
      await rows('select confirm_received($1)',offer.id);
    }
    assert.equal((await one('select status from proposals where id=$1',offer.id)).status,'agreed');
    await login(1);
    await rows('delete from blocked_users');
  });
  await t.test('only an admin sees and answers reports', async () => {
    const mine = await publish(0,'Skates','Helmet');
    const theirs = await publish(1,'Helmet','Skates');
    const offer = await propose(mine,theirs);
    await rows("insert into messages(proposal_id,body) values ($1,'Rude')",offer.id);
    const report = (other, listing, proposal) =>
      rows("select report_trader($1,'Scam or fraud','note',$2,$3)",users[other],listing,proposal);
    await login(2);
    await assert.rejects(report(0,theirs,null),{code:'PT404'});
    await assert.rejects(report(1,null,offer.id),{code:'PT404'});
    await assert.rejects(report(1,null,null),{code:'PT400'});
    await report(1,theirs,null);
    await report(1,theirs,null);
    await login(1);
    await report(0,null,offer.id);
    await report(0,null,offer.id);
    await assert.rejects(rows("insert into reports(reporter_id,reported_id,item,reason) values ($1,$1,'x','y')",users[1]),{code:'42501'});
    await assert.rejects(rows('insert into app_admins values ($1)',users[1]),{code:'42501'});
    assert.deepEqual(await rows('select * from reports'),[]);
    await assert.rejects(rows('select review_report($1,true)',randomUUID()),{code:'PT403'});

    await db.exec('reset role');
    await rows('insert into app_admins values ($1)',users[3]);
    await db.exec('set role authenticated');
    await login(3);
    assert.equal((await one('select is_admin() as yes')).yes,true);
    const open = await rows("select id,item,listing_id from reports where status='open' order by item");
    assert.deepEqual(open.map(r => r.item),['Helmet','Skates']);
    // The chat with a report is readable, and no other.
    assert.deepEqual(await rows('select body from messages'),[{body:'Rude'}]);
    await rows('select review_report($1,true)',open[0].id);
    await rows('select review_report($1,false)',open[1].id);
    assert.deepEqual(await rows("select id from reports where status='open'"),[]);
    await login(1);
    assert.equal((await one('select status from app_listings where id=$1',theirs)).status,'withdrawn');
    assert.equal((await one('select status from proposals where id=$1',offer.id)).status,'expired');
  });
  await t.test('a profile shows the name, own photo and reporters, never the phone', async () => {
    const photo = `${users[1]}/${randomUUID()}`;
    const setUser = async data => {
      await db.exec('reset role');
      await rows('update auth.users set raw_user_meta_data=$1 where id=$2', data, users[1]);
      await db.exec('set role authenticated');
    };
    const profile = async () => (await one('select trader_profile($1) as p',users[1])).p;
    const kayak = await publish(1,'Kayak','Anvil');
    const canoe = await publish(1,'Canoe','Anvil');
    await login(2);
    const before = (await profile()).reports;
    assert.equal(before,1);
    for (const id of [kayak,canoe]) {
      await rows("select report_trader($1,'Scam or fraud','',$2)",users[1],id);
    }
    assert.equal((await profile()).reports,1);
    await login(0);
    await rows("select report_trader($1,'Scam or fraud','',$2)",users[1],kayak);
    await setUser({first_name:' Sara ',last_name:'Ali',avatar_url:`https://old.example/photos/${photo}`});
    await login(3);
    assert.deepEqual(await profile(),{id:users[1],name:'Sara  Ali',photo,reports:2});
    for (const avatar_url of ['https://evil.example/a.png',`https://x.example/${users[2]}/${randomUUID()}`]) {
      await setUser({avatar_url});
      assert.deepEqual(await profile(),{id:users[1],name:null,photo:null,reports:2});
    }
    assert.equal((await one('select trader_profile($1) as p',randomUUID())).p,null);
    await login(1);
    await rows("insert into trader_contacts(name,phone) values ('Sara Contact','01012345678')");
    await login(3);
    assert.deepEqual(await profile(),{id:users[1],name:'Sara Contact',photo:null,reports:2});
    await db.exec('set role anon');
    await assert.rejects(profile(),{code:'42501'});
    await db.exec('reset role');
    await rows('delete from trader_contacts where user_id=$1',users[1]);
    await db.exec('set role authenticated');
  });
  await t.test('every demo listing is valid', async () => {
    const demo = JSON.parse(readFileSync(new URL('../demo/listings.json', import.meta.url)));
    for (const [i, item] of demo.entries()) await publishItem(i % 3, item);
    const people = JSON.parse(readFileSync(new URL('../demo/people.json', import.meta.url)));
    assert.deepEqual(new Set(people.map(p => p.area)), new Set(demo.map(item => item.area)));
    // Each item goes somewhere its owner's profile lists.
    for (const item of demo) {
      assert.ok(people.find(p => p.area === item.area).places.includes(item.destination), item.have);
    }
    await login(1);
    await rows('insert into trader_contacts(name,phone) values ($1,$2)', people[0].name, '+44 7700 900001');
  });
});
