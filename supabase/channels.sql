-- Channels inside a group, the Discord idea built in Hush's own shape.
--
-- A group keeps working exactly as it does today: it gets one channel called
-- general, every existing message is moved into it, and the old columns stay
-- where they are. Channels add structure on top, they do not replace anything.

create table if not exists group_channels (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references groups(id) on delete cascade,
  name text not null,
  kind text not null default 'text',        -- text | voice
  position int not null default 0,
  created_at timestamptz not null default now(),
  created_by uuid,
  unique (group_id, name)
);

alter table group_messages add column if not exists channel_id uuid references group_channels(id) on delete cascade;

-- every group gets a general channel, and every existing message lands in it
do $$
declare g record; cid uuid;
begin
  for g in select id from groups loop
    select id into cid from group_channels where group_id = g.id and name = 'general' limit 1;
    if cid is null then
      insert into group_channels(group_id, name, position) values (g.id, 'general', 0) returning id into cid;
    end if;
    update group_messages set channel_id = cid where group_id = g.id and channel_id is null;
  end loop;
end $$;

create index if not exists group_messages_channel_idx on group_messages(channel_id, created_at desc);

-- a new group gets its general channel automatically
create or replace function make_general_channel()
returns trigger language plpgsql security definer set search_path = public, extensions as $$
begin
  insert into group_channels(group_id, name, position) values (new.id, 'general', 0)
    on conflict (group_id, name) do nothing;
  return new;
end $$;

drop trigger if exists groups_make_general on groups;
create trigger groups_make_general after insert on groups for each row execute function make_general_channel();

-- a message must belong to a channel of its own group, so a client cannot post
-- into another group's channel by guessing an id
-- The fallback is the group's first channel by position, never a channel found
-- by name: both clients insert with no channel_id, and channel_rename lets the
-- name change, so a name lookup would take every insert down with it.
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
  return new;
end $$;

drop trigger if exists guard_channel_belongs_t on group_messages;
create trigger guard_channel_belongs_t before insert on group_messages for each row execute function guard_channel_belongs();

-- ---------------------------------------------------------------- reading

create or replace function group_channels_for(p_group uuid)
returns jsonb language sql stable security definer set search_path = public, extensions as $$
  select coalesce((select jsonb_agg(jsonb_build_object(
           'id', c.id, 'name', c.name, 'kind', c.kind, 'position', c.position,
           'messages', (select count(*) from group_messages m where m.channel_id = c.id))
         order by c.position, c.name)
       from group_channels c where c.group_id = p_group), '[]'::jsonb);
$$;

-- ---------------------------------------------------------------- writing

create or replace function channel_create(p_group uuid, p_name text, p_kind text default 'text')
returns uuid language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

create or replace function channel_rename(p_channel uuid, p_name text)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

-- Deleting a channel used to take its whole history with it: the foreign key on
-- group_messages.channel_id cascades. Messages are moved to the group's first
-- remaining channel first, so a delete never destroys anything anyone wrote.
create or replace function channel_delete(p_channel uuid)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
declare gid uuid; n int; keep uuid;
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
  delete from group_channels where id = p_channel;
  return true;
end $$;

-- the messages of one channel, which is what a client opens
create or replace function channel_messages(p_channel uuid, p_limit int default 80)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare gid uuid;
begin
  select group_id into gid from group_channels where id = p_channel;
  if gid is null then raise exception 'No such channel.'; end if;
  if not exists (select 1 from group_members where group_id = gid and user_id = auth.uid()) then
    raise exception 'You are not in this group.' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.at) from (
      select m.id, m.sender, m.body, m.created_at as at, m.attachment_url, m.attachment_type, m.reply_to,
             p.username, p.display_name
        from group_messages m left join profiles p on p.id = m.sender
       where m.channel_id = p_channel
       order by m.created_at desc limit least(coalesce(p_limit, 80), 300)) t), '[]'::jsonb);
end $$;

grant execute on function group_channels_for(uuid) to authenticated;
grant execute on function channel_create(uuid, text, text) to authenticated;
grant execute on function channel_rename(uuid, text) to authenticated;
grant execute on function channel_delete(uuid) to authenticated;
grant execute on function channel_messages(uuid, int) to authenticated;

-- the client needs to see new channels and new messages live
do $$
begin
  begin
    alter publication supabase_realtime add table group_channels;
  exception when others then null;
  end;
end $$;

-- ---------------------------------------------------------------- access
-- Members can read the channels of their own groups. Everything else goes
-- through the functions above, which check membership themselves.
alter table group_channels enable row level security;

drop policy if exists group_channels_read on group_channels;
create policy group_channels_read on group_channels for select to authenticated
  using (exists (select 1 from group_members m where m.group_id = group_channels.group_id and m.user_id = auth.uid()));

grant select on group_channels to authenticated;
