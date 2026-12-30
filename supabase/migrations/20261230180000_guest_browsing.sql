-- Guests browse active listings without an account. Everything else still needs one.
grant select on public.app_listings to anon;
create policy "guests browse" on public.app_listings for select to anon
  using (status = 'active');
