// Checks demo logins and gives them a new password. Usage:
//   node tool/demo/set-password.mjs <new password> [email ...]
// Without emails it changes every account in accounts.json.
import { readFileSync, writeFileSync } from 'node:fs';

const here = name => new URL(name, import.meta.url);
const client = JSON.parse(readFileSync(here('../../client.json'), 'utf8'));
const accounts = JSON.parse(readFileSync(here('accounts.json'), 'utf8'));
const [password, ...emails] = process.argv.slice(2);
if (!password || password.includes('@')) throw new Error('Give the new password first');

async function auth(method, path, body, token) {
  const response = await fetch(`${client.SUPABASE_URL}/auth/v1/${path}`, {
    method,
    signal: AbortSignal.timeout(20_000),
    headers: {
      apikey: client.SUPABASE_PUBLISHABLE_KEY,
      'Content-Type': 'application/json',
      ...(token && { Authorization: `Bearer ${token}` }),
    },
    body: JSON.stringify(body),
  });
  const result = await response.json();
  if (!response.ok) throw new Error(result.msg ?? result.message ?? `status ${response.status}`);
  return result;
}
const signIn = (email, password) => auth('POST', 'token?grant_type=password', { email, password });

const saved = Object.values(accounts);
for (const email of emails.length ? emails : saved.map(account => account.email)) {
  const account = saved.find(account => account.email === email);
  try {
    if (!account) throw new Error('not in accounts.json');
    const { access_token } = await signIn(email, account.password);
    if (account.password !== password) {
      await auth('PUT', 'user', { password }, access_token);
      account.password = password;
      // seed.mjs signs in with these, so they must stay current.
      writeFileSync(here('accounts.json'), JSON.stringify(accounts, null, 2) + '\n');
      await signIn(email, password);
    }
    console.log(`OK      ${email}`);
  } catch (error) {
    process.exitCode = 1;
    console.log(`FAILED  ${email}: ${error.message}`);
  }
}
