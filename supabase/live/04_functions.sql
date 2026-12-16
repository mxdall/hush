-- Hush live database schema, dumped from the Supabase project qgdicbumwnqahjxunlma
-- on 2026-12-16 (EET) by the STEP 0 audit. Generated from pg_catalog, not hand written.

CREATE OR REPLACE FUNCTION public.accept_invite(inviter_username text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  me uuid := auth.uid();
  them public.profiles%rowtype;
  existing public.friendships%rowtype;
begin
  if me is null then return jsonb_build_object('error', 'not signed in'); end if;
  if inviter_username is null or length(trim(inviter_username)) = 0 then return jsonb_build_object('error', 'no username'); end if;
  select * into them from public.profiles where lower(username) = lower(trim(inviter_username)) limit 1;
  if them.id is null then return jsonb_build_object('error', 'no such user'); end if;
  if them.id = me then return jsonb_build_object('ok', true, 'self', true, 'username', them.username); end if;

  select * into existing from public.friendships
    where (requester = me and addressee = them.id) or (requester = them.id and addressee = me)
    limit 1;

  if existing.id is not null then
    if existing.status is distinct from 'accepted' then
      update public.friendships set status = 'accepted', responded_at = now() where id = existing.id;
    end if;
  else
    insert into public.friendships (requester, addressee, status, responded_at)
    values (them.id, me, 'accepted', now());
  end if;

  return jsonb_build_object('ok', true, 'peer', them.id, 'username', them.username, 'name', coalesce(them.display_name, them.username));
end $function$


CREATE OR REPLACE FUNCTION public.adopt_account_by_email()
 RETURNS SETOF profiles
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
declare
  me uuid := auth.uid();
  my_email text;
  cand uuid;
begin
  if me is null then return; end if;
  if exists (select 1 from public.profiles where id = me) then
    return query select * from public.profiles where id = me;
    return;
  end if;

  -- the only trustworthy address is the one the identity provider verified
  select email into my_email from auth.users where id = me;
  if my_email is null or lower(my_email) like '%@hush.local' then return; end if;

  select p.id into cand
  from public.profiles p
  join auth.users u on u.id = p.id
  where p.id <> me
    and lower(u.email) = lower(my_email)
    and lower(u.email) not like '%@hush.local'
  order by u.created_at asc
  limit 1;

  if cand is null then return; end if;
  perform public.merge_profiles(cand, me);
  return query select * from public.profiles where id = me;
end $function$


CREATE OR REPLACE FUNCTION public.app_public_state()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform publish_due_shouts();
  return jsonb_build_object(
    'announcements', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'kind', s.kind, 'body', s.body, 'at', s.created_at) order by s.created_at desc)
                               from owner_shouts s where s.active), '[]'::jsonb),
    'flags', coalesce((select jsonb_object_agg(f.key, f.enabled) from feature_flags f), '{}'::jsonb),
    'platforms', coalesce((select jsonb_object_agg(a.platform, jsonb_build_object('min', a.min_version, 'latest', a.latest_version,
                               'maintenance', a.maintenance, 'message', a.message)) from app_config a), '{}'::jsonb)
  );
end $function$


