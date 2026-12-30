// Creates the people in people.json and publishes listings.json. See the README.
import { randomBytes } from 'node:crypto';
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { api, listings as loadListings, signIn as login } from './api.mjs';

const here = name => new URL(name, import.meta.url);
const readJson = url => JSON.parse(readFileSync(url, 'utf8'));

const accountsFile = here('accounts.json');
const accounts = existsSync(accountsFile) ? readJson(accountsFile) : {};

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
    session = await login(accounts[name]);
  } catch (error) {
    if (error.code !== 'invalid_credentials') throw error;
    const [firstName, ...rest] = name.split(' ');
    session = await api('POST', '/auth/signup', {
      ...accounts[name],
      data: { first_name: firstName, last_name: rest.join(' '), contact_mobile: mobile, area, places },
    });
    if (!session.access_token) throw new Error(`${name} has to confirm their email first`);
    console.log(`Created ${name}`);
  }
  return { userId: session.user.id, token: session.access_token };
}

const photoName = item => item.have.toLowerCase().replace(/[^a-z0-9]+/g, '-');

const photoFile = item => here(`photos/${photoName(item)}.jpg`);

async function uploadPhoto(item, token) {
  if (!existsSync(photoFile(item))) return [];
  const { key: photo } = await api('POST', '/photos', readFileSync(photoFile(item)), token);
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
  const { userId, token } = await signIn(person, mobileOf(i));
  // Keeps a contact that was changed in the app.
  const contacts = await api('GET', '/contacts', undefined, token);
  if (!contacts.some(row => row.user_id === userId)) {
    await api('PUT', '/contacts', { name: person.name, phone: mobileOf(i) }, token);
  }
  // Any status counts, so a traded or withdrawn item does not come back.
  const listed = new Set((await loadListings(token))
    .filter(row => row.owner_id === userId).map(row => row.have));
  owners[person.area] = { ...person, token, listed };
}
for (const item of listings) {
  const { name, token, listed } = owners[item.area];
  if (listed.has(item.have)) continue;
  const photos = await uploadPhoto(item, token);
  const credit = photos.length ? credits[photoName(item)] : null;
  const description = credit ? `${item.description}\n\n${credit}` : item.description;
  await api('POST', '/listings', { ...item, description, photos }, token);
  published++;
  console.log(`${name}: ${item.have}${photos.length ? '' : ' (no photo)'}`);
}
console.log(`Published ${published} listings. The logins are in tool/demo/accounts.json`);
