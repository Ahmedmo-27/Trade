-- KAN-45. Needs public.app_listings (id uuid, owner_id uuid, have, want, status, version int) from KAN-36.

create schema if not exists private;
grant usage on schema private to authenticated;

create table public.proposals (
  id uuid primary key default gen_random_uuid(),
  creator_id uuid not null references auth.users,
  status text not null default 'pending'
    check (status in ('pending', 'agreed', 'declined', 'expired')),
  status_reason text,
  cycle_key text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index proposals_one_pending_per_cycle
  on public.proposals (cycle_key) where status = 'pending';

create table public.app_proposal_participants (
  proposal_id uuid not null references public.proposals on delete cascade,
  position int not null,
  user_id uuid not null references auth.users,
  -- No foreign key, so old proposals survive a deleted listing.
  listing_id uuid not null,
  listing_version int not null,
  item text not null,
  decision text not null default 'pending'
    check (decision in ('pending', 'accepted', 'declined')),
  decided_at timestamptz,
  primary key (proposal_id, position),
  unique (proposal_id, user_id)
);
create index on public.app_proposal_participants (user_id);
create index on public.app_proposal_participants (listing_id);

-- A policy that queried proposal_participants itself would recurse.
create function private.is_proposal_participant(proposal_id uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.app_proposal_participants pp
    where pp.proposal_id = is_proposal_participant.proposal_id
      and pp.user_id = (select auth.uid())
  );
$$;

alter table public.proposals enable row level security;
alter table public.app_proposal_participants enable row level security;
revoke all on public.proposals, public.app_proposal_participants from anon, authenticated;
grant select on public.proposals, public.app_proposal_participants to authenticated;
create policy "participants read proposals" on public.proposals
  for select to authenticated using (private.is_proposal_participant(id));
create policy "participants read participants" on public.app_proposal_participants
  for select to authenticated using (private.is_proposal_participant(proposal_id));

-- Must match the matching rules in KAN-41.
create function private.normalize_item(item text) returns text
language sql immutable set search_path = '' as $$
  select lower(btrim(regexp_replace(item, '\s+', ' ', 'g')));
$$;

create function private.proposal_json(proposal_id uuid) returns jsonb
language sql stable set search_path = '' as $$
  select to_jsonb(p) || jsonb_build_object('participants', (
    select jsonb_agg(to_jsonb(pp) order by pp.position)
    from public.app_proposal_participants pp where pp.proposal_id = p.id
  ))
  from public.proposals p where p.id = proposal_json.proposal_id;
$$;

-- PTxxx error codes become HTTP status xxx.
create function public.create_proposal(listing_ids uuid[], versions int[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  caller uuid := auth.uid();
  n int := cardinality(listing_ids);
  owners uuid[];
  items text[];
  haves text[];
  wants text[];
  smallest int;
  key text;
  result_id uuid;
begin
  if caller is null then
    raise sqlstate 'PT401' using message = 'Sign in first';
  end if;
  if n is null or n not in (2, 3) or cardinality(versions) is distinct from n then
    raise sqlstate 'PT400' using message = 'A trade needs two or three listings';
  end if;

  perform 1 from public.app_listings l where l.id = any(listing_ids) order by l.id for update;

  select array_agg(l.owner_id order by t.pos), array_agg(l.have order by t.pos),
         array_agg(private.normalize_item(l.have) order by t.pos),
         array_agg(private.normalize_item(l.want) order by t.pos)
    into owners, items, haves, wants
    from unnest(listing_ids, versions) with ordinality as t(id, version, pos)
    join public.app_listings l on l.id = t.id and l.version = t.version and l.status = 'active';

  if cardinality(owners) is distinct from n then
    raise sqlstate 'PT409' using message = 'A listing has changed. Look for matches again.';
  end if;
  if (select count(distinct o) from unnest(owners) o) <> n then
    raise sqlstate 'PT400' using message = 'Each listing must belong to a different trader';
  end if;
  if caller <> all(owners) then
    raise sqlstate 'PT403' using message = 'You are not part of this trade';
  end if;
  if haves <> wants[2:n] || wants[1] then
    raise sqlstate 'PT409' using message = 'These listings do not match';
  end if;

  smallest := array_position(listing_ids, (select i from unnest(listing_ids) i order by i limit 1));
  key := array_to_string(listing_ids[smallest:n] || listing_ids[1:smallest - 1], ',');

  select p.id into result_id from public.proposals p
    where p.cycle_key = key and p.status = 'pending';
  if result_id is null then
    insert into public.proposals (creator_id, cycle_key) values (caller, key)
      returning id into result_id;
    insert into public.app_proposal_participants
      (proposal_id, position, user_id, listing_id, listing_version, item, decision, decided_at)
    select result_id, i, owners[i], listing_ids[i], versions[i], items[i],
           case when owners[i] = caller then 'accepted' else 'pending' end,
           case when owners[i] = caller then now() end
      from generate_series(1, n) i;
  end if;

  return private.proposal_json(result_id);
end $$;

create function public.respond_to_proposal(proposal_id uuid, accept boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  caller uuid := auth.uid();
  target uuid := proposal_id;
  current_status text;
  current_decision text;
begin
  if caller is null then
    raise sqlstate 'PT401' using message = 'Sign in first';
  end if;
  if accept is null then
    raise sqlstate 'PT400' using message = 'Accept or decline the proposal';
  end if;
  if not private.is_proposal_participant(target) then
    raise sqlstate 'PT404' using message = 'Proposal not found';
  end if;

  -- Listings before proposals, everywhere. The reverse order can deadlock.
  perform 1 from public.app_listings l
    where l.id in (select pp.listing_id from public.app_proposal_participants pp
                   where pp.proposal_id = target)
    order by l.id for update;
  select p.status into current_status from public.proposals p where p.id = target for update;
  select pp.decision into current_decision from public.app_proposal_participants pp
    where pp.proposal_id = target and pp.user_id = caller;

  if current_status <> 'pending' then
    raise sqlstate 'PT409' using message = 'This proposal is closed';
  end if;
  if current_decision <> 'pending' then
    raise sqlstate 'PT409' using message = 'You have already answered';
  end if;

  update public.app_proposal_participants pp
    set decision = case when accept then 'accepted' else 'declined' end, decided_at = now()
    where pp.proposal_id = target and pp.user_id = caller;

  if not accept then
    update public.proposals p
      set status = 'declined', status_reason = 'A trader declined.', updated_at = now()
      where p.id = target;
  elsif exists (select 1 from public.app_proposal_participants pp
                left join public.app_listings l on l.id = pp.listing_id
                  and l.version = pp.listing_version and l.status = 'active'
                where pp.proposal_id = target and l.id is null) then
    -- Return, not raise: an error would roll this back.
    update public.proposals p
      set status = 'expired', status_reason = 'A listing changed.', updated_at = now()
      where p.id = target;
  elsif not exists (select 1 from public.app_proposal_participants pp
                    where pp.proposal_id = target and pp.decision <> 'accepted') then
    update public.proposals p set status = 'agreed', updated_at = now() where p.id = target;
    -- The trigger below runs once per listing, so lock every competitor in one order first.
    perform 1 from public.proposals p
      where p.status = 'pending' and p.id in (
        select other.proposal_id from public.app_proposal_participants other
        join public.app_proposal_participants mine on mine.listing_id = other.listing_id
        where mine.proposal_id = target)
      order by p.id for update;
    update public.app_listings l set status = 'committed'
      where l.id in (select pp.listing_id from public.app_proposal_participants pp
                     where pp.proposal_id = target);
  else
    update public.proposals p set updated_at = now() where p.id = target;
  end if;

  return private.proposal_json(target);
end $$;

create function private.expire_listing_proposals() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  reason text := 'A listing was edited.';
begin
  if tg_op = 'DELETE' then
    reason := 'A listing was removed.';
  elsif (old.have, old.want, old.status, old.version)
        is not distinct from (new.have, new.want, new.status, new.version) then
    return null;
  elsif new.status = 'committed' then
    reason := 'A listing was traded elsewhere.';
  elsif new.status <> 'active' then
    reason := 'A listing was withdrawn.';
  end if;

  perform 1 from public.proposals p
    where p.status = 'pending' and p.id in (
      select pp.proposal_id from public.app_proposal_participants pp where pp.listing_id = old.id)
    order by p.id for update;
  update public.proposals p
    set status = 'expired', status_reason = reason, updated_at = now()
    where p.status = 'pending' and p.id in (
      select pp.proposal_id from public.app_proposal_participants pp where pp.listing_id = old.id);
  return null;
end $$;

create trigger expire_listing_proposals after update or delete on public.app_listings
  for each row execute function private.expire_listing_proposals();

-- New functions are callable by everyone until revoked.
-- Restrict only the helpers owned by this migration.
revoke execute on function private.is_proposal_participant(uuid),
  private.normalize_item(text), private.proposal_json(uuid),
  private.expire_listing_proposals() from public, anon, authenticated;
grant execute on function private.is_proposal_participant(uuid) to authenticated;
revoke execute on function public.create_proposal(uuid[], int[]),
  public.respond_to_proposal(uuid, boolean) from public, anon;
grant execute on function public.create_proposal(uuid[], int[]),
  public.respond_to_proposal(uuid, boolean) to authenticated;
