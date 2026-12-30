// Prepares three trades that only need Ahmed Mostafa's last tap. See the README.
// Run it again after a rehearsal: a trade Ahmed has finished is prepared again, a waiting one is kept.
import { readFileSync, writeFileSync } from 'node:fs';
import { api, listings, signIn as login } from './api.mjs';
import { hiddenPrompt } from './ask.mjs';

const readJson = name => JSON.parse(readFileSync(new URL(name, import.meta.url), 'utf8'));
const accounts = readJson('accounts.json');
const presenter = 'Ahmed Mostafa';

const item = (owner, have, category, want, want_category, area, destination, description) =>
  ({ owner, listing: { have, category, want, want_category, area, destination, description, condition: 'like_new' } });

// Each person gives to the next, and the last gives to the first.
const trades = [
  {
    // The story on slide 2. Ahmed accepts, and all three items are reserved.
    title: 'Three-person trade, waiting for Ahmed to accept',
    items: [
      item(presenter, 'PlayStation 5', 'Gaming', 'Any camera', 'Cameras', 'Nasr City', 'Zamalek', 'Two controllers and three games.'),
      item('Abdelrahman Mohamed', 'Dell Inspiron 15', 'Computers', 'Any gaming item', 'Gaming', 'Maadi', 'Nasr City', 'Clean laptop for university work.'),
      item('Sara Adel', 'Canon EOS R50', 'Cameras', 'Any computer', 'Computers', 'Zamalek', 'Nasr City', 'With the 18-45mm lens and a bag.'),
    ],
    messages: [
      ['Abdelrahman Mohamed', 'Hi both! The laptop is ready, charger included.'],
      ['Sara Adel', 'Great, I can bring the camera to Nasr City.'],
      ['Abdelrahman Mohamed', 'Ahmed, we are only waiting for you.'],
    ],
  },
  {
    title: 'Three-person trade, waiting for Ahmed to mark it done',
    done: true,
    items: [
      item(presenter, 'Kindle Paperwhite', 'Tablets', 'Any audio item', 'Audio', 'Nasr City', 'Heliopolis', 'Kept in a cover, no scratches.'),
      item('Ali Mohamed', 'Giant city bike', 'Bicycles', 'Any tablet', 'Tablets', 'New Cairo', 'Nasr City', 'Serviced last month.'),
      item('Michael Hisham', 'JBL Flip 6 speaker', 'Audio', 'Any bicycle', 'Bicycles', 'Heliopolis', 'Nasr City', 'Loud and waterproof.'),
    ],
    messages: [
      ['Ali Mohamed', 'I have the Kindle, thank you Ahmed.'],
      ['Michael Hisham', 'And I have the bike. Ahmed, how is the speaker?'],
    ],
  },
  {
    title: 'Two-person trade with a conversation, waiting for Ahmed to accept',
    items: [
      item(presenter, 'Naguib Mahfouz trilogy', 'Books', 'Any board game', 'Board games', 'Nasr City', 'Zamalek', 'All three novels, paperback.'),
      item('Nour Khaled', 'Wooden chess set', 'Board games', 'Any book', 'Books', 'Dokki', 'Zamalek', 'Handmade board with all the pieces.'),
    ],
    messages: [
      ['Nour Khaled', 'Hi! Is the trilogy still available?'],
      [presenter, 'Yes, all three books. Is the chess set complete?'],
      ['Nour Khaled', 'Complete, with a spare queen. Can we meet in Zamalek?'],
      [presenter, 'Zamalek works for me.'],
      ['Nour Khaled', 'Perfect. Accept the trade and we can pick a time.'],
    ],
  },
];

const names = [...new Set(trades.flatMap(trade => trade.items.map(row => row.owner)))];
const signIn = name => login(accounts[name]);
const sessions = Object.fromEntries(await Promise.all(names.map(async name => {
  try {
    return [name, await signIn(name)];
  } catch (error) {
    if (error.code !== 'invalid_credentials') throw error;
    return [name, null];
  }
})));
// Someone changed these passwords in the app, so ask once and remember them.
const changed = names.filter(name => !sessions[name]);
if (changed.length) {
  const { ask, close } = hiddenPrompt();
  for (const name of changed) {
    accounts[name].password = await ask(`Current password of ${accounts[name].email} (hidden): `);
    sessions[name] = await signIn(name);
    writeFileSync(new URL('accounts.json', import.meta.url), JSON.stringify(accounts, null, 2) + '\n');
  }
  close();
}
const as = (owner, method, path, body) => api(method, path, body, sessions[owner].access_token);
const idOf = owner => sessions[owner].user.id;

const inbox = (await as(presenter, 'GET', '/proposals')).map(({ status, participants }) =>
  ({ status, ...participants.find(row => row.user_id === idOf(presenter)) }));

for (const { title, items, messages, done } of trades) {
  const waiting = inbox.some(row => row.item === items[0].listing.have && (done
    ? row.status === 'agreed' && !row.received_at
    : row.status === 'pending' && row.decision === 'pending'));
  if (waiting) {
    console.log(`Already waiting: ${title}`);
    continue;
  }
  const rows = [];
  for (const { owner, listing } of items) {
    const active = (await listings(sessions[owner].access_token)).find(row =>
      row.owner_id === idOf(owner) && row.status === 'active' && row.have === listing.have);
    rows.push(active ?? await as(owner, 'POST', '/listings', listing));
  }
  // The last person sends it, so the presenter finds it under Received.
  const others = items.slice(1).map(row => row.owner);
  const proposal = await as(others.at(-1), 'POST', '/proposals',
    { listing_ids: rows.map(row => row.id), versions: rows.map(row => row.version) });
  const path = `/proposals/${proposal.id}`;
  const accepting = [...others.slice(0, -1), ...(done ? [presenter] : [])];
  for (const owner of accepting) await as(owner, 'POST', `${path}/respond`, { accept: true });
  for (const [owner, body] of messages) await as(owner, 'POST', `${path}/messages`, { body });
  if (done) for (const owner of others) await as(owner, 'POST', `${path}/received`);
  console.log(`Ready: ${title}`);
}
console.log(`Sign in as ${accounts[presenter].email} and open Proposals.`);
