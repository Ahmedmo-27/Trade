-- Stand-in for Ali's listings table. For local tests only: delete it when KAN-36 lands.
create table public.listings (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null default auth.uid() references auth.users,
  have text not null,
  want text not null,
  status text not null default 'active' check (status in ('active', 'withdrawn', 'committed')),
  version int not null default 1
);

alter table public.listings enable row level security;
revoke all on public.listings from anon, authenticated;
grant select on public.listings to authenticated;
grant insert (have, want) on public.listings to authenticated;
grant update (have, want, status) on public.listings to authenticated;

create policy "read listings" on public.listings for select to authenticated using (true);
create policy "add own listings" on public.listings for insert to authenticated
  with check (owner_id = (select auth.uid()));
create policy "change own uncommitted listings" on public.listings for update to authenticated
  using (owner_id = (select auth.uid()) and status <> 'committed')
  with check (owner_id = (select auth.uid()) and status <> 'committed');

create function public.bump_listing_version() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.version := old.version + 1;
  return new;
end $$;
create trigger bump_listing_version before update on public.listings
  for each row execute function public.bump_listing_version();
