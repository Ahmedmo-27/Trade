// Runs for each new row in app_proposal_participants.
export async function handle(request, { secret, findTokens, send, removeToken }) {
  if (!secret || request.headers.get('x-webhook-secret') !== secret) {
    return new Response('Forbidden', { status: 403 });
  }
  const { type, table, record } = await request.json();
  // The sender's own row is already accepted, so only the others are told.
  if (type !== 'INSERT' || table !== 'app_proposal_participants' || record?.decision !== 'pending') {
    return new Response('Ignored');
  }
  for (const token of await findTokens(record.user_id)) {
    const result = await send({
      token,
      notification: { title: 'New trade offer', body: `Someone wants to trade for your ${record.item}` },
      data: { proposal_id: record.proposal_id },
    });
    if (result === 'unregistered') await removeToken(token);
  }
  return new Response('Done');
}
