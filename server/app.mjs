import { createServer } from 'node:http';

const MAX_BODY = 10_000;

export function createApp(supabaseUrl, publishableKey) {
  // Runs as the caller, so auth.uid() and row-level security apply in Postgres.
  async function callAsUser(token, fn, args) {
    // Node 22 provides fetch. Only the local multi-account tests need the JS SDK.
    try {
      const endpoint = new URL('/rest/v1/rpc/' + fn, supabaseUrl);
      const response = await fetch(endpoint, {
        method: 'POST',
        redirect: 'error',
        signal: AbortSignal.timeout(12000),
        headers: {
          apikey: publishableKey,
          Authorization: 'Bearer ' + token,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify(args),
      });
      const result = await response.json();
      if (response.ok) return [200, result];
      return [response.status, { error: result.message, code: result.code }];
    } catch {
      return [502, { error: 'Supabase is unreachable' }];
    }
  }

  async function handle(req) {
    const path = req.url.split('?')[0];
    if (req.method === 'GET' && path === '/health') return [200, { ok: true }];

    const respond = path.match(/^\/proposals\/([\w-]+)\/respond$/);
    if (req.method !== 'POST' || (path !== '/proposals' && !respond)) {
      return [404, { error: 'Not found' }];
    }

    const token = req.headers.authorization?.match(/^Bearer (\S+)$/i)?.[1];
    if (!token) return [401, { error: 'Sign in first' }];

    let text = '';
    req.setEncoding('utf8');
    for await (const chunk of req) if (text.length <= MAX_BODY) text += chunk;
    if (text.length > MAX_BODY) return [413, { error: 'Body too large' }];

    let body;
    try {
      body = JSON.parse(text);
    } catch {
      return [400, { error: 'Body must be JSON' }];
    }

    if (respond) {
      if (typeof body?.accept !== 'boolean') {
        return [400, { error: 'accept must be true or false' }];
      }
      return callAsUser(token, 'respond_to_proposal', {
        proposal_id: respond[1],
        accept: body.accept,
      });
    }

    if (!Array.isArray(body?.listing_ids) || !Array.isArray(body.versions)) {
      return [400, { error: 'listing_ids and versions must be lists' }];
    }
    if (body.cash !== undefined && !Number.isInteger(body.cash)) {
      return [400, { error: 'cash must be a whole number' }];
    }
    return callAsUser(token, 'create_proposal', {
      listing_ids: body.listing_ids,
      versions: body.versions,
      // Undefined is left out of the JSON, so plain offers are unchanged.
      cash: body.cash,
    });
  }

  return createServer(async (req, res) => {
    let status, body;
    try {
      [status, body] = await handle(req);
    } catch (error) {
      console.error(error);
      [status, body] = [500, { error: 'Server error' }];
    }
    res.writeHead(status, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify(body));
  });
}
