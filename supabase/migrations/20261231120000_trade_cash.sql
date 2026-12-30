-- Extra cash on a two-person offer. The proposal's creator always pays. Additive for older app builds.

alter table public.proposals
  add column cash int not null default 0 check (cash between 0 and 9999999);

-- Dropped, not replaced: a second overload would make two-argument calls ambiguous.
drop function public.create_proposal(uuid[], int[]);

-- Unchanged except for cash.
create function public.create_proposal(listing_ids uuid[], versions int[], cash int default 0) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  caller uuid := auth.uid();
  n int := cardinality(listing_ids);
  owners uuid[];
  items text[];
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

  if create_proposal.cash is null or create_proposal.cash not between 0 and 9999999 then
    raise sqlstate 'PT400' using message = 'Enter an amount up to 9999999';
  end if;
  if n = 3 and create_proposal.cash > 0 then
    raise sqlstate 'PT400' using message = 'Only a trade between two people can include cash';
  end if;

  perform 1 from public.app_listings l where l.id = any(listing_ids) order by l.id for update;

  select array_agg(l.owner_id order by t.pos), array_agg(l.have order by t.pos)
    into owners, items
    from unnest(listing_ids, versions) with ordinality as t(id, version, pos)
    join public.app_listings l on l.id = t.id and l.version = t.version and l.status = 'active';

  if cardinality(owners) is distinct from n then
    raise sqlstate 'PT409' using message = 'A listing has changed. Refresh and try again.';
  end if;
  if (select count(distinct o) from unnest(owners) o) <> n then
    raise sqlstate 'PT400' using message = 'Each listing must belong to a different trader';
  end if;
  if caller <> all(owners) then
    raise sqlstate 'PT403' using message = 'You are not part of this trade';
  end if;
  if n = 3 and exists (select 1 from generate_series(1, n) i
             join public.app_listings giver on giver.id = listing_ids[i]
             join public.app_listings receiver on receiver.id = listing_ids[i % n + 1]
             where not private.listing_fits(giver, receiver)) then
    raise sqlstate 'PT409' using message = 'These listings do not match';
  end if;

  smallest := array_position(listing_ids, (select i from unnest(listing_ids) i order by i limit 1));
  key := array_to_string(listing_ids[smallest:n] || listing_ids[1:smallest - 1], ',');

  select p.id into result_id from public.proposals p
    where p.cycle_key = key and p.status = 'pending';
  if result_id is null then
    insert into public.proposals (creator_id, cycle_key, cash)
      values (caller, key, create_proposal.cash)
      returning id into result_id;
    insert into public.app_proposal_participants
      (proposal_id, position, user_id, listing_id, listing_version, item, details, decision, decided_at)
    select result_id, i, owners[i], listing_ids[i], versions[i], items[i],
           jsonb_build_object('category', l.category, 'condition', l.condition,
             'description', l.description, 'photos', l.photos, 'area', l.area, 'destination', l.destination,
             'faults', l.faults, 'specs', l.specs, 'included', l.included),
           case when owners[i] = caller then 'accepted' else 'pending' end,
           case when owners[i] = caller then now() end
      from generate_series(1, n) i
      join public.app_listings l on l.id = listing_ids[i];
  elsif create_proposal.cash > 0 and not exists (select 1 from public.proposals p
      where p.id = result_id and p.creator_id = caller and p.cash = create_proposal.cash) then
    -- Returning the open offer would silently drop the new amount.
    raise sqlstate 'PT409'
      using message = 'There is already an open offer for these items. Find it under Proposals.';
  end if;

  return private.proposal_json(result_id);
end $$;

-- Sets the total the creator pays. The caller accepts at that price and the
-- creator, who had accepted the old one, must answer again.
create function public.request_cash(proposal_id uuid, cash int) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  caller uuid := auth.uid();
  target uuid := proposal_id;
  offer public.proposals;
begin
  if caller is null then
    raise sqlstate 'PT401' using message = 'Sign in first';
  end if;
  if not private.is_proposal_participant(target) then
    raise sqlstate 'PT404' using message = 'Proposal not found';
  end if;

  select * into offer from public.proposals p where p.id = target for update;
  if offer.status <> 'pending' then
    raise sqlstate 'PT409' using message = 'This proposal is closed';
  end if;
  if offer.creator_id = caller then
    raise sqlstate 'PT403' using message = 'Only the trader who got the offer can ask for cash';
  end if;
  if (select count(*) from public.app_proposal_participants pp where pp.proposal_id = target) <> 2 then
    raise sqlstate 'PT400' using message = 'Only a trade between two people can include cash';
  end if;
  if not exists (select 1 from public.app_proposal_participants pp
                 where pp.proposal_id = target and pp.user_id = caller and pp.decision = 'pending') then
    raise sqlstate 'PT409' using message = 'You have already answered';
  end if;
  if request_cash.cash is null or request_cash.cash not between offer.cash + 1 and 9999999 then
    raise sqlstate 'PT400' using message = 'Ask for more than the offer, up to 9999999';
  end if;

  update public.proposals p set cash = request_cash.cash, updated_at = now() where p.id = target;
  update public.app_proposal_participants pp
    set decision = case when pp.user_id = caller then 'accepted' else 'pending' end,
        decided_at = case when pp.user_id = caller then now() end
    where pp.proposal_id = target;
  return private.proposal_json(target);
end $$;

revoke execute on function public.create_proposal(uuid[], int[], int),
  public.request_cash(uuid, int) from public, anon;
grant execute on function public.create_proposal(uuid[], int[], int),
  public.request_cash(uuid, int) to authenticated;