CREATE OR REPLACE FUNCTION public.are_friends(a uuid, b uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (
    select 1 from public.friendships f
    where f.status = 'accepted'
      and ((f.requester = a and f.addressee = b) or (f.addressee = a and f.requester = b))
  );
$function$


CREATE OR REPLACE FUNCTION public.caps_for(p_user uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  with mine as (
    select r.* from user_roles ur join roles r on r.key = ur.role
     where ur.user_id = p_user and (ur.expires_at is null or ur.expires_at > now())
  ), base as (select role from profiles where id = p_user)
  select jsonb_build_object(
    'owner', coalesce((select role = 'owner' from base), false),
    'send',      coalesce((select role = 'owner' from base), false) or (not coalesce((select bool_or(deny_send) from mine), false)),
    'story',     coalesce((select role = 'owner' from base), false) or (not coalesce((select bool_or(deny_story) from mine), false)),
    'video',     coalesce((select role = 'owner' from base), false) or (not coalesce((select bool_or(deny_video) from mine), false)),
    'group_call',coalesce((select role = 'owner' from base), false) or (not coalesce((select bool_or(deny_group_call) from mine), false)),
    'moderate',  coalesce((select role = 'owner' from base), false) or coalesce((select bool_or(can_moderate) from mine), false),
    'invite',    coalesce((select role = 'owner' from base), false) or coalesce((select bool_or(can_invite) from mine), false),
    'broadcast', coalesce((select role = 'owner' from base), false) or coalesce((select bool_or(can_broadcast) from mine), false)
  );
$function$


CREATE OR REPLACE FUNCTION public.channel_allows(p_channel uuid, p_user uuid, p_cap text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare n int; hit boolean; isowner boolean;
begin
  if p_user is null then return true; end if;
  select coalesce(role = 'owner', false) into isowner from profiles where id = p_user;
  if coalesce(isowner, false) then return true; end if;
  select count(*) into n from group_channel_perms where channel_id = p_channel;
  if n = 0 then return true; end if;
  select coalesce(bool_or(case when p_cap = 'read' then p.can_read else p.can_post end), false) into hit
    from group_channel_perms p
   where p.channel_id = p_channel
     and p.role in (
       select ur.role from user_roles ur
        where ur.user_id = p_user and (ur.expires_at is null or ur.expires_at > now())
       union
       select pr.role from profiles pr where pr.id = p_user and pr.role is not null);
  return coalesce(hit, false);
end $function$


CREATE OR REPLACE FUNCTION public.channel_create(p_group uuid, p_name text, p_kind text DEFAULT 'text'::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare cid uuid; clean text; nxt int;
begin
  if not exists (select 1 from group_members where group_id = p_group and user_id = auth.uid()) then
    raise exception 'You are not in this group.' using errcode = '42501';
  end if;
  clean := lower(regexp_replace(coalesce(p_name, ''), '[^a-zA-Z0-9 _-]', '', 'g'));
  clean := regexp_replace(trim(clean), '\s+', '-', 'g');
  if clean = '' then raise exception 'Give the channel a name.'; end if;
  select coalesce(max(position), 0) + 1 into nxt from group_channels where group_id = p_group;
  insert into group_channels(group_id, name, kind, position, created_by)
    values (p_group, clean, case when p_kind = 'voice' then 'voice' else 'text' end, nxt, auth.uid())
    returning id into cid;
  return cid;
end $function$


CREATE OR REPLACE FUNCTION public.channel_delete(p_channel uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare gid uuid; n int; keep uuid; moved int;
begin
  select group_id into gid from group_channels where id = p_channel;
  if gid is null then raise exception 'No such channel.'; end if;
  if not exists (select 1 from group_members where group_id = gid and user_id = auth.uid()) then
    raise exception 'You are not in this group.' using errcode = '42501';
  end if;
  select count(*) into n from group_channels where group_id = gid;
  if n <= 1 then raise exception 'A group needs at least one channel.'; end if;

  select id into keep from group_channels
   where group_id = gid and id <> p_channel
   order by position, name limit 1;
  if keep is null then raise exception 'A group needs at least one channel.'; end if;

  update group_messages set channel_id = keep where channel_id = p_channel;
  get diagnostics moved = row_count;
  delete from group_channels where id = p_channel;
  perform 1;
  raise notice 'moved % messages', moved;
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.channel_messages(p_channel uuid, p_limit integer DEFAULT 80)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare gid uuid;
begin
  select group_id into gid from group_channels where id = p_channel;
  if gid is null then raise exception 'No such channel.'; end if;
  if not exists (select 1 from group_members where group_id = gid and user_id = auth.uid()) then
    raise exception 'You are not in this group.' using errcode = '42501';
  end if;
  if not channel_allows(p_channel, auth.uid(), 'read') then
    raise exception 'That channel is for other roles.' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.at) from (
      select m.id, m.sender, m.body, m.created_at as at, m.attachment_url, m.attachment_type, m.reply_to,
             m.pinned, m.pinned_at, p.username, p.display_name
        from group_messages m left join profiles p on p.id = m.sender
       where m.channel_id = p_channel
       order by m.created_at desc limit least(coalesce(p_limit, 80), 300)) t), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.channel_perm_clear(p_channel uuid, p_role text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare gid uuid;
begin
  select group_id into gid from group_channels where id = p_channel;
  if gid is null then raise exception 'No such channel.'; end if;
  if not exists (select 1 from group_members where group_id = gid and user_id = auth.uid()) then
    raise exception 'You are not in this group.' using errcode = '42501';
  end if;
  delete from group_channel_perms where channel_id = p_channel and role = p_role;
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.channel_perm_set(p_channel uuid, p_role text, p_can_read boolean DEFAULT true, p_can_post boolean DEFAULT true)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare gid uuid;
begin
  select group_id into gid from group_channels where id = p_channel;
  if gid is null then raise exception 'No such channel.'; end if;
  if not exists (select 1 from group_members where group_id = gid and user_id = auth.uid()) then
    raise exception 'You are not in this group.' using errcode = '42501';
  end if;
  if not exists (select 1 from roles where key = p_role) then
    raise exception 'No such role.';
  end if;
  insert into group_channel_perms(channel_id, role, can_read, can_post)
    values (p_channel, p_role, coalesce(p_can_read, true), coalesce(p_can_post, true))
    on conflict (channel_id, role) do update
      set can_read = excluded.can_read, can_post = excluded.can_post;
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.channel_perms(p_channel uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare gid uuid;
begin
  select group_id into gid from group_channels where id = p_channel;
  if gid is null then raise exception 'No such channel.'; end if;
  if not exists (select 1 from group_members where group_id = gid and user_id = auth.uid()) then
    raise exception 'You are not in this group.' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('role', p.role, 'label', r.label, 'emoji', r.emoji,
                                        'can_read', p.can_read, 'can_post', p.can_post)
                     order by r.rank desc, p.role)
      from group_channel_perms p left join roles r on r.key = p.role
     where p.channel_id = p_channel), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.channel_pins(p_channel uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare gid uuid;
begin
  select group_id into gid from group_channels where id = p_channel;
  if gid is null then raise exception 'No such channel.'; end if;
  if not exists (select 1 from group_members where group_id = gid and user_id = auth.uid()) then
    raise exception 'You are not in this group.' using errcode = '42501';
  end if;
  if not channel_allows(p_channel, auth.uid(), 'read') then
    raise exception 'That channel is for other roles.' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.pinned_at desc) from (
      select m.id, m.sender, m.body, m.created_at as at, m.pinned_at,
             m.attachment_url, m.attachment_type, p.username, p.display_name
        from group_messages m left join profiles p on p.id = m.sender
       where m.channel_id = p_channel and m.pinned
       order by m.pinned_at desc limit 50) t), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.channel_rename(p_channel uuid, p_name text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare gid uuid; clean text;
begin
  select group_id into gid from group_channels where id = p_channel;
  if gid is null then raise exception 'No such channel.'; end if;
  if not exists (select 1 from group_members where group_id = gid and user_id = auth.uid()) then
    raise exception 'You are not in this group.' using errcode = '42501';
  end if;
  clean := lower(regexp_replace(coalesce(p_name, ''), '[^a-zA-Z0-9 _-]', '', 'g'));
  clean := regexp_replace(trim(clean), '\s+', '-', 'g');
  if clean = '' then raise exception 'Give the channel a name.'; end if;
  update group_channels set name = clean where id = p_channel;
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.flag_on(p_key text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  select coalesce((select enabled from feature_flags where key = p_key), true);
$function$


CREATE OR REPLACE FUNCTION public.group_channels_for(p_group uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  select coalesce((select jsonb_agg(jsonb_build_object(
           'id', c.id, 'name', c.name, 'kind', c.kind, 'position', c.position,
           'locked', not channel_allows(c.id, auth.uid(), 'read'),
           'readonly', channel_allows(c.id, auth.uid(), 'read') and not channel_allows(c.id, auth.uid(), 'post'),
           'messages', (select count(*) from group_messages m where m.channel_id = c.id),
           'pins', (select count(*) from group_messages m where m.channel_id = c.id and m.pinned))
         order by c.position, c.name)
       from group_channels c
      where c.group_id = p_group
        and exists (select 1 from group_members m
                     where m.group_id = p_group and m.user_id = auth.uid())), '[]'::jsonb);
$function$


CREATE OR REPLACE FUNCTION public.guard_banned_sender()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  if exists (select 1 from profiles p where p.id = new.sender and p.banned) then
    raise exception 'this account is suspended' using errcode = '42501';
  end if;
  return new;
end $function$


CREATE OR REPLACE FUNCTION public.guard_blocked_words()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare w text;
begin
  if coalesce(new.body, '') = '' then return new; end if;
  select word into w from blocked_words
   where position(word in lower(new.body)) > 0 limit 1;
  if w is not null then
    raise exception 'That message is blocked.' using errcode = '42501';
  end if;
  return new;
end $function$


CREATE OR REPLACE FUNCTION public.guard_caps()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare cap text := tg_argv[0]; uid uuid; c jsonb;
begin
  if cap = 'send' then
    uid := new.sender;
  elsif cap = 'group_call' then
    uid := new.started_by;
  else
    uid := new.owner;
  end if;
  c := caps_for(uid);
  if not coalesce((c ->> cap)::boolean, true) then
    raise exception 'Your account cannot do that right now.' using errcode = '42501';
  end if;
  return new;
end $function$


CREATE OR REPLACE FUNCTION public.guard_channel_belongs()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare ok boolean;
begin
  if new.channel_id is null then
    select id into new.channel_id from group_channels
     where group_id = new.group_id
     order by position, name limit 1;
  end if;
  select exists(select 1 from group_channels c where c.id = new.channel_id and c.group_id = new.group_id) into ok;
  if not ok then
    raise exception 'That channel is not part of this group.' using errcode = '42501';
  end if;
  -- auth.uid() is null for the service role and for direct SQL, which is how
  -- the server itself writes; only a signed-in client is held to the lock.
  if auth.uid() is not null and not channel_allows(new.channel_id, auth.uid(), 'post') then
    raise exception 'That channel is read-only for you.' using errcode = '42501';
  end if;
  return new;
end $function$


CREATE OR REPLACE FUNCTION public.guard_comments_off()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  if exists (select 1 from comments_off o where o.user_id = new.user_id and (o.until is null or o.until > now())) then
    raise exception 'Commenting is turned off for this account.' using errcode = '42501';
  end if;
  return new;
end $function$


CREATE OR REPLACE FUNCTION public.guard_flag()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare k text := tg_argv[0];
begin
  if not flag_on(k) then
    raise exception 'That is switched off right now.' using errcode = '42501';
  end if;
  return new;
end $function$


CREATE OR REPLACE FUNCTION public.guard_group_locked()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  if exists (select 1 from groups g where g.id = new.group_id and g.locked) then
    raise exception 'This group is locked.' using errcode = '42501';
  end if;
  return new;
end $function$


CREATE OR REPLACE FUNCTION public.guard_profile_role()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if tg_op = 'INSERT' then
    new.role := 'member';
    return new;
  end if;
  if new.role is distinct from old.role and auth.uid() is not null then
    raise exception 'role cannot be changed from the app';
  end if;
  return new;
end $function$


CREATE OR REPLACE FUNCTION public.guard_rate_limit()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare lim int; recent int;
begin
  select per_minute into lim from rate_limits where user_id = new.sender;
  if lim is null then return new; end if;
  select count(*) into recent from messages where sender = new.sender and created_at > now() - interval '1 minute';
  if recent >= lim then
    raise exception 'Slow down: % messages a minute is the limit on this account.', lim using errcode = '42501';
  end if;
  return new;
end $function$


CREATE OR REPLACE FUNCTION public.guard_signups()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  if not flag_on('signups_open') then
    raise exception 'Signups are closed.' using errcode = '42501';
  end if;
  return new;
end $function$


CREATE OR REPLACE FUNCTION public.handle_new_user()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  uname text;
begin
  uname := coalesce(nullif(new.raw_user_meta_data->>'username',''),
                    'user' || substr(new.id::text, 1, 8));
  insert into public.profiles (id, username, display_name)
  values (new.id, uname, coalesce(nullif(new.raw_user_meta_data->>'display_name',''), uname))
  on conflict (id) do nothing;
  return new;
end;
$function$


CREATE OR REPLACE FUNCTION public.has_recovery_code()
 RETURNS boolean
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.recovery_codes where user_id = auth.uid() and used_at is null);
$function$


CREATE OR REPLACE FUNCTION public.is_group_member(gid uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.group_members m where m.group_id = gid and m.user_id = auth.uid());
$function$


CREATE OR REPLACE FUNCTION public.is_owner(uid uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((select role = 'owner' from public.profiles where id = uid), false);
$function$


CREATE OR REPLACE FUNCTION public.leave_group(gid uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  delete from public.group_members where group_id = gid and user_id = auth.uid();
  if not exists (select 1 from public.group_members where group_id = gid) then
    delete from public.group_messages where group_id = gid;
    delete from public.groups where id = gid;
  end if;
end $function$


CREATE OR REPLACE FUNCTION public.log_error(p_where text, p_message text, p_detail text DEFAULT NULL::text, p_platform text DEFAULT 'web'::text)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  insert into error_log(user_id, where_at, message, detail, platform)
  values (auth.uid(), left(coalesce(p_where, ''), 200), left(coalesce(p_message, ''), 500), left(coalesce(p_detail, ''), 4000), left(coalesce(p_platform, 'web'), 20));
$function$


CREATE OR REPLACE FUNCTION public.make_general_channel()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  insert into group_channels(group_id, name, position) values (new.id, 'general', 0)
    on conflict (group_id, name) do nothing;
  return new;
end $function$


CREATE OR REPLACE FUNCTION public.mark_messages_seen(peer uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then raise exception 'auth required'; end if;
  update public.messages set seen_at = now()
   where recipient = auth.uid() and sender = peer and seen_at is null;
end $function$


CREATE OR REPLACE FUNCTION public.merge_profiles(old_id uuid, new_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
declare
  j jsonb;
  orig_name text;
  r record;
begin
  if old_id is null or new_id is null or old_id = new_id then return; end if;
  if not exists (select 1 from public.profiles where id = old_id) then return; end if;

  insert into public.profile_migrations (old_id, new_id, kind, snapshot)
  select old_id, new_id, 'merge_auto',
         jsonb_build_object('at', now(), 'old_profile_row', to_jsonb(p),
                            'old_auth_email', (select email from auth.users where id = old_id),
                            'new_auth_email', (select email from auth.users where id = new_id))
  from public.profiles p where p.id = old_id;

  delete from public.profiles where id = new_id;

  select to_jsonb(p) into j from public.profiles p where p.id = old_id;
  orig_name := j->>'username';
  update public.profiles set username = orig_name || '.old.' || substr(old_id::text, 1, 6) where id = old_id;
  j := j || jsonb_build_object('id', new_id, 'updated_at', now());
  insert into public.profiles select * from jsonb_populate_record(null::public.profiles, j);

  for r in
    select tc.table_name, kcu.column_name
    from information_schema.table_constraints tc
    join information_schema.key_column_usage kcu
      on kcu.constraint_name = tc.constraint_name and kcu.table_schema = tc.table_schema
    join information_schema.constraint_column_usage ccu
      on ccu.constraint_name = tc.constraint_name and ccu.table_schema = tc.table_schema
    where tc.constraint_type = 'FOREIGN KEY'
      and tc.table_schema = 'public' and ccu.table_schema = 'public'
      and ccu.table_name = 'profiles' and tc.table_name <> 'profiles'
  loop
    begin
      execute format('update public.%I set %I = $1 where %I = $2', r.table_name, r.column_name, r.column_name)
        using new_id, old_id;
    exception when unique_violation then
      execute format('delete from public.%I where %I = $1', r.table_name, r.column_name) using old_id;
      execute format('update public.%I set %I = $1 where %I = $2', r.table_name, r.column_name, r.column_name)
        using new_id, old_id;
    end;
  end loop;

  delete from public.profiles where id = old_id;
  delete from auth.users where id = old_id;
end $function$


CREATE OR REPLACE FUNCTION public.message_pin(p_message uuid, p_pinned boolean DEFAULT true)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare gid uuid;
begin
  select group_id into gid from group_messages where id = p_message;
  if gid is null then raise exception 'No such message.'; end if;
  if not exists (select 1 from group_members where group_id = gid and user_id = auth.uid()) then
    raise exception 'You are not in this group.' using errcode = '42501';
  end if;
  if coalesce(p_pinned, true) then
    update group_messages set pinned = true, pinned_by = auth.uid(), pinned_at = now() where id = p_message;
  else
    update group_messages set pinned = false, pinned_by = null, pinned_at = null where id = p_message;
  end if;
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.my_flags()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  select coalesce((select jsonb_object_agg(key, enabled) from user_flags where user_id = auth.uid()), '{}'::jsonb);
$function$


CREATE OR REPLACE FUNCTION public.my_notices()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  select coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'body', n.body, 'kind', n.kind, 'at', n.created_at) order by n.created_at desc)
                     from notices n where n.user_id = auth.uid() and n.seen_at is null), '[]'::jsonb);
$function$


CREATE OR REPLACE FUNCTION public.notices_seen(p_ids uuid[])
 RETURNS integer
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  with u as (update notices set seen_at = now() where user_id = auth.uid() and id = any(p_ids) returning 1)
  select count(*)::int from u;
$function$


CREATE OR REPLACE FUNCTION public.notify_new_message()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform net.http_post(
    url := 'https://qgdicbumwnqahjxunlma.supabase.co/functions/v1/send-push',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer sb_publishable_NG2WJjrm8GZln2cGJtO0dA_Ik0KyUwx',
      'x-hush-secret', 'hushpushbb84b8c6e8e1ab173c2a9948'
    ),
    body := jsonb_build_object(
      'user_id', NEW.recipient,
      'title', 'Hush',
      'body', left(NEW.body, 90),
      'url', '/hush/'
    )
  );
  return NEW;
end $function$


CREATE OR REPLACE FUNCTION public.owner_add_word(p_session uuid, p_word text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  if coalesce(trim(p_word), '') = '' then raise exception 'empty word'; end if;
  insert into blocked_words(word, added_by) values (lower(trim(p_word)), auth.uid()) on conflict (word) do nothing;
  perform owner_log('word_add', lower(trim(p_word)));
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_app_config(p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(a) order by a.platform) from app_config a), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_audit_list(p_session uuid, p_limit integer DEFAULT 100)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.at desc) from (
      select a.id, a.at, a.actor, p.username as actor_name, a.action, a.target, a.detail
      from owner_audit a left join profiles p on p.id = a.actor
      order by a.at desc limit least(coalesce(p_limit, 100), 500)
    ) t
  ), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_backup(p_session uuid, p_table text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare out jsonb;
begin
  perform owner_guard(p_session, true);
  if p_table not in ('feature_flags','app_config','roles','user_roles','invite_codes','owner_settings','templates') then
    raise exception 'not a backed-up table: %', p_table;
  end if;
  execute format('select coalesce(jsonb_agg(row_to_json(t)), ''[]''::jsonb) from %I t', p_table) into out;
  perform owner_log('backup', p_table, jsonb_build_object('rows', jsonb_array_length(out)));
  return out;
end $function$


CREATE OR REPLACE FUNCTION public.owner_block_ip(p_session uuid, p_ip text, p_reason text DEFAULT NULL::text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare n int;
begin
  perform owner_guard(p_session, true);
  insert into blocked_ips(ip, reason, by) values (p_ip, p_reason, auth.uid()) on conflict (ip) do update set reason = excluded.reason;
  delete from auth.sessions where ip = p_ip::inet;
  get diagnostics n = row_count;
  perform owner_log('block_ip', p_ip, jsonb_build_object('sessions_killed', n, 'reason', p_reason));
  return n;
end $function$


CREATE OR REPLACE FUNCTION public.owner_blocked_ips(p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t) order by t.at desc) from (select ip, reason, at from blocked_ips) t), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_broadcast_all(p_session uuid, p_body text, p_kind text DEFAULT 'notice'::text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare n int;
begin
  perform owner_guard(p_session, true);
  insert into notices(user_id, body, kind) select id, p_body, coalesce(nullif(trim(p_kind), ''), 'notice') from profiles;
  get diagnostics n = row_count;
  perform owner_log('broadcast_all', null, jsonb_build_object('people', n));
  return n;
end $function$


CREATE OR REPLACE FUNCTION public.owner_bulk(p_session uuid, p_action text, p_ids uuid[], p_value text DEFAULT NULL::text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare n int := 0;
begin
  perform owner_guard(p_session, true);
  if p_action = 'ban' then
    update profiles set banned = true, ban_reason = coalesce(p_value, 'bulk action'), banned_at = now() where id = any(p_ids);
    get diagnostics n = row_count;
  elsif p_action = 'unban' then
    update profiles set banned = false, ban_reason = null, banned_at = null where id = any(p_ids);
    get diagnostics n = row_count;
  elsif p_action = 'notify' then
    insert into notices(user_id, body, kind) select unnest(p_ids), coalesce(p_value, ''), 'notice';
    get diagnostics n = row_count;
  elsif p_action = 'role' then
    insert into user_roles(user_id, role, granted_by) select unnest(p_ids), p_value, auth.uid()
      on conflict (user_id, role) do nothing;
    get diagnostics n = row_count;
  elsif p_action = 'verify' then
    insert into user_roles(user_id, role, granted_by) select unnest(p_ids), 'verified', auth.uid()
      on conflict (user_id, role) do nothing;
    get diagnostics n = row_count;
  elsif p_action = 'delete' then
    delete from profiles where id = any(p_ids);
    get diagnostics n = row_count;
  else
    raise exception 'unknown bulk action: %', p_action;
  end if;
  perform owner_log('bulk_' || p_action, null, jsonb_build_object('n', n, 'ids', array_length(p_ids, 1)));
  return n;
end $function$


CREATE OR REPLACE FUNCTION public.owner_cancel_scheduled(p_session uuid, p_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  delete from scheduled_shouts where id = p_id;
  perform owner_log('cancel_scheduled', p_id::text);
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_clear_chat(p_session uuid, p_a uuid, p_b uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare n int;
begin
  perform owner_guard(p_session, true);
  delete from messages where (sender = p_a and recipient = p_b) or (sender = p_b and recipient = p_a);
  get diagnostics n = row_count;
  perform owner_log('clear_chat', p_a::text, jsonb_build_object('peer', p_b, 'deleted', n));
  return n;
end $function$


CREATE OR REPLACE FUNCTION public.owner_clear_errors(p_session uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare n int;
begin
  perform owner_guard(p_session, true);
  delete from error_log where at < now();
  get diagnostics n = row_count;
  perform owner_log('clear_errors', null, jsonb_build_object('n', n));
  return n;
end $function$


CREATE OR REPLACE FUNCTION public.owner_comment_delete(p_session uuid, p_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session, true);
  delete from comments where id = p_id;
  perform owner_log('comment_delete', p_id::text);
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_comment_hide(p_session uuid, p_id uuid, p_on boolean DEFAULT true)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  update comments set hidden = p_on where id = p_id;
  perform owner_log(case when p_on then 'comment_hide' else 'comment_show' end, p_id::text);
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_comments(p_session uuid, p_video uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 60)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t) order by t.at desc) from (
    select c.id, c.body, c.hidden, c.created_at as at, c.video_id, p.username, v.caption
      from comments c left join profiles p on p.id = c.user_id left join videos v on v.id = c.video_id
     where p_video is null or c.video_id = p_video
     order by c.created_at desc limit least(coalesce(p_limit, 60), 300)) t), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_comments_off(p_session uuid, p_user uuid, p_days integer DEFAULT 7, p_reason text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  insert into comments_off(user_id, until, reason)
    values (p_user, case when coalesce(p_days, 7) > 0 then now() + (p_days || ' days')::interval else null end, p_reason)
    on conflict (user_id) do update set until = excluded.until, reason = excluded.reason;
  perform owner_log('comments_off', p_user::text, jsonb_build_object('days', p_days, 'reason', p_reason));
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_csv(p_session uuid, p_table text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare out text;
begin
  perform owner_guard(p_session, true);
  if p_table not in ('profiles','messages','group_messages','videos','stories','groups','comments','reports','strikes','user_roles','invite_codes','owner_audit','notices') then
    raise exception 'not an exportable table: %', p_table;
  end if;
  execute format('select coalesce(string_agg(row_to_json(t)::text, E''\n''), '''') from (select * from %I limit 5000) t', p_table) into out;
  perform owner_log('csv', p_table);
  return out;
end $function$


CREATE OR REPLACE FUNCTION public.owner_db_stats(p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t) order by t.bytes desc) from (
    select relname as table, n_live_tup as rows, n_dead_tup as dead,
           pg_total_relation_size(relid) as bytes, last_vacuum, last_autovacuum
      from pg_stat_user_tables order by pg_total_relation_size(relid) desc limit 25) t), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_delete_message(p_session uuid, p_message uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session, true);
  delete from messages where id = p_message;
  delete from group_messages where id = p_message;
  perform owner_log('delete_message', p_message::text);
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_delete_user(p_session uuid, p_user uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session, true);
  delete from messages where sender = p_user or recipient = p_user;
  delete from group_messages where sender = p_user;
  delete from group_members where user_id = p_user;
  delete from stories where owner = p_user;
  delete from videos where owner = p_user;
  delete from friendships where requester = p_user or addressee = p_user;
  delete from user_roles where user_id = p_user;
  delete from notices where user_id = p_user;
  delete from strikes where user_id = p_user;
  delete from chat_prefs where user_id = p_user or peer = p_user;
  delete from presence where user_id = p_user;
  delete from owner_sessions where user_id = p_user;
  delete from profiles where id = p_user;
  delete from auth.users where id = p_user;
  perform owner_log('delete_user', p_user::text);
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_devices(p_session uuid, p_user uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 60)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.at desc) from (
      select s.id, s.user_id, p.username, s.created_at as at, s.refreshed_at, s.user_agent, s.ip
        from auth.sessions s left join profiles p on p.id = s.user_id
       where p_user is null or s.user_id = p_user
       order by s.created_at desc limit least(coalesce(p_limit, 60), 300)
    ) t
  ), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_dup_handles(p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t)) from (
    select lower(username) as handle, count(*) as n from profiles where username is not null
     group by lower(username) having count(*) > 1) t), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_elevate(p_pass text, p_device text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare h text; sid uuid; exp timestamptz;
begin
  if not owner_ok() then raise exception 'owner only' using errcode = '42501'; end if;
  select pass_hash into h from owner_secret where id = 1;
  if h is null then raise exception 'no owner passphrase is set' using errcode = '42501'; end if;
  if crypt(coalesce(p_pass, ''), h) <> h then
    perform owner_log('elevate_failed', null, jsonb_build_object('device', p_device));
    raise exception 'wrong passphrase' using errcode = '42501';
  end if;
  exp := now() + interval '30 minutes';
  insert into owner_sessions(user_id, expires_at, device) values (auth.uid(), exp, p_device) returning id into sid;
  perform owner_log('elevate', sid::text, jsonb_build_object('device', p_device));
  return jsonb_build_object('session', sid, 'expires_at', exp);
end $function$


CREATE OR REPLACE FUNCTION public.owner_errors(p_session uuid, p_limit integer DEFAULT 60)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.at desc) from (
      select e.id, e.at, e.where_at, e.message, e.detail, e.platform, p.username
        from error_log e left join profiles p on p.id = e.user_id
       order by e.at desc limit least(coalesce(p_limit, 60), 300)
    ) t
  ), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_export(p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session, true);
  perform owner_log('export', null);
  return jsonb_build_object(
    'at', now(),
    'stats', (select jsonb_build_object('profiles', (select count(*) from profiles), 'messages', (select count(*) from messages),
                                        'groups', (select count(*) from groups), 'videos', (select count(*) from videos),
                                        'stories', (select count(*) from stories), 'calls', (select count(*) from calls))),
    'flags', (select coalesce(jsonb_object_agg(key, enabled), '{}'::jsonb) from feature_flags),
    'platforms', (select coalesce(jsonb_agg(row_to_json(a)), '[]'::jsonb) from app_config a),
    'roles', (select coalesce(jsonb_agg(row_to_json(r)), '[]'::jsonb) from roles r),
    'grants', (select coalesce(jsonb_agg(row_to_json(u)), '[]'::jsonb) from user_roles u),
    'invites', (select coalesce(jsonb_agg(row_to_json(i)), '[]'::jsonb) from invite_codes i),
    'audit', (select coalesce(jsonb_agg(row_to_json(a) order by a.at desc), '[]'::jsonb) from (select * from owner_audit order by at desc limit 500) a)
  );
end $function$


CREATE OR REPLACE FUNCTION public.owner_export_chat(p_session uuid, p_a uuid, p_b uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session, true);
  perform owner_log('export_chat', p_a::text, jsonb_build_object('peer', p_b));
  return jsonb_build_object('a', p_a, 'b', p_b, 'messages', coalesce((
    select jsonb_agg(jsonb_build_object('id', m.id, 'from', m.sender, 'at', m.created_at, 'body', m.body,
                                        'attachment', m.attachment_type, 'seen', m.seen_at)
                     order by m.created_at)
      from messages m
     where (m.sender = p_a and m.recipient = p_b) or (m.sender = p_b and m.recipient = p_a)), '[]'::jsonb));
end $function$


CREATE OR REPLACE FUNCTION public.owner_failures(p_session uuid, p_limit integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.at desc) from (
      select at, action, target, detail from owner_audit
       where action in ('elevate_failed', 'ban', 'unban', 'lockdown')
       order by at desc limit least(coalesce(p_limit, 20), 100)
    ) t
  ), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_find_messages(p_session uuid, p_query text DEFAULT NULL::text, p_user uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 40)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.at desc) from (
      select m.id, m.body, m.created_at as at, 'direct' as kind, u.username as sender,
             (select username from profiles where id = m.recipient) as target
        from messages m left join profiles u on u.id = m.sender
       where (p_user is null or m.sender = p_user or m.recipient = p_user)
         and (p_query is null or p_query = '' or m.body ilike '%' || p_query || '%')
       order by m.created_at desc
       limit least(coalesce(p_limit, 40), 100)
    ) t
  ), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_flags(p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(f) order by f.key) from feature_flags f), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_grant_role(p_session uuid, p_user uuid, p_role text, p_days integer DEFAULT NULL::integer)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session, true);
  if not exists (select 1 from roles where key = p_role) then raise exception 'no such role: %', p_role; end if;
  insert into user_roles(user_id, role, granted_by, expires_at)
    values (p_user, p_role, auth.uid(),
            case when coalesce(p_days, 0) > 0 then now() + (p_days || ' days')::interval else null end)
    on conflict (user_id, role) do update set granted_by = auth.uid(), granted_at = now(),
      expires_at = case when coalesce(p_days, 0) > 0 then now() + (p_days || ' days')::interval else null end;
  perform owner_log('grant_role', p_user::text, jsonb_build_object('role', p_role, 'days', p_days));
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_group_archive(p_session uuid, p_id uuid, p_on boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  update groups set archived = p_on where id = p_id;
  perform owner_log(case when p_on then 'group_archive' else 'group_unarchive' end, p_id::text);
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_group_kick(p_session uuid, p_id uuid, p_user uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  delete from group_members where group_id = p_id and user_id = p_user;
  perform owner_log('group_kick', p_id::text, jsonb_build_object('user', p_user));
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_group_lock(p_session uuid, p_id uuid, p_on boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  update groups set locked = p_on where id = p_id;
  perform owner_log(case when p_on then 'group_lock' else 'group_unlock' end, p_id::text);
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_group_remove(p_session uuid, p_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session, true);
  delete from group_messages where group_id = p_id;
  delete from group_members where group_id = p_id;
  delete from groups where id = p_id;
  perform owner_log('group_remove', p_id::text);
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_group_rename(p_session uuid, p_id uuid, p_name text, p_emoji text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  update groups set name = coalesce(nullif(trim(p_name), ''), name), emoji = coalesce(p_emoji, emoji) where id = p_id;
  perform owner_log('group_rename', p_id::text, jsonb_build_object('name', p_name));
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_group_transfer(p_session uuid, p_id uuid, p_user uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session, true);
  insert into group_members(group_id, user_id) values (p_id, p_user) on conflict do nothing;
  update groups set created_by = p_user where id = p_id;
  perform owner_log('group_transfer', p_id::text, jsonb_build_object('to', p_user));
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_groups(p_session uuid, p_limit integer DEFAULT 60)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.at desc) from (
      select g.id, g.name, g.emoji, g.created_at as at, g.locked, g.archived,
             (select username from profiles where id = g.created_by) as created_by,
             (select count(*) from group_members m where m.group_id = g.id) as members,
             (select count(*) from group_messages gm where gm.group_id = g.id) as messages
        from groups g
       order by g.created_at desc
       limit least(coalesce(p_limit, 60), 200)
    ) t
  ), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_growth(p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare out jsonb;
begin
  perform owner_guard(p_session);
  select jsonb_build_object(
    'signups', coalesce((select jsonb_agg(jsonb_build_object('day', d::date, 'n', c) order by d)
                         from (select generate_series(now() - interval '13 days', now(), interval '1 day') d) days
                         left join lateral (select count(*) c from profiles p
                                            where p.created_at >= days.d and p.created_at < days.d + interval '1 day') x on true), '[]'::jsonb),
    'messages', coalesce((select jsonb_agg(jsonb_build_object('day', d::date, 'n', c) order by d)
                         from (select generate_series(now() - interval '6 days', now(), interval '1 day') d) days
                         left join lateral (select count(*) c from messages m
                                            where m.created_at >= days.d and m.created_at < days.d + interval '1 day') x on true), '[]'::jsonb),
    'active_24h', (select count(distinct sender) from messages where created_at > now() - interval '24 hours'),
    'active_7d', (select count(distinct sender) from messages where created_at > now() - interval '7 days'),
    'invites_used', (select coalesce(sum(uses), 0) from invite_codes),
    'badges', (select count(*) from profiles where badge is not null)
  ) into out;
  return out;
end $function$


CREATE OR REPLACE FUNCTION public.owner_guard(p_session uuid, p_destructive boolean DEFAULT false)
 RETURNS owner_sessions
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare s owner_sessions;
begin
  if not owner_ok() then raise exception 'owner only' using errcode = '42501'; end if;
  select * into s from owner_sessions where id = p_session;
  if s.id is null then raise exception 'open the panel first' using errcode = '42501'; end if;
  if s.user_id <> auth.uid() then raise exception 'that session is not yours' using errcode = '42501'; end if;
  if s.revoked then raise exception 'that session was locked' using errcode = '42501'; end if;
  if s.expires_at < now() then raise exception 'that session expired' using errcode = '42501'; end if;
  if p_destructive and s.created_at < now() - interval '5 minutes' then
    raise exception 'enter the passphrase again for this one' using errcode = '42501';
  end if;
  return s;
end $function$


CREATE OR REPLACE FUNCTION public.owner_health(p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return jsonb_build_object(
    'db_bytes', pg_database_size(current_database()),
    'accounts', (select count(*) from auth.users),
    'profiles', (select count(*) from profiles),
    'messages', (select count(*) from messages),
    'group_messages', (select count(*) from group_messages),
    'videos', (select count(*) from videos),
    'stories', (select count(*) from stories),
    'newest_message', (select max(created_at) from messages),
    'oldest_message', (select min(created_at) from messages),
    'live_sessions', (select count(*) from owner_sessions where not revoked and expires_at > now()),
    'failed_unlocks_24h', (select count(*) from owner_audit where action = 'elevate_failed' and at > now() - interval '24 hours'),
    'words', (select count(*) from blocked_words),
    'invites_open', (select count(*) from invite_codes where not revoked and (expires_at is null or expires_at > now()) and uses < max_uses)
  );
end $function$


CREATE OR REPLACE FUNCTION public.owner_invite_batch(p_session uuid, p_n integer DEFAULT 5, p_uses integer DEFAULT 1, p_days integer DEFAULT 30, p_label text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare i int; code text; out jsonb := '[]'::jsonb; lbl text := coalesce(nullif(trim(p_label), ''), 'batch');
begin
  perform owner_guard(p_session, true);
  for i in 1..least(greatest(coalesce(p_n, 5), 1), 50) loop
    code := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
    insert into invite_codes(code, max_uses, expires_at, created_by, batch)
      values (code, greatest(coalesce(p_uses, 1), 1),
              case when coalesce(p_days, 30) > 0 then now() + (p_days || ' days')::interval else null end,
              auth.uid(), lbl);
    out := out || to_jsonb(code);
  end loop;
  perform owner_log('invite_batch', lbl, jsonb_build_object('codes', out));
  return out;
end $function$


CREATE OR REPLACE FUNCTION public.owner_invites(p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.at desc) from (
      select code, max_uses, uses, expires_at, created_at as at, revoked,
             (expires_at is not null and expires_at < now()) as expired
        from invite_codes order by created_at desc limit 100
    ) t
  ), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_lock(p_session uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  update owner_sessions set revoked = true where id = p_session;
  perform owner_log('lock', p_session::text);
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_lockdown(p_session uuid, p_on boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare k text;
begin
  perform owner_guard(p_session, true);
  foreach k in array array['signups_open', 'video_upload', 'stories', 'group_calls', 'voice_memos', 'stickers', 'effects'] loop
    insert into feature_flags(key, enabled, note, updated_at)
      values (k, not p_on, case when p_on then 'off during lockdown' else 'restored after lockdown' end, now())
      on conflict (key) do update set enabled = not p_on, note = excluded.note, updated_at = now();
  end loop;
  insert into app_config(platform, maintenance, message, updated_at)
    values ('web', p_on, case when p_on then 'Hush is paused for a few minutes.' else null end, now())
    on conflict (platform) do update set maintenance = p_on,
      message = case when p_on then 'Hush is paused for a few minutes.' else null end, updated_at = now();
  update app_config set maintenance = p_on where platform in ('ios', 'android');
  perform owner_log(case when p_on then 'lockdown' else 'lockdown_off' end, null);
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_log(p_action text, p_target text DEFAULT NULL::text, p_detail jsonb DEFAULT NULL::jsonb)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  insert into owner_audit(actor, action, target, detail) values (auth.uid(), p_action, p_target, p_detail);
$function$


CREATE OR REPLACE FUNCTION public.owner_lurkers(p_session uuid, p_limit integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t) order by t.created_at desc) from (
    select p.id, p.username, p.created_at from profiles p
     where not exists (select 1 from messages m where m.sender = p.id)
     order by p.created_at desc limit least(coalesce(p_limit, 20), 100)) t), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_make_invite(p_session uuid, p_max_uses integer DEFAULT 1, p_days integer DEFAULT 7)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare code text;
begin
  perform owner_guard(p_session);
  code := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
  insert into invite_codes(code, max_uses, expires_at, created_by)
    values (code, greatest(coalesce(p_max_uses, 1), 1),
            case when coalesce(p_days, 7) > 0 then now() + (p_days || ' days')::interval else null end,
            auth.uid());
  perform owner_log('invite_make', code, jsonb_build_object('uses', p_max_uses, 'days', p_days));
  return jsonb_build_object('code', code);
end $function$


CREATE OR REPLACE FUNCTION public.owner_mute(p_session uuid, p_user uuid, p_peer uuid, p_hours integer DEFAULT 24)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  insert into chat_prefs(user_id, peer, muted_until, updated_at)
    values (p_user, p_peer, now() + (greatest(coalesce(p_hours, 24), 1) || ' hours')::interval, now())
    on conflict (user_id, peer) do update set muted_until = excluded.muted_until, updated_at = now();
  perform owner_log('mute', p_user::text, jsonb_build_object('peer', p_peer, 'hours', p_hours));
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_note_add(p_session uuid, p_user uuid, p_body text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare nid uuid;
begin
  perform owner_guard(p_session);
  insert into user_notes(user_id, body, by) values (p_user, p_body, auth.uid()) returning id into nid;
  perform owner_log('note_add', p_user::text);
  return nid;
end $function$


CREATE OR REPLACE FUNCTION public.owner_note_del(p_session uuid, p_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  delete from user_notes where id = p_id;
  perform owner_log('note_del', p_id::text);
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_notes(p_session uuid, p_user uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t) order by t.at desc) from (
    select id, body, at from user_notes where user_id = p_user limit 100) t), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_notices(p_session uuid, p_limit integer DEFAULT 40)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.at desc) from (
      select n.id, n.body, n.kind, n.created_at as at, n.seen_at, p.username
        from notices n left join profiles p on p.id = n.user_id
       order by n.created_at desc limit least(coalesce(p_limit, 40), 200)
    ) t
  ), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_notify(p_session uuid, p_user uuid, p_body text, p_kind text DEFAULT 'notice'::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare nid uuid;
begin
  perform owner_guard(p_session);
  if coalesce(trim(p_body), '') = '' then raise exception 'nothing to send'; end if;
  insert into notices(user_id, body, kind) values (p_user, p_body, coalesce(nullif(trim(p_kind), ''), 'notice')) returning id into nid;
  perform owner_log('notify', p_user::text, jsonb_build_object('body', left(p_body, 80)));
  return nid;
end $function$


CREATE OR REPLACE FUNCTION public.owner_ok()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  select exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'owner');
$function$


CREATE OR REPLACE FUNCTION public.owner_pin_message(p_session uuid, p_message uuid, p_on boolean DEFAULT true)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare m messages;
begin
  perform owner_guard(p_session);
  select * into m from messages where id = p_message;
  if m.id is null then raise exception 'no such message'; end if;
  if p_on then
    insert into message_marks(message_id, user_id, kind) values (p_message, m.sender, 'pin') on conflict do nothing;
    insert into message_marks(message_id, user_id, kind) values (p_message, m.recipient, 'pin') on conflict do nothing;
  else
    delete from message_marks where message_id = p_message and kind = 'pin';
  end if;
  perform owner_log(case when p_on then 'pin_message' else 'unpin_message' end, p_message::text);
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_ping(p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare t0 timestamptz := clock_timestamp(); t1 timestamptz; t2 timestamptz; objs int;
begin
  perform owner_guard(p_session);
  perform 1;
  t1 := clock_timestamp();
  select count(*) into objs from storage.objects;
  t2 := clock_timestamp();
  return jsonb_build_object(
    'db_ms', round((extract(epoch from t1 - t0) * 1000)::numeric, 2),
    'storage_ms', round((extract(epoch from t2 - t1) * 1000)::numeric, 2),
    'storage_objects', objs,
    'at', now()
  );
end $function$


CREATE OR REPLACE FUNCTION public.owner_query(p_session uuid, p_sql text, p_limit integer DEFAULT 200)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare out jsonb; t0 timestamptz := clock_timestamp();
begin
  perform owner_guard(p_session, true);
  if p_sql !~* '^\s*(select|with)\s' then raise exception 'only select or with'; end if;
  if p_sql ~* '\m(insert|update|delete|drop|alter|create|grant|truncate|copy|vacuum|reindex)\M' then
    raise exception 'that statement changes something; this box only reads';
  end if;
  perform set_config('statement_timeout', '4000', true);
  execute 'select coalesce(jsonb_agg(row_to_json(t)), ''[]''::jsonb) from (' || p_sql || ' limit ' || least(greatest(coalesce(p_limit, 200), 1), 500) || ') t' into out;
  perform owner_log('query', null, jsonb_build_object('sql', left(p_sql, 200),
                    'ms', round((extract(epoch from clock_timestamp() - t0) * 1000)::numeric, 1)));
  return out;
end $function$


CREATE OR REPLACE FUNCTION public.owner_rates(p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t)) from (
    select r.user_id, p.username, r.per_minute, r.updated_at from rate_limits r left join profiles p on p.id = r.user_id) t), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_remove_word(p_session uuid, p_word text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  delete from blocked_words where word = lower(trim(p_word));
  perform owner_log('word_remove', lower(trim(p_word)));
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_report_resolve(p_session uuid, p_id uuid, p_action text DEFAULT 'dismissed'::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare vid uuid;
begin
  perform owner_guard(p_session, true);
  select video_id into vid from reports where id = p_id;
  if p_action = 'removed' and vid is not null then
    delete from videos where id = vid;
  end if;
  delete from reports where id = p_id;
  perform owner_log('report_' || p_action, p_id::text, jsonb_build_object('video', vid));
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_reports(p_session uuid, p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.at desc) from (
      select r.id, r.reason, r.created_at as at, r.video_id,
             pr.username as reporter, pv.username as video_owner,
             v.caption, v.video_url, v.poster_url
        from reports r
        left join profiles pr on pr.id = r.reporter
        left join videos v on v.id = r.video_id
        left join profiles pv on pv.id = v.owner
       order by r.created_at desc
       limit least(coalesce(p_limit, 50), 200)
    ) t
  ), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_reset_avatar(p_session uuid, p_user uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  update profiles set avatar_url = null, avatar_emoji = null, banner_url = null where id = p_user;
  perform owner_log('reset_avatar', p_user::text);
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_reset_config(p_session uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session, true);
  update app_config set maintenance = false, message = null, updated_at = now();
  perform owner_log('reset_config', null);
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_reset_pass(p_session uuid, p_user uuid)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare tmp text;
begin
  perform owner_guard(p_session, true);
  tmp := substr(replace(gen_random_uuid()::text, '-', ''), 1, 12);
  update auth.users set encrypted_password = crypt(tmp, gen_salt('bf')), updated_at = now() where id = p_user;
  delete from auth.sessions where user_id = p_user;
  perform owner_log('reset_pass', p_user::text);
  return tmp;
end $function$


CREATE OR REPLACE FUNCTION public.owner_restore(p_session uuid, p_table text, p_rows jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare n int := 0; r jsonb;
begin
  perform owner_guard(p_session, true);
  if p_table = 'feature_flags' then
    for r in select * from jsonb_array_elements(p_rows) loop
      insert into feature_flags(key, enabled, note, updated_at)
        values (r->>'key', (r->>'enabled')::boolean, r->>'note', now())
        on conflict (key) do update set enabled = excluded.enabled, note = excluded.note, updated_at = now();
      n := n + 1;
    end loop;
  elsif p_table = 'app_config' then
    for r in select * from jsonb_array_elements(p_rows) loop
      insert into app_config(platform, min_version, latest_version, maintenance, message, updated_at)
        values (r->>'platform', r->>'min_version', r->>'latest_version', coalesce((r->>'maintenance')::boolean, false), r->>'message', now())
        on conflict (platform) do update set min_version = excluded.min_version, latest_version = excluded.latest_version,
          maintenance = excluded.maintenance, message = excluded.message, updated_at = now();
      n := n + 1;
    end loop;
  elsif p_table = 'owner_settings' then
    for r in select * from jsonb_array_elements(p_rows) loop
      insert into owner_settings(key, value, updated_at) values (r->>'key', r->>'value', now())
        on conflict (key) do update set value = excluded.value, updated_at = now();
      n := n + 1;
    end loop;
  else
    raise exception 'restore is only wired for feature_flags, app_config and owner_settings';
  end if;
  perform owner_log('restore', p_table, jsonb_build_object('rows', n));
  return n;
end $function$


CREATE OR REPLACE FUNCTION public.owner_revoke_all_roles(p_session uuid, p_user uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare n int;
begin
  perform owner_guard(p_session, true);
  delete from user_roles where user_id = p_user;
  get diagnostics n = row_count;
  perform owner_log('revoke_all_roles', p_user::text, jsonb_build_object('n', n));
  return n;
end $function$


CREATE OR REPLACE FUNCTION public.owner_revoke_invite(p_session uuid, p_code text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  update invite_codes set revoked = true where code = p_code;
  perform owner_log('invite_revoke', p_code);
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_revoke_role(p_session uuid, p_user uuid, p_role text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session, true);
  delete from user_roles where user_id = p_user and role = p_role;
  perform owner_log('revoke_role', p_user::text, jsonb_build_object('role', p_role));
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_role_holders(p_session uuid, p_role text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.at desc) from (
      select p.id, p.username, p.display_name, ur.granted_at as at, ur.expires_at
        from user_roles ur join profiles p on p.id = ur.user_id
       where ur.role = p_role and (ur.expires_at is null or ur.expires_at > now())
       limit 200
    ) t
  ), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_roles(p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.grp, t.rank desc, t.label) from (
      select r.key, r.label, r.emoji, r.grp, r.color, r.rank, r.note, r.can_moderate, r.staff,
             (select count(*) from user_roles ur where ur.role = r.key
               and (ur.expires_at is null or ur.expires_at > now())) as holders
        from roles r
    ) t
  ), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_rotate_invites(p_session uuid, p_n integer DEFAULT 3)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare i int; code text; out jsonb := '[]'::jsonb;
begin
  perform owner_guard(p_session, true);
  update invite_codes set revoked = true where not revoked;
  for i in 1..greatest(coalesce(p_n, 3), 1) loop
    code := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
    insert into invite_codes(code, max_uses, expires_at, created_by) values (code, 1, now() + interval '30 days', auth.uid());
    out := out || to_jsonb(code);
  end loop;
  perform owner_log('rotate_invites', null, jsonb_build_object('codes', out));
  return out;
end $function$


CREATE OR REPLACE FUNCTION public.owner_sched_msg(p_session uuid, p_user uuid, p_body text, p_at timestamp with time zone)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare nid uuid;
begin
  perform owner_guard(p_session);
  insert into scheduled_messages(user_id, body, at) values (p_user, p_body, p_at) returning id into nid;
  perform owner_log('sched_msg', nid::text, jsonb_build_object('user', p_user, 'at', p_at));
  return nid;
end $function$


CREATE OR REPLACE FUNCTION public.owner_sched_msg_cancel(p_session uuid, p_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  delete from scheduled_messages where id = p_id;
  perform owner_log('sched_msg_cancel', p_id::text);
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_sched_msgs(p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t) order by t.at) from (
    select s.id, s.body, s.at, s.done, p.username from scheduled_messages s left join profiles p on p.id = s.user_id
     order by s.at limit 100) t), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_schedule_shout(p_session uuid, p_at timestamp with time zone, p_body text, p_kind text DEFAULT 'notice'::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare sid uuid;
begin
  perform owner_guard(p_session);
  insert into scheduled_shouts(body, kind, at) values (p_body, coalesce(nullif(trim(p_kind), ''), 'notice'), p_at) returning id into sid;
  perform owner_log('schedule_shout', sid::text, jsonb_build_object('at', p_at));
  return sid;
end $function$


CREATE OR REPLACE FUNCTION public.owner_scheduled(p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t) order by t.at) from (
    select id, body, kind, at, done from scheduled_shouts order by at limit 100) t), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_session_state(p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare s owner_sessions;
begin
  s := owner_guard(p_session);
  return jsonb_build_object('session', s.id, 'expires_at', s.expires_at, 'fresh', s.created_at > now() - interval '5 minutes');
end $function$


CREATE OR REPLACE FUNCTION public.owner_set_app_config(p_session uuid, p_platform text, p_min text DEFAULT NULL::text, p_latest text DEFAULT NULL::text, p_maintenance boolean DEFAULT false, p_message text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  insert into app_config(platform, min_version, latest_version, maintenance, message, updated_at)
    values (p_platform, p_min, p_latest, coalesce(p_maintenance, false), p_message, now())
    on conflict (platform) do update set min_version = excluded.min_version, latest_version = excluded.latest_version,
      maintenance = excluded.maintenance, message = excluded.message, updated_at = now();
  perform owner_log('set_app_config', p_platform, jsonb_build_object('min', p_min, 'latest', p_latest, 'maintenance', p_maintenance));
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_set_badge(p_session uuid, p_user uuid, p_badge text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  update profiles set badge = nullif(trim(coalesce(p_badge, '')), '') where id = p_user;
  perform owner_log('set_badge', p_user::text, jsonb_build_object('badge', p_badge));
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_set_ban(p_session uuid, p_user uuid, p_banned boolean, p_reason text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session, true);
  update profiles
     set banned = p_banned,
         ban_reason = case when p_banned then p_reason else null end,
         banned_at = case when p_banned then now() else null end
   where id = p_user;
  perform owner_log(case when p_banned then 'ban' else 'unban' end, p_user::text,
                    jsonb_build_object('reason', p_reason));
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_set_featured(vid uuid, on_ boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_owner(auth.uid()) then
    raise exception 'owner only';
  end if;
  update public.videos set featured = on_ where id = vid;
end $function$


CREATE OR REPLACE FUNCTION public.owner_set_flag(p_session uuid, p_key text, p_enabled boolean, p_note text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  insert into feature_flags(key, enabled, note, updated_at) values (p_key, p_enabled, p_note, now())
    on conflict (key) do update set enabled = excluded.enabled, note = coalesce(excluded.note, feature_flags.note), updated_at = now();
  perform owner_log('set_flag', p_key, jsonb_build_object('enabled', p_enabled));
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_set_profile(p_session uuid, p_user uuid, p_username text DEFAULT NULL::text, p_display text DEFAULT NULL::text, p_bio text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session, true);
  if p_username is not null and trim(p_username) <> '' then
    if exists (select 1 from profiles where lower(username) = lower(trim(p_username)) and id <> p_user) then
      raise exception 'that username is taken';
    end if;
    update profiles set username = lower(trim(p_username)) where id = p_user;
  end if;
  if p_display is not null then update profiles set display_name = nullif(trim(p_display), '') where id = p_user; end if;
  if p_bio is not null then update profiles set bio = nullif(trim(p_bio), '') where id = p_user; end if;
  perform owner_log('set_profile', p_user::text, jsonb_build_object('username', p_username, 'display', p_display));
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_set_rate(p_session uuid, p_user uuid, p_per_minute integer)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  insert into rate_limits(user_id, per_minute, updated_at) values (p_user, greatest(p_per_minute, 1), now())
    on conflict (user_id) do update set per_minute = excluded.per_minute, updated_at = now();
  perform owner_log('set_rate', p_user::text, jsonb_build_object('per_minute', p_per_minute));
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_set_role(p_session uuid, p_user uuid, p_role text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session, true);
  if p_role not in ('owner', 'tester', 'member') then raise exception 'unknown role %', p_role; end if;
  if p_user = auth.uid() and p_role <> 'owner' then raise exception 'you cannot demote yourself' using errcode = '42501'; end if;
  update profiles set role = p_role where id = p_user;
  perform owner_log('set_role', p_user::text, jsonb_build_object('role', p_role));
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_set_setting(p_session uuid, p_key text, p_value text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  insert into owner_settings(key, value, updated_at) values (p_key, p_value, now())
    on conflict (key) do update set value = excluded.value, updated_at = now();
  perform owner_log('set_setting', p_key, jsonb_build_object('value', p_value));
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_set_user_flag(p_session uuid, p_user uuid, p_key text, p_enabled boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  insert into user_flags(user_id, key, enabled, updated_at) values (p_user, p_key, p_enabled, now())
    on conflict (user_id, key) do update set enabled = excluded.enabled, updated_at = now();
  perform owner_log('set_user_flag', p_user::text, jsonb_build_object('key', p_key, 'on', p_enabled));
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_set_video(p_session uuid, p_id uuid, p_pinned boolean DEFAULT NULL::boolean, p_featured boolean DEFAULT NULL::boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  update videos set pinned = coalesce(p_pinned, pinned), featured = coalesce(p_featured, featured) where id = p_id;
  perform owner_log('set_video', p_id::text, jsonb_build_object('pinned', p_pinned, 'featured', p_featured));
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_set_word(p_session uuid, p_word text, p_severity text DEFAULT 'block'::text, p_action text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  insert into blocked_words(word, added_by, severity, auto_action)
    values (lower(trim(p_word)), auth.uid(), coalesce(p_severity, 'block'), p_action)
    on conflict (word) do update set severity = excluded.severity, auto_action = excluded.auto_action;
  perform owner_log('set_word', lower(trim(p_word)), jsonb_build_object('severity', p_severity, 'action', p_action));
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_settings(p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_object_agg(key, value) from owner_settings), '{}'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_shout(p_session uuid, p_body text, p_kind text DEFAULT 'notice'::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare nid uuid; k text;
begin
  perform owner_guard(p_session);
  if coalesce(trim(p_body), '') = '' then raise exception 'nothing to post'; end if;
  k := lower(coalesce(nullif(trim(p_kind), ''), 'notice'));
  if k not in ('notice', 'wave') then k := 'notice'; end if;
  insert into owner_shouts(kind, body, active) values (k, p_body, true) returning id into nid;
  perform owner_log('shout', nid::text, jsonb_build_object('kind', k));
  return nid;
end $function$


CREATE OR REPLACE FUNCTION public.owner_shout_off(p_session uuid, p_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  update owner_shouts set active = false where id = p_id;
  perform owner_log('shout_off', p_id::text);
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_shouts(p_session uuid, p_limit integer DEFAULT 40)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.at desc) from (
      select id, kind, body, created_at as at, active from owner_shouts
       order by created_at desc limit least(coalesce(p_limit, 40), 200)
    ) t
  ), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_signout(p_session uuid, p_user uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare n int;
begin
  perform owner_guard(p_session, true);
  delete from auth.sessions where user_id = p_user;
  update owner_sessions set revoked = true where user_id = p_user;
  get diagnostics n = row_count;
  perform owner_log('signout', p_user::text);
  return n;
end $function$


CREATE OR REPLACE FUNCTION public.owner_slow_queries(p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t) order by t.mean_ms desc) from (
    select left(regexp_replace(query, '\s+', ' ', 'g'), 120) as query, calls,
           round(mean_exec_time::numeric, 1) as mean_ms, round(total_exec_time::numeric, 0) as total_ms
      from pg_stat_statements where query not ilike '%pg_stat_statements%'
     order by mean_exec_time desc limit 10) t), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_stats(p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare out jsonb;
begin
  perform owner_guard(p_session);
  select jsonb_build_object(
    'users', (select count(*) from profiles),
    'owners', (select count(*) from profiles where role = 'owner'),
    'testers', (select count(*) from profiles where role = 'tester'),
    'banned', (select count(*) from profiles where banned),
    'new_7d', (select count(*) from profiles where created_at > now() - interval '7 days'),
    'online', (select count(*) from presence),
    'messages', (select count(*) from messages),
    'messages_24h', (select count(*) from messages where created_at > now() - interval '24 hours'),
    'groups', (select count(*) from groups),
    'stories_live', (select count(*) from stories where expires_at > now()),
    'calls_24h', (select count(*) from calls where created_at > now() - interval '24 hours'),
    'group_calls_24h', (select count(*) from group_calls where created_at > now() - interval '24 hours'),
    'reports', (select count(*) from reports),
    'videos', (select count(*) from videos),
    'friendships', (select count(*) from friendships where status = 'accepted')
  ) into out;
  return out;
end $function$


CREATE OR REPLACE FUNCTION public.owner_storage(p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return jsonb_build_object(
    'objects', (select count(*) from storage.objects),
    'bytes', coalesce((select sum((metadata->>'size')::bigint) from storage.objects), 0),
    'buckets', coalesce((select jsonb_agg(jsonb_build_object('bucket', bucket_id, 'objects', n, 'bytes', b) order by b desc)
                          from (select bucket_id, count(*) n, coalesce(sum((metadata->>'size')::bigint), 0) b
                                  from storage.objects group by bucket_id) s), '[]'::jsonb)
  );
end $function$


CREATE OR REPLACE FUNCTION public.owner_stories(p_session uuid, p_limit integer DEFAULT 60)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.at desc) from (
      select s.id, s.kind, s.caption, s.media_url, s.created_at as at, s.expires_at,
             p.username, p.display_name,
             (select count(*) from story_views v where v.story_id = s.id) as views
        from stories s left join profiles p on p.id = s.owner
       order by s.created_at desc
       limit least(coalesce(p_limit, 60), 200)
    ) t
  ), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_story_remove(p_session uuid, p_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session, true);
  delete from stories where id = p_id;
  perform owner_log('story_remove', p_id::text);
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_strike_clear(p_session uuid, p_user uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare n int;
begin
  perform owner_guard(p_session, true);
  delete from strikes where user_id = p_user;
  get diagnostics n = row_count;
  perform owner_log('strike_clear', p_user::text, jsonb_build_object('n', n));
  return n;
end $function$


CREATE OR REPLACE FUNCTION public.owner_strikes(p_session uuid, p_user uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t) order by t.at desc) from (
    select s.id, s.reason, s.at, p.username as by_name from strikes s left join profiles p on p.id = s.by
     where s.user_id = p_user limit 100) t), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_template_add(p_session uuid, p_label text, p_body text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare nid uuid;
begin
  perform owner_guard(p_session);
  insert into templates(label, body) values (p_label, p_body) returning id into nid;
  perform owner_log('template_add', nid::text, jsonb_build_object('label', p_label));
  return nid;
end $function$


CREATE OR REPLACE FUNCTION public.owner_template_del(p_session uuid, p_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  delete from templates where id = p_id;
  perform owner_log('template_del', p_id::text);
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_templates(p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t) order by t.label) from (select id, label, body, created_at from templates) t), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_top_users(p_session uuid, p_limit integer DEFAULT 15)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t)) from (
    select p.username, count(m.id) as sent
      from profiles p left join messages m on m.sender = p.id
     group by p.username order by sent desc limit least(coalesce(p_limit, 15), 50)) t), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_unblock_ip(p_session uuid, p_ip text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  delete from blocked_ips where ip = p_ip;
  perform owner_log('unblock_ip', p_ip);
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_user_detail(p_session uuid, p_user uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare out jsonb;
begin
  perform owner_guard(p_session);
  select jsonb_build_object(
    'id', p.id, 'username', p.username, 'display_name', p.display_name, 'role', p.role,
    'badge', p.badge, 'banned', p.banned, 'ban_reason', p.ban_reason, 'created_at', p.created_at,
    'last_seen', (select max(last_seen) from presence where user_id = p.id),
    'sent', (select count(*) from messages where sender = p.id),
    'received', (select count(*) from messages where recipient = p.id),
    'friends', (select count(*) from friendships where status = 'accepted' and (requester = p.id or addressee = p.id)),
    'stories', (select count(*) from stories where owner = p.id),
    'videos', (select count(*) from videos where owner = p.id),
    'reports_against', (select count(*) from reports r join videos v on v.id = r.video_id where v.owner = p.id),
    'groups', (select count(*) from group_members where user_id = p.id)
  ) into out from profiles p where p.id = p_user;
  return coalesce(out, '{}'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_user_flags(p_session uuid, p_user uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_object_agg(key, enabled) from user_flags where user_id = p_user), '{}'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_user_roles(p_session uuid, p_user uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return jsonb_build_object(
    'roles', coalesce((select jsonb_agg(ur.role order by ur.role) from user_roles ur
                        where ur.user_id = p_user and (ur.expires_at is null or ur.expires_at > now())), '[]'::jsonb),
    'caps', caps_for(p_user)
  );
end $function$


CREATE OR REPLACE FUNCTION public.owner_users(p_session uuid, p_query text DEFAULT NULL::text, p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.created_at desc) from (
      select p.id, p.username, p.display_name, p.role, p.banned, p.created_at, p.presence,
             (select count(*) from messages m where m.sender = p.id) as sent
      from profiles p
      where p_query is null or p_query = ''
         or p.username ilike '%' || p_query || '%'
         or p.display_name ilike '%' || p_query || '%'
      order by p.created_at desc
      limit least(coalesce(p_limit, 50), 200)
    ) t
  ), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_verify(p_session uuid, p_user uuid, p_on boolean DEFAULT true)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  if p_on then
    insert into user_roles(user_id, role, granted_by) values (p_user, 'verified', auth.uid()) on conflict do nothing;
  else
    delete from user_roles where user_id = p_user and role = 'verified';
  end if;
  perform owner_log(case when p_on then 'verify' else 'unverify' end, p_user::text);
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_video_remove(p_session uuid, p_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session, true);
  delete from videos where id = p_id;
  perform owner_log('video_remove', p_id::text);
  return true;
end $function$


CREATE OR REPLACE FUNCTION public.owner_videos(p_session uuid, p_query text DEFAULT NULL::text, p_limit integer DEFAULT 40)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.at desc) from (
      select v.id, v.caption, v.video_url, v.poster_url, v.created_at as at, v.pinned, v.featured,
             p.username,
             (select count(*) from video_likes l where l.video_id = v.id) as likes,
             (select count(*) from reports r where r.video_id = v.id) as reports
        from videos v left join profiles p on p.id = v.owner
       where p_query is null or p_query = '' or v.caption ilike '%' || p_query || '%' or p.username ilike '%' || p_query || '%'
       order by v.created_at desc
       limit least(coalesce(p_limit, 40), 100)
    ) t
  ), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_warn(p_session uuid, p_user uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare sid uuid; n int; lim int; banned boolean := false;
begin
  perform owner_guard(p_session);
  insert into strikes(user_id, reason, by) values (p_user, p_reason, auth.uid()) returning id into sid;
  insert into notices(user_id, body, kind)
    values (p_user, 'Warning from the Hush team: ' || coalesce(p_reason, 'please follow the rules.'), 'warn');
  select count(*) into n from strikes where user_id = p_user;
  select coalesce(nullif(value, '')::int, 3) into lim from owner_settings where key = 'strikes_auto_ban';
  if n >= coalesce(lim, 3) then
    update profiles set banned = true, ban_reason = 'automatic: ' || n || ' warnings', banned_at = now() where id = p_user;
    banned := true;
  end if;
  perform owner_log('warn', p_user::text, jsonb_build_object('reason', p_reason, 'strikes', n, 'banned', banned));
  return jsonb_build_object('strike', sid, 'strikes', n, 'banned', banned);
end $function$


CREATE OR REPLACE FUNCTION public.owner_word_test(p_session uuid, p_text text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(word) from blocked_words where position(word in lower(coalesce(p_text, ''))) > 0), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.owner_words(p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(w) order by w.word) from blocked_words w), '[]'::jsonb);
end $function$


CREATE OR REPLACE FUNCTION public.publish_due_shouts()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare r record;
begin
  for r in select * from scheduled_shouts where not done and at <= now() loop
    insert into owner_shouts(kind, body, active) values (r.kind, r.body, true);
    update scheduled_shouts set done = true where id = r.id;
  end loop;
end $function$


CREATE OR REPLACE FUNCTION public.roles_all()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  select coalesce(jsonb_object_agg(t.user_id, t.roles), '{}'::jsonb) from (
    select ur.user_id,
           jsonb_agg(jsonb_build_object('key', r.key, 'label', r.label, 'emoji', r.emoji, 'color', r.color)
                     order by r.rank desc, r.label) as roles
      from user_roles ur join roles r on r.key = ur.role
     where ur.expires_at is null or ur.expires_at > now()
     group by ur.user_id
  ) t;
$function$


CREATE OR REPLACE FUNCTION public.roles_catalog()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  select coalesce((select jsonb_agg(row_to_json(r) order by r.grp, r.rank desc, r.label) from roles r), '[]'::jsonb);
$function$


CREATE OR REPLACE FUNCTION public.roles_for(p_user uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  select coalesce((select jsonb_agg(jsonb_build_object('key', r.key, 'label', r.label, 'emoji', r.emoji, 'color', r.color)
                                   order by r.rank desc)
                     from user_roles ur join roles r on r.key = ur.role
                    where ur.user_id = p_user and (ur.expires_at is null or ur.expires_at > now())), '[]'::jsonb);
$function$


CREATE OR REPLACE FUNCTION public.set_recovery_code(code text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  if auth.uid() is null then raise exception 'auth required'; end if;
  if length(trim(code)) < 10 then raise exception 'code too short'; end if;
  insert into public.recovery_codes (user_id, code_hash, created_at, used_at)
  values (auth.uid(), encode(digest(upper(trim(code)), 'sha256'), 'hex'), now(), null)
  on conflict (user_id) do update
    set code_hash = excluded.code_hash, created_at = now(), used_at = null;
end $function$


CREATE OR REPLACE FUNCTION public.username_available(u text)
 RETURNS boolean
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select not exists (
    select 1 from public.profiles where lower(username) = lower(u)
  );
$function$
