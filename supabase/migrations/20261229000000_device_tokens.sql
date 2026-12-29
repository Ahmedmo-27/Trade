-- Phones that receive notifications. The app can only use the two functions below.
create table public.device_tokens (
  token text primary key check (char_length(token) between 1 and 4096),
  user_id uuid not null references auth.users on delete cascade,
  updated_at timestamptz not null default now()
);
create index on public.device_tokens (user_id);
alter table public.device_tokens enable row level security;
revoke all on public.device_tokens from public, anon, authenticated;

-- A phone belongs to whoever signed in on it last.
create function public.register_device_token(device_token text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then
    raise sqlstate 'PT401' using message = 'Sign in first';
  end if;
  insert into public.device_tokens (token, user_id) values (device_token, auth.uid())
  on conflict (token) do update set user_id = excluded.user_id, updated_at = now();
end $$;

create function public.remove_device_token(device_token text) returns void
language sql security definer set search_path = '' as $$
  delete from public.device_tokens where token = device_token and user_id = auth.uid();
$$;

revoke execute on function public.register_device_token(text),
  public.remove_device_token(text) from public, anon;
grant execute on function public.register_device_token(text),
  public.remove_device_token(text) to authenticated;
