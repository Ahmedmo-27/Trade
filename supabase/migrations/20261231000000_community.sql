-- Favorites, blocking, chat and reports. Additive for older app builds.
-- Never UPDATE app_listings here: it would raise versions and expire pending proposals.

create table public.favorites (
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  listing_id uuid not null references public.app_listings on delete cascade,
  primary key (user_id, listing_id)
);
alter table public.favorites enable row level security;
revoke all on public.favorites from public, anon, authenticated;
grant select, insert (listing_id), delete on public.favorites to authenticated;
create policy "own favorites" on public.favorites for all to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- Traders have no public names, so label says who it was, such as "Owner of Guitar".
create table public.blocked_users (
  blocker_id uuid not null references auth.users on delete cascade,
  blocked_id uuid not null references auth.users on delete cascade,
  label text not null check (char_length(label) between 1 and 120),
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);
create index on public.blocked_users (blocked_id);
alter table public.blocked_users enable row level security;
revoke all on public.blocked_users from public, anon, authenticated;
grant select, delete on public.blocked_users to authenticated;
create policy "read own blocks" on public.blocked_users for select to authenticated
  using (blocker_id = (select auth.uid()));
create policy "remove own blocks" on public.blocked_users for delete to authenticated
  using (blocker_id = (select auth.uid()));

-- Everyone the caller blocked or was blocked by. The table's own policies hide the second half.
create function private.blocked_ids() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select blocked_id from public.blocked_users where blocker_id = auth.uid()
  union
  select blocker_id from public.blocked_users where blocked_id = auth.uid();
$$;

alter policy browse on public.app_listings
  using (owner_id = (select auth.uid())
    or (status = 'active' and owner_id <> all (array(select private.blocked_ids()))));

-- Covers every pair in a trade, also two others who blocked each other.
create function private.refuse_blocked_traders() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.app_proposal_participants other
             join public.blocked_users b
               on (b.blocker_id, b.blocked_id) in
                  ((new.user_id, other.user_id), (other.user_id, new.user_id))
             where other.proposal_id = new.proposal_id) then
    raise sqlstate 'PT409' using message = 'This trade is not available';
  end if;
  return null;
end $$;
create trigger refuse_blocked_traders after insert on public.app_proposal_participants
  for each row execute function private.refuse_blocked_traders();

create function public.block_trader(other uuid, label text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  caller uuid := auth.uid();
  shared uuid[];
begin
  if caller is null then
    raise sqlstate 'PT401' using message = 'Sign in first';
  end if;
  if other is null or other = caller then
    raise sqlstate 'PT400' using message = 'Choose another trader';
  end if;
  insert into public.blocked_users (blocker_id, blocked_id, label)
    values (caller, other, left(block_trader.label, 120))
    on conflict do nothing;

  select array_agg(mine.proposal_id) into shared
    from public.app_proposal_participants mine
    join public.app_proposal_participants theirs on theirs.proposal_id = mine.proposal_id
    where mine.user_id = caller and theirs.user_id = other;
  perform 1 from public.proposals p
    where p.id = any(shared) and p.status = 'pending' order by p.id for update;
  update public.proposals p
    set status = 'expired', status_reason = 'This trade is no longer available.', updated_at = now()
    where p.id = any(shared) and p.status = 'pending';
end $$;

-- Add rows by hand in the SQL Editor. The app has no access, so nobody can promote themselves.
create table public.app_admins (
  user_id uuid primary key references auth.users on delete cascade
);
alter table public.app_admins enable row level security;
revoke all on public.app_admins from public, anon, authenticated;

create function public.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.app_admins where user_id = auth.uid());
$$;

create table public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references auth.users on delete cascade,
  reported_id uuid not null references auth.users on delete cascade,
  listing_id uuid references public.app_listings on delete cascade,
  proposal_id uuid references public.proposals on delete cascade,
  item text not null,
  reason text not null check (char_length(btrim(reason)) between 1 and 60),
  details text not null default '' check (char_length(details) <= 500),
  status text not null default 'open' check (status in ('open','reviewed')),
  created_at timestamptz not null default now(),
  check (num_nonnulls(listing_id, proposal_id) = 1)
);
-- Two indexes, because a unique index treats the null column as always different.
create unique index reports_open_listing on public.reports (reporter_id, listing_id)
  where status = 'open' and listing_id is not null;
