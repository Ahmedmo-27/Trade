-- KAN-36. Apply before the proposals migration in a clean test database.
create table public.app_listings (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null default auth.uid() references auth.users,
  have text not null check (char_length(have) between 1 and 80),
  want text not null check (char_length(want) between 1 and 80),
  status text not null default 'active' check (status in ('active','withdrawn','committed')),
  version integer not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (lower(have) <> lower(want))
);
create index listings_owner on public.app_listings(owner_id);
alter table public.app_listings enable row level security;
revoke all on public.app_listings from public, anon, authenticated;
grant select, insert(have,want), update(have,want,status) on public.app_listings to authenticated;

create policy browse on public.app_listings for select to authenticated
  using (status = 'active' or owner_id = (select auth.uid()));
create policy publish on public.app_listings for insert to authenticated
  with check (owner_id = (select auth.uid()));
create policy manage on public.app_listings for update to authenticated
  using (owner_id = (select auth.uid()) and status = 'active')
  with check (owner_id = (select auth.uid()) and status in ('active','withdrawn'));

create function public.prepare_listing() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.have := btrim(regexp_replace(new.have, '\s+', ' ', 'g'));
  new.want := btrim(regexp_replace(new.want, '\s+', ' ', 'g'));
  if tg_op = 'UPDATE' then
    new.version := old.version + 1;
    new.updated_at := now();
  end if;
  return new;
end $$;
create trigger prepare_listing before insert or update on public.app_listings
  for each row execute function public.prepare_listing();
