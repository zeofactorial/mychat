-- Supabase > SQL Editor-এ একবার Run করো (APK ইনস্টলের আগে)।

-- ১) প্রোফাইল ছবির আকৃতির জন্য নতুন কলাম
alter table public.profiles add column if not exists shape int not null default 5;

-- ২) যে অ্যাকাউন্ট ইমেইল যাচাই করেনি, ১ ঘণ্টা পর অটো মুছে যাবে (প্রতি ৩০ মিনিটে চেক)
create extension if not exists pg_cron;
select cron.schedule('delete-unverified-users', '*/30 * * * *',
  $$ delete from auth.users where email_confirmed_at is null and created_at < now() - interval '1 hour' $$);

-- ঐচ্ছিক: প্রথম চেকের আগে দেখো কোনগুলো unverified (Confirm email এখন বন্ধ থাকলে সব verified ধরা হয়):
-- select id, email, created_at from auth.users where email_confirmed_at is null;

-- ৩) নতুন ইউজারের ডিফল্ট নোটিফিকেশন সাউন্ড = bubble
alter table public.profiles alter column sound set default 'bubble';

-- ৪) চ্যাট রিকোয়েস্ট
create table if not exists public.chat_requests (
  id bigint generated always as identity primary key,
  from_user uuid not null references auth.users(id) on delete cascade,
  to_user uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','accepted','declined')),
  created_at timestamptz default now(),
  unique (from_user, to_user)
);
alter table public.chat_requests enable row level security;
drop policy if exists chat_requests_read on public.chat_requests;
create policy chat_requests_read on public.chat_requests for select to authenticated
  using (auth.uid() = from_user or auth.uid() = to_user);
grant select on public.chat_requests to authenticated;
do $$ begin
  alter publication supabase_realtime add table public.chat_requests;
exception when duplicate_object then null; end $$;

create or replace function public.send_chat_request(other uuid) returns text
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); r public.chat_requests;
begin
  if me is null or other is null or other = me then return 'invalid'; end if;
  select * into r from public.chat_requests
    where (from_user = me and to_user = other) or (from_user = other and to_user = me)
    order by id desc limit 1;
  if found then
    if r.status = 'accepted' then return 'accepted'; end if;
    if r.status = 'pending' and r.from_user = other then return 'incoming'; end if;
    if r.status = 'pending' and r.from_user = me then return 'pending'; end if;
    delete from public.chat_requests where id = r.id;
  end if;
  insert into public.chat_requests(from_user, to_user) values (me, other);
  return 'sent';
end $$;

create or replace function public.accept_chat_request(rid bigint) returns text
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); r public.chat_requests;
begin
  update public.chat_requests set status = 'accepted'
    where id = rid and to_user = me and status = 'pending' returning * into r;
  if r.id is null then raise exception 'request not found'; end if;
  return public.get_or_create_dm(r.from_user)::text;
end $$;

create or replace function public.decline_chat_request(rid bigint) returns void
language sql security definer set search_path = public as $$
  update public.chat_requests set status = 'declined'
    where id = rid and to_user = auth.uid() and status = 'pending';
$$;

grant execute on function public.send_chat_request(uuid) to authenticated;
grant execute on function public.accept_chat_request(bigint) to authenticated;
grant execute on function public.decline_chat_request(bigint) to authenticated;
