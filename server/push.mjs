import { createSign } from 'node:crypto';

// Tells the other traders about a new offer, a request for cash or a chat message.
// `event` is what the trigger in supabase/webhook.sql sends for the changed row.
export async function notify({ type, table, record }, { findTokens, findOthers, send, removeToken }) {
  let users, notification;
  // The sender's own row is already accepted, so only the others are told.
  if (type === 'INSERT' && table === 'app_proposal_participants' && record?.decision === 'pending') {
    users = [record.user_id];
    notification = { title: 'New trade offer', body: `Someone wants to trade for your ${record.item}` };
  } else if (type === 'UPDATE' && table === 'app_proposal_participants' && record?.decision === 'pending') {
    users = [record.user_id];
    notification = { title: 'Extra cash requested', body: `Someone wants cash on top of your ${record.item}` };
  } else if (type === 'INSERT' && table === 'messages') {
    users = await findOthers(record.proposal_id, record.sender_id);
    // Without the text, because a lock screen shows it to anyone.
    notification = { title: 'Trade chat', body: 'New message about your trade' };
  } else {
    return;
  }
  for (const user of users) {
    for (const token of await findTokens(user)) {
      const result = await send({ token, notification, data: { proposal_id: record.proposal_id } });
      if (result === 'unregistered') await removeToken(token);
    }
  }
}

/**
 * The live connections for notify(), or undefined when the settings are missing.
 * The secret key bypasses row-level security, so nothing else may use it.
 */
export function pushFromEnv({
  SUPABASE_URL, SUPABASE_SECRET_KEY, FIREBASE_SERVICE_ACCOUNT, WEBHOOK_SECRET,
}) {
  if (!SUPABASE_SECRET_KEY || !FIREBASE_SERVICE_ACCOUNT || !WEBHOOK_SECRET) return undefined;
  const account = JSON.parse(FIREBASE_SERVICE_ACCOUNT);
  const timeout = () => AbortSignal.timeout(10_000);

  async function table(method, path) {
    const response = await fetch(new URL('/rest/v1/' + path, SUPABASE_URL), {
      method, signal: timeout(), headers: { apikey: SUPABASE_SECRET_KEY },
    });
    if (!response.ok) throw new Error(`${path.split('?')[0]}: ${response.status}`);
    return method === 'GET' ? response.json() : null;
  }

  let access = { token: '', until: 0 };
  async function accessToken() {
    if (Date.now() < access.until) return access.token;
    const now = Math.floor(Date.now() / 1000);
    const encode = (value) => Buffer.from(JSON.stringify(value)).toString('base64url');
    const claims = `${encode({ alg: 'RS256', typ: 'JWT' })}.${encode({
      iss: account.client_email,
      scope: 'https://www.googleapis.com/auth/firebase.messaging',
      aud: 'https://oauth2.googleapis.com/token',
      iat: now,
      exp: now + 3600,
    })}`;
    const signature = createSign('RSA-SHA256').update(claims).sign(account.private_key, 'base64url');
    const response = await fetch('https://oauth2.googleapis.com/token', {
      method: 'POST',
      signal: timeout(),
      body: new URLSearchParams({
        grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
        assertion: `${claims}.${signature}`,
      }),
    });
    if (!response.ok) throw new Error(`Google sign-in: ${response.status}`);
    const { access_token, expires_in } = await response.json();
    access = { token: access_token, until: Date.now() + (expires_in - 60) * 1000 };
    return access.token;
  }

  return {
    secret: WEBHOOK_SECRET,
    findTokens: async (user) =>
      (await table('GET', `device_tokens?select=token&user_id=eq.${encodeURIComponent(user)}`))
        .map((row) => row.token),
    findOthers: async (proposal, sender) =>
      (await table('GET', 'app_proposal_participants?select=user_id'
        + `&proposal_id=eq.${encodeURIComponent(proposal)}&user_id=neq.${encodeURIComponent(sender)}`))
        .map((row) => row.user_id),
    removeToken: (token) => table('DELETE', `device_tokens?token=eq.${encodeURIComponent(token)}`),
    async send(message) {
      const response = await fetch(
        `https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`, {
          method: 'POST',
          signal: timeout(),
          headers: {
            Authorization: `Bearer ${await accessToken()}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({ message }),
        });
      if (response.ok) return 'sent';
      const problem = await response.text();
      console.error(response.status, problem);
      return problem.includes('UNREGISTERED') ? 'unregistered' : 'failed';
    },
  };
}
