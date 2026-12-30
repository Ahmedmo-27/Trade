-- Run once in the Supabase SQL Editor, after the migrations. Not in migrations/, because
-- it needs pg_net and Vault (the tool/db tests have neither) and holds the Node server's
-- address. For another server, change it below. Where this file has already run with an older
-- address, run only the create function statement, as create or replace.
create extension if not exists pg_net;

select vault.create_secret(
  replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''),
  'notify_proposal_webhook_secret',
  'Same value as WEBHOOK_SECRET on the Node server'
);

create or replace function public.notify_proposal() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform net.http_post(
    url := 'https://trade-server.ahmed2303479.workers.dev/notifications',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-webhook-secret', (select decrypted_secret from vault.decrypted_secrets
                           where name = 'notify_proposal_webhook_secret')),
    body := jsonb_build_object('type', tg_op, 'table', tg_table_name, 'record', to_jsonb(new))
  );
  return new;
exception when others then
  -- A failed notification must never block the offer itself.
  raise warning 'notify_proposal: %', sqlerrm;
  return new;
end $$;
revoke execute on function public.notify_proposal() from public, anon, authenticated;

create trigger notify_proposal after insert on public.app_proposal_participants
  for each row when (new.decision = 'pending') execute function public.notify_proposal();

-- Chat messages, after migrations/20261231000000_community.sql. Where the rest of this file has
-- already run, run only this statement: the secret and the function above exist.
create trigger notify_message after insert on public.messages
  for each row execute function public.notify_proposal();

-- Requests for cash, after migrations/20261231120000_trade_cash.sql. Where the rest of this file
-- has already run, run only this statement.
create trigger notify_cash_request after update of decision on public.app_proposal_participants
  for each row when (old.decision = 'accepted' and new.decision = 'pending')
  execute function public.notify_proposal();