create unique index reports_open_trader on public.reports (reporter_id, reported_id, proposal_id)
  where status = 'open' and proposal_id is not null;
create index on public.reports (proposal_id);
alter table public.reports enable row level security;
revoke all on public.reports from public, anon, authenticated;
grant select on public.reports to authenticated;
create policy "admins read reports" on public.reports for select to authenticated
  using ((select public.is_admin()));

-- Looks up the item and the trader itself, so a report cannot name the wrong person.
create function public.report_trader(
  other uuid, reason text, details text, about_listing uuid default null, about_proposal uuid default null
) returns void
language plpgsql security definer set search_path = '' as $$
declare
  caller uuid := auth.uid();
  found_item text;
begin
  if caller is null then
    raise sqlstate 'PT401' using message = 'Sign in first';
  end if;
  if other is null or other = caller or num_nonnulls(about_listing, about_proposal) <> 1 then
    raise sqlstate 'PT400' using message = 'Choose what to report';
  end if;
  if about_listing is not null then
    select l.have into found_item from public.app_listings l
      where l.id = about_listing and l.owner_id = other and l.status = 'active';
  elsif private.is_proposal_participant(about_proposal) then
    select pp.item into found_item from public.app_proposal_participants pp
      where pp.proposal_id = about_proposal and pp.user_id = other;
  end if;
  if found_item is null then
    raise sqlstate 'PT404' using message = 'This is no longer available';
  end if;
  -- Reporting the same thing again keeps the first report.
  insert into public.reports (reporter_id, reported_id, listing_id, proposal_id, item, reason, details)
    values (caller, other, about_listing, about_proposal, found_item,
            report_trader.reason, coalesce(btrim(report_trader.details), ''))
    on conflict do nothing;
end $$;

create function public.review_report(report_id uuid, remove_listing boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare
  target uuid;
begin
  if not public.is_admin() then
    raise sqlstate 'PT403' using message = 'Only an admin can do this';
  end if;
  if remove_listing then
    select r.listing_id into target from public.reports r where r.id = report_id;
    -- The trigger on app_listings also expires its pending proposals.
    update public.app_listings l set status = 'withdrawn'
      where l.id = target and l.status = 'active';
  end if;
  -- Removing a listing answers every report about it.
  update public.reports r set status = 'reviewed'
    where r.id = report_id or r.listing_id = target;
end $$;

create table public.messages (
  id bigint generated always as identity primary key,
  proposal_id uuid not null references public.proposals on delete cascade,
  sender_id uuid not null default auth.uid() references auth.users on delete cascade,
  body text not null check (btrim(body) <> '' and char_length(body) <= 1000),
  created_at timestamptz not null default now()
);
create index on public.messages (proposal_id, id);

create function private.can_message(proposal_id uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.is_proposal_participant(can_message.proposal_id)
    and exists (select 1 from public.proposals p
                where p.id = can_message.proposal_id and p.status in ('pending','agreed'))
    and not exists (select 1 from public.app_proposal_participants pp
                    where pp.proposal_id = can_message.proposal_id
                      and pp.user_id in (select private.blocked_ids()));
$$;

alter table public.messages enable row level security;
revoke all on public.messages from public, anon, authenticated;
grant select, insert (proposal_id, body) on public.messages to authenticated;
create policy "participants read messages" on public.messages for select to authenticated
  using (private.is_proposal_participant(proposal_id));
create policy "admins read reported chats" on public.messages for select to authenticated
  using ((select public.is_admin())
    and exists (select 1 from public.reports r where r.proposal_id = messages.proposal_id));
create policy "participants send messages" on public.messages for insert to authenticated
  with check (sender_id = (select auth.uid()) and private.can_message(proposal_id));

-- Sends new messages to open chats. The tool/db tests have no Realtime.
do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.messages;
  end if;
end $$;

revoke execute on function private.blocked_ids(), private.can_message(uuid),
  private.refuse_blocked_traders() from public, anon, authenticated;
grant execute on function private.blocked_ids(), private.can_message(uuid) to authenticated;
revoke execute on function public.is_admin(), public.block_trader(uuid, text),
  public.report_trader(uuid, text, text, uuid, uuid),
  public.review_report(uuid, boolean) from public, anon;
grant execute on function public.is_admin(), public.block_trader(uuid, text),
  public.report_trader(uuid, text, text, uuid, uuid),
  public.review_report(uuid, boolean) to authenticated;
