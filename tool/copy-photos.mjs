// Copies every photo in use from the old Cloudflare address into Supabase Storage, under the
// same names, so listings and profiles need no change. Safe to run again. Usage:
//   node --env-file=server/.env tool/copy-photos.mjs
const { SUPABASE_URL, SUPABASE_SECRET_KEY } = process.env;
if (!SUPABASE_URL || !SUPABASE_SECRET_KEY) {
  throw new Error('Set SUPABASE_URL and SUPABASE_SECRET_KEY in server/.env');
}
const from = process.env.OLD_PHOTOS_URL ?? 'https://trade-photos.ahmed2303479.workers.dev';

const call = (path, options = {}) => fetch(new URL(path, SUPABASE_URL), {
  signal: AbortSignal.timeout(60_000), ...options,
  headers: { apikey: SUPABASE_SECRET_KEY, ...options.headers },
});
async function pages(path, rowsOf = (body) => body) {
  const all = [];
  for (let page = 1; ; page++) {
    const response = await call(path(page));
    if (!response.ok) throw new Error(`${path(page).split('?')[0]}: ${response.status}`);
    const rows = rowsOf(await response.json());
    all.push(...rows);
    if (rows.length < 1000) return all;
  }
}
const table = (name, column, order) => pages(page =>
  `/rest/v1/${name}?select=${column}&order=${order}&limit=1000&offset=${(page - 1) * 1000}`);

const [listings, items, users] = await Promise.all([
  table('app_listings', 'photos', 'id'),
  // A traded listing may have changed since, so its proposal keeps its own copy.
  table('app_proposal_participants', 'details', 'proposal_id,position'),
  pages(page => `/auth/v1/admin/users?per_page=1000&page=${page}`, body => body.users),
]);
const isKey = /^[0-9a-f-]{36}\/[0-9a-f-]{36}$/;
const keys = [...new Set([
  ...listings.flatMap(row => row.photos ?? []),
  ...items.flatMap(row => row.details?.photos ?? []),
  ...users.map(user => String(user.user_metadata?.avatar_url ?? ''))
    .filter(url => url.startsWith(from)).map(url => url.slice(from.length + 1)),
])].filter(key => isKey.test(key));

const count = { copied: 0, already: 0, failed: 0 };
async function copy(key) {
  const photo = await fetch(`${from}/${key}`, { signal: AbortSignal.timeout(60_000) });
  if (!photo.ok) throw new Error(`the old photo answered ${photo.status}`);
  const response = await call(`/storage/v1/object/listing-photos/${key}`, {
    method: 'POST',
    headers: { 'Content-Type': photo.headers.get('Content-Type') },
    body: Buffer.from(await photo.arrayBuffer()),
  });
  if (response.ok) return 'copied';
  const problem = await response.text();
  if (/Duplicate|already exists/i.test(problem)) return 'already';
  throw new Error(problem);
}
// A few at a time, so neither service refuses them.
await Promise.all(Array.from({ length: 4 }, async () => {
  for (let key; (key = keys.pop());) {
    try {
      count[await copy(key)]++;
    } catch (error) {
      count.failed++;
      console.error(`${key}: ${error.message}`);
    }
  }
}));
console.log(`Copied ${count.copied}, already there ${count.already}, failed ${count.failed}`);
if (count.failed) process.exitCode = 1;
