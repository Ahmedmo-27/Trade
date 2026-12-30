// Cloudflare entry point for the same server that index.mjs runs locally.
import { httpServerHandler } from 'cloudflare:node';
import { env } from 'cloudflare:workers';
import { createApp } from './app.mjs';
import { pushFromEnv } from './push.mjs';

export default httpServerHandler(
  createApp(env.SUPABASE_URL, env.SUPABASE_PUBLISHABLE_KEY, { push: pushFromEnv(env) }).listen(3000),
);
