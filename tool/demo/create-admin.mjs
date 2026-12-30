// Creates the admin's login and asks for its password. Usage:
//   node tool/demo/create-admin.mjs [email]
// It cannot grant admin access. That takes the SQL in the README, so the app's public key never can.
import { readFileSync } from 'node:fs';
import { hiddenPrompt } from './ask.mjs';

const client = JSON.parse(readFileSync(new URL('../../client.json', import.meta.url), 'utf8'));
const email = process.argv[2] ?? 'ahmed.mostafa@admin.com';

// The password is never saved or printed.
const { ask, close } = hiddenPrompt();
const password = await ask(`New password for ${email} (12 characters or more, hidden): `);
let problem;
if (password.length < 12) problem = 'Use at least 12 characters. An admin can read reported chats.';
else if (await ask('Type it again: ') !== password) problem = 'The passwords are different.';
close();

if (!problem) {
  const response = await fetch(`${client.SUPABASE_URL}/auth/v1/signup`, {
    method: 'POST',
    signal: AbortSignal.timeout(20_000),
    headers: { apikey: client.SUPABASE_PUBLISHABLE_KEY, 'Content-Type': 'application/json' },
    // Ofcom reserves this number for fiction, so it never reaches a stranger.
    body: JSON.stringify({
      email,
      password,
      data: { first_name: 'Ahmed', last_name: 'Mostafa', contact_mobile: '+44 7700 900999' },
    }),
  });
  const result = await response.json();
  if (!response.ok) problem = result.msg ?? result.message ?? `status ${response.status}`;
  else if (!result.access_token) problem = 'Supabase wants the email confirmed first, or the account already exists.';
}
if (problem) {
  console.error(`Not ready: ${problem}`);
  process.exitCode = 1;
} else {
  console.log(`Created ${email}. It still needs admin access.`);
}
