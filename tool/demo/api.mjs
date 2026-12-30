// Calls the Node server named in client.json, or in SERVER_URL.
import { readFileSync } from 'node:fs';

const client = JSON.parse(readFileSync(new URL('../../client.json', import.meta.url), 'utf8'));
const server = process.env.SERVER_URL || client.SERVER_URL;
if (!server) throw new Error('Set SERVER_URL in client.json');

export async function api(method, path, body, token) {
  const response = await fetch(server + path, {
    method,
    signal: AbortSignal.timeout(60_000),
    headers: token ? { Authorization: `Bearer ${token}` } : {},
    body: body === undefined || Buffer.isBuffer(body) ? body : JSON.stringify(body),
  });
  const result = await response.json();
  if (response.ok) return result;
  throw Object.assign(new Error(result.error ?? `status ${response.status}`), { code: result.code });
}

export const signIn = ({ email, password }) => api('POST', '/auth/login', { email, password });

export async function listings(token) {
  const all = [];
  while (true) {
    const rows = await api('GET', `/listings?offset=${all.length}&limit=250`, undefined, token);
    all.push(...rows);
    if (rows.length < 250) return all;
  }
}
