-- What signed-in traders see about each other: name, photo and how many people reported them.
-- Never the phone number, and never who reported them or why.
create index on public.reports (reported_id);

create function public.trader_profile(trader uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', u.id,
    'name', left(coalesce(
      nullif(btrim(c.name), ''),
      nullif(btrim(concat_ws(' ', u.raw_user_meta_data->>'first_name',
                                  u.raw_user_meta_data->>'last_name')), '')), 60),
    -- Users write their own metadata, so pass on only a key from their own folder, not a link.
    'photo', substring(u.raw_user_meta_data->>'avatar_url' from u.id::text || '/[0-9a-f-]{36}$'),
    -- People, not reports, so one person cannot raise it twice. Includes unreviewed reports.
    'reports', (select count(distinct r.reporter_id) from public.reports r where r.reported_id = u.id))
  from auth.users u
  left join public.trader_contacts c on c.user_id = u.id
  where u.id = trader_profile.trader;
$$;
revoke execute on function public.trader_profile(uuid) from public, anon;
grant execute on function public.trader_profile(uuid) to authenticated;
