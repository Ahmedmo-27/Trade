// Checks demo logins and gives them a new password. Usage:
//   node tool/demo/set-password.mjs <new password> [email ...]
// Without emails it changes every account in accounts.json.
import { readFileSync, writeFileSync } from 'node:fs';
import { api, signIn } from './api.mjs';

const here = name => new URL(name, import.meta.url);
const accounts = JSON.parse(readFileSync(here('accounts.json'), 'utf8'));
const [password, ...emails] = process.argv.slice(2);
if (!password || password.includes('@')) throw new Error('Give the new password first');

const saved = Object.values(accounts);
for (const email of emails.length ? emails : saved.map(account => account.email)) {
  const account = saved.find(account => account.email === email);
  try {
    if (!account) throw new Error('not in accounts.json');
    const { access_token } = await signIn(account);
    if (account.password !== password) {
      await api('PUT', '/auth/user', { password }, access_token);
      account.password = password;
      // seed.mjs signs in with these, so they must stay current.
      writeFileSync(here('accounts.json'), JSON.stringify(accounts, null, 2) + '\n');
      await signIn(account);
    }
    console.log(`OK      ${email}`);
  } catch (error) {
    process.exitCode = 1;
    console.log(`FAILED  ${email}: ${error.message}`);
  }
}
