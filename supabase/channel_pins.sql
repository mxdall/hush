-- Pinned messages and role-locked channels, two Discord ideas built in Hush's
-- own shape.
--
-- Nothing changes for a group as it works today: no message is pinned and no
-- channel carries a restriction, so every existing group keeps behaving exactly
-- as it did before this file ran.

-- ---------------------------------------------------------------- pins

alter table group_messages add column if not exists pinned boolean not null default false;
alter table group_messages add column if not exists pinned_by uuid;
alter table group_messages add column if not exists pinned_at timestamptz;

create index if not exists group_messages_pinned_idx
  on group_messages(channel_id, pinned_at desc) where pinned;

-- Any member of the group can pin or unpin a message in it. Groups have no
-- per-group roles yet, so a stricter rule would have nobody to name.
create or replace function message_pin(p_message uuid, p_pinned boolean default true)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

create or replace function channel_pins(p_channel uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

-- ---------------------------------------------------------------- role locks

create table if not exists group_channel_perms (
  channel_id uuid not null references group_channels(id) on delete cascade,
  role text not null references roles(key) on delete cascade,
  can_read boolean not null default true,
  can_post boolean not null default true,
  primary key (channel_id, role)
);

-- A channel with no rows is open to every member of the group. Once a channel
-- names roles, only people holding one of those roles get in, and the most
-- permissive matching row decides. The owner always gets in.
create or replace function channel_allows(p_channel uuid, p_user uuid, p_cap text)
returns boolean language plpgsql stable security definer set search_path = public, extensions as $$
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
end $$;

-- ---------------------------------------------------------------- reading

-- Same function as before, with the read lock and the pin flag added.
create or replace function channel_messages(p_channel uuid, p_limit int default 80)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

-- The channel list carries the lock state so a client can draw it, rather than
-- hiding the channel and leaving someone wondering where it went.
--
-- The membership check is inside the function on purpose. Postgres grants
-- EXECUTE on a new function to PUBLIC, and granting it to authenticated as well
-- does not take the PUBLIC grant away, so an anonymous caller with the
-- publishable key could reach this function. It returned any group's channel
-- names, counts and lock state. Every other channel function checks
-- auth.uid() itself; this one only checked that the group id existed. A
-- non-member now gets an empty array, a member is unchanged.
create or replace function group_channels_for(p_group uuid)
returns jsonb language sql stable security definer set search_path = public, extensions as $$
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
$$;

-- ---------------------------------------------------------------- writing

-- Any member can set or clear a lock, matching channel_create and
-- channel_rename. There are no per-group roles to check against yet.
create or replace function channel_perm_set(p_channel uuid, p_role text, p_can_read boolean default true, p_can_post boolean default true)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

create or replace function channel_perm_clear(p_channel uuid, p_role text)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
declare gid uuid;
begin
  select group_id into gid from group_channels where id = p_channel;
  if gid is null then raise exception 'No such channel.'; end if;
  if not exists (select 1 from group_members where group_id = gid and user_id = auth.uid()) then
    raise exception 'You are not in this group.' using errcode = '42501';
  end if;
  delete from group_channel_perms where channel_id = p_channel and role = p_role;
  return true;
end $$;

create or replace function channel_perms(p_channel uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

-- The post lock rides on the trigger that already resolves the channel, so a
-- message can never be checked against a channel other than the one it lands in.
create or replace function guard_channel_belongs()
returns trigger language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

grant execute on function message_pin(uuid, boolean) to authenticated;
grant execute on function channel_pins(uuid) to authenticated;
grant execute on function channel_allows(uuid, uuid, text) to authenticated;
grant execute on function channel_perm_set(uuid, text, boolean, boolean) to authenticated;
grant execute on function channel_perm_clear(uuid, text) to authenticated;
grant execute on function channel_perms(uuid) to authenticated;
