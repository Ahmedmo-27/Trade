import { createClient } from 'npm:@supabase/supabase-js@2';
import { JWT } from 'npm:google-auth-library@10';
import { handle } from './handler.mjs';

const env = (name: string) => Deno.env.get(name) ?? '';

const db = createClient(env('SUPABASE_URL'), env('SUPABASE_SERVICE_ROLE_KEY'));

async function send(message: unknown) {
  const account = JSON.parse(env('FIREBASE_SERVICE_ACCOUNT'));
  const google = new JWT({
    email: account.client_email,
    key: account.private_key,
    scopes: ['https://www.googleapis.com/auth/firebase.messaging'],
  });
  const { token } = await google.getAccessToken();
  const response = await fetch(
    `https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`,
    {
      method: 'POST',
      headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ message }),
    },
  );
  if (response.ok) return 'sent';
  const problem = await response.text();
  console.error(response.status, problem);
  return problem.includes('UNREGISTERED') ? 'unregistered' : 'failed';
}

Deno.serve((request) =>
  handle(request, {
    secret: env('WEBHOOK_SECRET'),
    findTokens: async (userId: string) => {
      const { data, error } = await db.from('device_tokens').select('token').eq('user_id', userId);
      if (error) throw error;
      return data.map((row) => row.token);
    },
    findOthers: async (proposalId: string, senderId: string) => {
      const { data, error } = await db.from('app_proposal_participants').select('user_id')
        .eq('proposal_id', proposalId).neq('user_id', senderId);
      if (error) throw error;
      return data.map((row) => row.user_id);
    },
    send,
    removeToken: async (token: string) => {
      await db.from('device_tokens').delete().eq('token', token);
    },
  })
);
