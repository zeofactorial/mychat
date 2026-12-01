create table if not exists device_tokens (
  token text primary key,
  user_id uuid not null references auth.users on delete cascade,
  updated_at timestamptz default now()
);

alter table device_tokens enable row level security;

create or replace function register_token(t text)
returns void
language sql
security definer
set search_path = public
as $$
  insert into device_tokens (token, user_id) values (t, auth.uid())
  on conflict (token) do update set user_id = auth.uid(), updated_at = now();
$$;

create or replace function unregister_token(t text)
returns void
language sql
security definer
set search_path = public
as $$
  delete from device_tokens where token = t and user_id = auth.uid();
$$;

revoke all on function register_token(text) from public;
revoke all on function unregister_token(text) from public;
grant execute on function register_token(text) to authenticated;
grant execute on function unregister_token(text) to authenticated;
