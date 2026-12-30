import { createApp } from './app.mjs';
import { pushFromEnv } from './push.mjs';

const { SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, PORT = 3000 } = process.env;
if (!SUPABASE_URL || !SUPABASE_PUBLISHABLE_KEY) {
  throw new Error('Set SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY in server/.env');
}

const push = pushFromEnv(process.env);
createApp(SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, { push }).listen(PORT, () => {
  console.log(`Trade server listening on port ${PORT}. Notifications are ${push ? 'on' : 'off'}.`);
});
