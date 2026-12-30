// Creates the people in people.json and publishes listings.json. See the README.
import { randomBytes } from 'node:crypto';
import { existsSync, readFileSync, writeFileSync } from 'node:fs';

const here = name => new URL(name, import.meta.url);
const readJson = url => JSON.parse(readFileSync(url, 'utf8'));
const client = readJson(here('../../client.json'));
const key = client.SUPABASE_PUBLISHABLE_KEY;
const photosUrl = client.PHOTOS_URL || 'https://trade-photos.ahmed2303479.workers.dev';

const accountsFile = here('accounts.json');
const accounts = existsSync(accountsFile) ? readJson(accountsFile) : {};

async function request(url, options) {
  const response = await fetch(url, { signal: AbortSignal.timeout(60_000), ...options });
  const text = await response.text();
  if (!response.ok) {
    throw Object.assign(new Error(`${new URL(url).pathname}: ${response.status} ${text}`), { body: text });
  }
  return text ? JSON.parse(text) : null;
}

const post = (path, body, headers = { apikey: key }) =>
  request(client.SUPABASE_URL + path, {
    method: 'POST',
    headers: { ...headers, 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });

// Ofcom reserves these numbers for fiction, so WhatsApp never reaches a stranger.
const mobileOf = index => `+44 7700 900${String(index + 1).padStart(3, '0')}`;

async function signIn({ name, area, places }, mobile) {
  // Saved before signing up, so a failure cannot lose the password.
  accounts[name] ??= {
    email: `${name.toLowerCase().replaceAll(' ', '.')}@test.com`,
    password: randomBytes(12).toString('base64url'),
  };
  writeFileSync(accountsFile, JSON.stringify(accounts, null, 2) + '\n', { mode: 0o600 });
  let session;
  try {
    session = await post('/auth/v1/token?grant_type=password', accounts[name]);
  } catch (error) {
    if (!error.body?.includes('invalid_credentials')) throw error;
    const [firstName, ...rest] = name.split(' ');
    session = await post('/auth/v1/signup', {
      ...accounts[name],
      data: { first_name: firstName, last_name: rest.join(' '), contact_mobile: mobile, area, places },
    });
    if (!session.access_token) throw new Error(`${name} has to confirm their email first`);
    console.log(`Created ${name}`);
  }
  return { userId: session.user.id, headers: { apikey: key, Authorization: `Bearer ${session.access_token}` } };
}

const photoName = item => item.have.toLowerCase().replace(/[^a-z0-9]+/g, '-');

const photoFile = item => here(`photos/${photoName(item)}.jpg`);

async function uploadPhoto(item, headers) {
  if (!existsSync(photoFile(item))) return [];
  const { key: photo } = await request(photosUrl, { method: 'POST', headers, body: readFileSync(photoFile(item)) });
  return [photo];
}

// Items with a photo go last, so they are the newest and top the home screen.
const listings = readJson(here('listings.json'))
  .sort((a, b) => existsSync(photoFile(a)) - existsSync(photoFile(b)));
// The licences ask for the photographer's name wherever the photo is shown.
const credits = readJson(here('photos/credits.json'));
let published = 0;
const owners = {};
for (const [i, person] of readJson(here('people.json')).entries()) {
  const { userId, headers } = await signIn(person, mobileOf(i));
  // Keeps a contact that was changed in the app.
  await post('/rest/v1/trader_contacts?on_conflict=user_id',
    { user_id: userId, name: person.name, phone: mobileOf(i) },
    { ...headers, Prefer: 'resolution=ignore-duplicates' });
  // Any status counts, so a traded or withdrawn item does not come back.
  const rows = await request(
    `${client.SUPABASE_URL}/rest/v1/app_listings?select=have&owner_id=eq.${userId}`, { headers });
  const listed = new Set(rows.map(row => row.have));
  owners[person.area] = { ...person, headers, listed };
}
for (const item of listings) {
  const { name, headers, listed } = owners[item.area];
  if (listed.has(item.have)) continue;
  const photos = await uploadPhoto(item, headers);
  const credit = photos.length ? credits[photoName(item)] : null;
  const description = credit ? `${item.description}\n\n${credit}` : item.description;
  await post('/rest/v1/app_listings', { ...item, description, photos }, headers);
  published++;
  console.log(`${name}: ${item.have}${photos.length ? '' : ' (no photo)'}`);
}
console.log(`Published ${published} listings. The logins are in tool/demo/accounts.json`);
