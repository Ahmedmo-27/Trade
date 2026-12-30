// Runs for each new row in app_proposal_participants and messages, and when a
// request for cash reopens the creator's decision.
export async function handle(request, { secret, findTokens, findOthers, send, removeToken }) {
  if (!secret || request.headers.get('x-webhook-secret') !== secret) {
    return new Response('Forbidden', { status: 403 });
  }
  const { type, table, record } = await request.json();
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
    return new Response('Ignored');
  }
  for (const user of users) {
    for (const token of await findTokens(user)) {
      const result = await send({ token, notification, data: { proposal_id: record.proposal_id } });
      if (result === 'unregistered') await removeToken(token);
    }
  }
  return new Response('Done');
}
