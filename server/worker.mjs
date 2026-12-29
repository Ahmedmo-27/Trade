// Cloudflare entry point for the same server that index.mjs runs locally.
import { httpServerHandler } from 'cloudflare:node';
import { env } from 'cloudflare:workers';
import { createApp } from './app.mjs';

export default httpServerHandler(
  createApp(env.SUPABASE_URL, env.SUPABASE_PUBLISHABLE_KEY).listen(3000),
);
