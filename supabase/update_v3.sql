-- Supabase > SQL Editor-এ একবার Run করো (update_v2.sql চালানোর পরে)।
-- এটা চ্যাট রিকোয়েস্টের নিয়মটা সার্ভারেও বাধ্যতামূলক করে (শুধু অ্যাপে নয়)।

-- ১) আগে থেকে চ্যাট থাকলে রিকোয়েস্ট লাগবে না
create or replace function public.send_chat_request(other uuid) returns text
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); r public.chat_requests;
begin
  if me is null or other is null or other = me then return 'invalid'; end if;

  if exists (
    select 1 from public.conversations c
    where not c.is_group
      and exists (select 1 from public.conversation_members where conversation_id = c.id and user_id = me)
      and exists (select 1 from public.conversation_members where conversation_id = c.id and user_id = other)
  ) then
    return 'accepted';
  end if;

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

-- ২) রিকোয়েস্ট গ্রহণ ছাড়া নতুন ইনবক্স বানানো যাবে না
create or replace function public.get_or_create_dm(other uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare cid uuid; me uuid := auth.uid();
begin
  if me is null or other is null or other = me then raise exception 'invalid request'; end if;

  select c.id into cid from public.conversations c
  where not c.is_group
    and exists (select 1 from public.conversation_members where conversation_id = c.id and user_id = me)
    and exists (select 1 from public.conversation_members where conversation_id = c.id and user_id = other)
  limit 1;
  if cid is not null then return cid; end if;

  if not exists (
    select 1 from public.chat_requests
    where status = 'accepted'
      and ((from_user = me and to_user = other) or (from_user = other and to_user = me))
  ) then
    raise exception 'chat request not accepted';
  end if;

  insert into public.conversations (is_group, created_by) values (false, me) returning id into cid;
  insert into public.conversation_members values (cid, me), (cid, other);
  return cid;
end $$;

-- ৩) গ্রুপে শুধু কানেক্টেড (চ্যাট আছে বা রিকোয়েস্ট গ্রহণ হয়েছে) মানুষ যোগ করা যাবে
create or replace function public.create_group(gname text, members uuid[]) returns uuid
language plpgsql security definer set search_path = public as $$
declare cid uuid; me uuid := auth.uid(); u uuid;
begin
  if me is null then raise exception 'not signed in'; end if;
  foreach u in array members loop
    if u <> me
       and not exists (
         select 1 from public.chat_requests
         where status = 'accepted'
           and ((from_user = me and to_user = u) or (from_user = u and to_user = me)))
       and not exists (
         select 1 from public.conversations c
         where not c.is_group
           and exists (select 1 from public.conversation_members where conversation_id = c.id and user_id = me)
           and exists (select 1 from public.conversation_members where conversation_id = c.id and user_id = u))
    then
      raise exception 'You can only add people you are connected with';
    end if;
  end loop;

  insert into public.conversations (is_group, name, created_by) values (true, gname, me) returning id into cid;
  insert into public.conversation_members (conversation_id, user_id)
  select cid, x from unnest(members || me) as x
  on conflict do nothing;
  return cid;
end $$;

-- ৪) যাদের সাউন্ড এখনো আগের "default" আছে, তাদের Bubble করে দেওয়া
update public.profiles set sound = 'bubble' where sound = 'default';
alter table public.profiles alter column sound set default 'bubble';
