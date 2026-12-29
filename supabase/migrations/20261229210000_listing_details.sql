-- Item details, category matching, contacts and receipts. Additive, so older app builds keep working.
-- Never UPDATE app_listings here: it would raise versions and expire pending proposals.

alter table public.app_listings
  add column category text,
  add column condition text check (condition in ('new','like_new','used')),
  add column description text check (char_length(description) between 1 and 1000),
  -- R2 object keys issued by the photo Worker, never URLs.
  add column photos text[] not null default '{}' check (
    cardinality(photos) <= 5 and array_position(photos, null) is null
    and array_to_string(photos, ',') ~ '^([0-9a-f-]{36}/[0-9a-f-]{36}(,|$))*$'),
  add column want_category text,
  add column want_item text check (char_length(want_item) between 1 and 80),
  add column want_min_condition text check (want_min_condition in ('new','like_new','used')),
  add constraint app_listings_category check (category in ('Cameras','Phones','Computers','Gaming',
    'Audio','Musical instruments','Books','Clothing','Sports','Home','Other')),
  add constraint app_listings_want_category check (want_category in ('Cameras','Phones','Computers','Gaming',
    'Audio','Musical instruments','Books','Clothing','Sports','Home','Other')),
  add constraint app_listings_want_limits check (
    want_category is not null or (want_item is null and want_min_condition is null));
grant insert (category, condition, description, photos, want_category, want_item, want_min_condition),
  update (category, condition, description, photos, want_category, want_item, want_min_condition)
  on public.app_listings to authenticated;

create or replace function public.prepare_listing() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.have := btrim(regexp_replace(new.have, '\s+', ' ', 'g'));
  new.want := btrim(regexp_replace(new.want, '\s+', ' ', 'g'));
  new.want_item := nullif(btrim(regexp_replace(new.want_item, '\s+', ' ', 'g')), '');
  new.description := nullif(btrim(new.description), '');
  if tg_op = 'UPDATE' then
    -- An older app edits only the text, so its old limits no longer apply.
    if new.want is distinct from old.want
       and (new.want_category, new.want_item, new.want_min_condition)
         is not distinct from (old.want_category, old.want_item, old.want_min_condition) then
      new.want_category := null;
      new.want_item := null;
      new.want_min_condition := null;
    end if;
    new.version := old.version + 1;
    new.updated_at := now();
  end if;
  return new;
end $$;

-- Must match _fits in lib/listing.dart. test/fixtures/match_cases.json checks both.
create function private.listing_fits(giver public.app_listings, receiver public.app_listings)
returns boolean language sql stable set search_path = '' as $$
  select coalesce(case
    when receiver.want_category is null then
      private.normalize_item(giver.have) = private.normalize_item(receiver.want)
    else giver.category = receiver.want_category
      and (receiver.want_item is null
        or string_to_array(private.normalize_item(receiver.want_item), ' ')
          <@ string_to_array(private.normalize_item(giver.have), ' '))
      and (receiver.want_min_condition is null
        or array_position(array['used','like_new','new'], giver.condition)
          >= array_position(array['used','like_new','new'], receiver.want_min_condition))
  end, false);
$$;

alter table public.app_proposal_participants
  -- A copy, because other traders cannot read a committed listing.
  add column details jsonb,
  add column received_at timestamptz;

create or replace function public.create_proposal(listing_ids uuid[], versions int[]) returns jsonb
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

  perform 1 from public.app_listings l where l.id = any(listing_ids) order by l.id for update;

  select array_agg(l.owner_id order by t.pos), array_agg(l.have order by t.pos)
    into owners, items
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
  if exists (select 1 from generate_series(1, n) i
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
    insert into public.proposals (creator_id, cycle_key) values (caller, key)
      returning id into result_id;
    insert into public.app_proposal_participants
      (proposal_id, position, user_id, listing_id, listing_version, item, details, decision, decided_at)
    select result_id, i, owners[i], listing_ids[i], versions[i], items[i],
           jsonb_build_object('category', l.category, 'condition', l.condition,
             'description', l.description, 'photos', l.photos),
           case when owners[i] = caller then 'accepted' else 'pending' end,
           case when owners[i] = caller then now() end
      from generate_series(1, n) i
      join public.app_listings l on l.id = listing_ids[i];
  end if;

  return private.proposal_json(result_id);
end $$;

-- A trade is complete once it is agreed and every participant has received_at.
-- There is no 'completed' status, because older app builds reject unknown ones.
create function public.confirm_received(proposal_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  target uuid := proposal_id;
begin
  if auth.uid() is null then
    raise sqlstate 'PT401' using message = 'Sign in first';
  end if;
  if not private.is_proposal_participant(target) then
    raise sqlstate 'PT404' using message = 'Proposal not found';
  end if;
  if not exists (select 1 from public.proposals p where p.id = target and p.status = 'agreed') then
    raise sqlstate 'PT409' using message = 'Everyone must accept the trade first';
  end if;
  update public.app_proposal_participants pp set received_at = now()
    where pp.proposal_id = target and pp.user_id = auth.uid() and pp.received_at is null;
  return private.proposal_json(target);
end $$;

create table public.trader_contacts (
  user_id uuid primary key default auth.uid() references auth.users on delete cascade,
  name text not null check (char_length(btrim(name)) between 1 and 60),
  phone text not null check (phone ~ '^\+?[0-9][0-9 ()-]{6,19}$')
);

create function private.shares_agreed_trade(other uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.app_proposal_participants mine
    join public.app_proposal_participants theirs on theirs.proposal_id = mine.proposal_id
    join public.proposals p on p.id = mine.proposal_id and p.status = 'agreed'
    where mine.user_id = (select auth.uid()) and theirs.user_id = other
  );
$$;

alter table public.trader_contacts enable row level security;
revoke all on public.trader_contacts from public, anon, authenticated;
grant select, insert, update on public.trader_contacts to authenticated;
create policy "read own and agreed contacts" on public.trader_contacts for select to authenticated
  using (user_id = (select auth.uid()) or private.shares_agreed_trade(user_id));
create policy "add own contact" on public.trader_contacts for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy "change own contact" on public.trader_contacts for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

revoke execute on function private.listing_fits(public.app_listings, public.app_listings),
  private.shares_agreed_trade(uuid) from public, anon, authenticated;
grant execute on function private.shares_agreed_trade(uuid) to authenticated;
revoke execute on function public.confirm_received(uuid) from public, anon;
grant execute on function public.confirm_received(uuid) to authenticated;
