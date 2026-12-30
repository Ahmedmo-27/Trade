-- Listing and profile photos, uploaded by the Node server as the signed-in trader.
-- Anyone with a photo's link can view it. The tool/db tests have no Storage.
do $$ begin
  if to_regclass('storage.buckets') is null then return; end if;

  insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('listing-photos', 'listing-photos', true, 5242880,
            array['image/jpeg', 'image/png', 'image/webp'])
    on conflict (id) do nothing;

  -- Each trader adds photos to a folder named after their ID, and cannot replace them.
  create policy "add own photos" on storage.objects for insert to authenticated
    with check (bucket_id = 'listing-photos'
      and (storage.foldername(name))[1] = (select auth.uid())::text);
end $$;
