-- Area, faults, specs and extras, and "used" split into good and fair. Additive for older app builds.
-- Never UPDATE app_listings here: it would raise versions and expire pending proposals.

alter table public.app_listings
  add column area text check (char_length(btrim(area)) between 2 and 60),
  -- Null: not stated. Empty: the owner says there are none.
  add column faults text check (char_length(faults) <= 300),
  -- Labels and text, such as {"Storage": "256GB"}. The app defines the labels.
  -- One bad value would stop every app loading the list, so only text is allowed.
  add column specs jsonb not null default '{}' check (
    jsonb_typeof(specs) = 'object' and char_length(specs::text) <= 1000
    and not jsonb_path_exists(specs, 'strict $.* ? (@.type() != "string")')),
  add column included text[] not null default '{}' check (
    cardinality(included) <= 4
    and included <@ array['Original box','Charger','Receipt','Warranty']),
  drop constraint app_listings_condition_check,
  add constraint app_listings_condition_check
    check (condition in ('new','like_new','good','fair')),
  drop constraint app_listings_want_min_condition_check,
  add constraint app_listings_want_min_condition_check
    check (want_min_condition in ('new','like_new','good','fair'));
grant insert (area, faults, specs, included), update (area, faults, specs, included)
  on public.app_listings to authenticated;

-- Must match _fits in lib/listing.dart. test/fixtures/match_cases.json checks both.
create or replace function private.listing_fits(giver public.app_listings, receiver public.app_listings)
returns boolean language sql stable set search_path = '' as $$
  select coalesce(case
    when receiver.want_category is null then
      private.normalize_item(giver.have) = private.normalize_item(receiver.want)
    else giver.category = receiver.want_category
      and (receiver.want_item is null
        or string_to_array(private.normalize_item(receiver.want_item), ' ')
          <@ string_to_array(private.normalize_item(giver.have), ' '))
      and (receiver.want_min_condition is null
        or array_position(array['fair','good','like_new','new'], giver.condition)
          >= array_position(array['fair','good','like_new','new'], receiver.want_min_condition))
  end, false);
$$;

-- Unchanged except for the new keys in details.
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
             'description', l.description, 'photos', l.photos, 'area', l.area,
             'faults', l.faults, 'specs', l.specs, 'included', l.included),
           case when owners[i] = caller then 'accepted' else 'pending' end,
           case when owners[i] = caller then now() end
      from generate_series(1, n) i
      join public.app_listings l on l.id = listing_ids[i];
  end if;

  return private.proposal_json(result_id);
end $$;
