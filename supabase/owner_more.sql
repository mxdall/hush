-- Owner panel, third pass: the deep toolbox. Everything here is a real
-- operation against the live database, guarded by owner_guard and logged.

-- ---------------------------------------------------------------- columns and tables

alter table groups add column if not exists locked boolean not null default false;
alter table groups add column if not exists archived boolean not null default false;

create table if not exists strikes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null,
  reason text,
  by uuid,
  at timestamptz not null default now()
);

create table if not exists scheduled_shouts (
  id uuid primary key default gen_random_uuid(),
  body text not null,
  kind text not null default 'notice',
  at timestamptz not null,
  done boolean not null default false,
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------- messages

create or replace function owner_pin_message(p_session uuid, p_message uuid, p_on boolean default true)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

create or replace function owner_clear_chat(p_session uuid, p_a uuid, p_b uuid)
returns int language plpgsql security definer set search_path = public, extensions as $$
declare n int;
begin
  perform owner_guard(p_session, true);
  delete from messages where (sender = p_a and recipient = p_b) or (sender = p_b and recipient = p_a);
  get diagnostics n = row_count;
  perform owner_log('clear_chat', p_a::text, jsonb_build_object('peer', p_b, 'deleted', n));
  return n;
end $$;

create or replace function owner_export_chat(p_session uuid, p_a uuid, p_b uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session, true);
  perform owner_log('export_chat', p_a::text, jsonb_build_object('peer', p_b));
  return jsonb_build_object('a', p_a, 'b', p_b, 'messages', coalesce((
    select jsonb_agg(jsonb_build_object('id', m.id, 'from', m.sender, 'at', m.created_at, 'body', m.body,
                                        'attachment', m.attachment_type, 'seen', m.seen_at)
                     order by m.created_at)
      from messages m
     where (m.sender = p_a and m.recipient = p_b) or (m.sender = p_b and m.recipient = p_a)), '[]'::jsonb));
end $$;

create or replace function owner_mute(p_session uuid, p_user uuid, p_peer uuid, p_hours int default 24)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  insert into chat_prefs(user_id, peer, muted_until, updated_at)
    values (p_user, p_peer, now() + (greatest(coalesce(p_hours, 24), 1) || ' hours')::interval, now())
    on conflict (user_id, peer) do update set muted_until = excluded.muted_until, updated_at = now();
  perform owner_log('mute', p_user::text, jsonb_build_object('peer', p_peer, 'hours', p_hours));
  return true;
end $$;

-- ---------------------------------------------------------------- users

create or replace function owner_warn(p_session uuid, p_user uuid, p_reason text)
returns uuid language plpgsql security definer set search_path = public, extensions as $$
declare sid uuid;
begin
  perform owner_guard(p_session);
  insert into strikes(user_id, reason, by) values (p_user, p_reason, auth.uid()) returning id into sid;
  insert into notices(user_id, body, kind)
    values (p_user, 'Warning from the Hush team: ' || coalesce(p_reason, 'please follow the rules.'), 'warn');
  perform owner_log('warn', p_user::text, jsonb_build_object('reason', p_reason));
  return sid;
end $$;

create or replace function owner_strikes(p_session uuid, p_user uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t) order by t.at desc) from (
    select s.id, s.reason, s.at, p.username as by_name from strikes s left join profiles p on p.id = s.by
     where s.user_id = p_user limit 100) t), '[]'::jsonb);
end $$;

create or replace function owner_strike_clear(p_session uuid, p_user uuid)
returns int language plpgsql security definer set search_path = public, extensions as $$
declare n int;
begin
  perform owner_guard(p_session, true);
  delete from strikes where user_id = p_user;
  get diagnostics n = row_count;
  perform owner_log('strike_clear', p_user::text, jsonb_build_object('n', n));
  return n;
end $$;

create or replace function owner_reset_avatar(p_session uuid, p_user uuid)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  update profiles set avatar_url = null, avatar_emoji = null, banner_url = null where id = p_user;
  perform owner_log('reset_avatar', p_user::text);
  return true;
end $$;

create or replace function owner_verify(p_session uuid, p_user uuid, p_on boolean default true)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  if p_on then
    insert into user_roles(user_id, role, granted_by) values (p_user, 'verified', auth.uid()) on conflict do nothing;
  else
    delete from user_roles where user_id = p_user and role = 'verified';
  end if;
  perform owner_log(case when p_on then 'verify' else 'unverify' end, p_user::text);
  return true;
end $$;

create or replace function owner_revoke_all_roles(p_session uuid, p_user uuid)
returns int language plpgsql security definer set search_path = public, extensions as $$
declare n int;
begin
  perform owner_guard(p_session, true);
  delete from user_roles where user_id = p_user;
  get diagnostics n = row_count;
  perform owner_log('revoke_all_roles', p_user::text, jsonb_build_object('n', n));
  return n;
end $$;

create or replace function owner_delete_user(p_session uuid, p_user uuid)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

-- ---------------------------------------------------------------- words

create or replace function owner_word_test(p_session uuid, p_text text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(word) from blocked_words where position(word in lower(coalesce(p_text, ''))) > 0), '[]'::jsonb);
end $$;

-- ---------------------------------------------------------------- groups

create or replace function owner_group_rename(p_session uuid, p_id uuid, p_name text, p_emoji text default null)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  update groups set name = coalesce(nullif(trim(p_name), ''), name), emoji = coalesce(p_emoji, emoji) where id = p_id;
  perform owner_log('group_rename', p_id::text, jsonb_build_object('name', p_name));
  return true;
end $$;

create or replace function owner_group_transfer(p_session uuid, p_id uuid, p_user uuid)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session, true);
  insert into group_members(group_id, user_id) values (p_id, p_user) on conflict do nothing;
  update groups set created_by = p_user where id = p_id;
  perform owner_log('group_transfer', p_id::text, jsonb_build_object('to', p_user));
  return true;
end $$;

create or replace function owner_group_kick(p_session uuid, p_id uuid, p_user uuid)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  delete from group_members where group_id = p_id and user_id = p_user;
  perform owner_log('group_kick', p_id::text, jsonb_build_object('user', p_user));
  return true;
end $$;

create or replace function owner_group_lock(p_session uuid, p_id uuid, p_on boolean)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  update groups set locked = p_on where id = p_id;
  perform owner_log(case when p_on then 'group_lock' else 'group_unlock' end, p_id::text);
  return true;
end $$;

create or replace function owner_group_archive(p_session uuid, p_id uuid, p_on boolean)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  update groups set archived = p_on where id = p_id;
  perform owner_log(case when p_on then 'group_archive' else 'group_unarchive' end, p_id::text);
  return true;
end $$;

-- a locked group refuses new messages, whoever sends them
create or replace function guard_group_locked()
returns trigger language plpgsql security definer set search_path = public, extensions as $$
begin
  if exists (select 1 from groups g where g.id = new.group_id and g.locked) then
    raise exception 'This group is locked.' using errcode = '42501';
  end if;
  return new;
end $$;

drop trigger if exists guard_group_locked_t on group_messages;
create trigger guard_group_locked_t before insert on group_messages for each row execute function guard_group_locked();

-- ---------------------------------------------------------------- announcements and system

create or replace function owner_broadcast_all(p_session uuid, p_body text, p_kind text default 'notice')
returns int language plpgsql security definer set search_path = public, extensions as $$
declare n int;
begin
  perform owner_guard(p_session, true);
  insert into notices(user_id, body, kind) select id, p_body, coalesce(nullif(trim(p_kind), ''), 'notice') from profiles;
  get diagnostics n = row_count;
  perform owner_log('broadcast_all', null, jsonb_build_object('people', n));
  return n;
end $$;

create or replace function owner_schedule_shout(p_session uuid, p_at timestamptz, p_body text, p_kind text default 'notice')
returns uuid language plpgsql security definer set search_path = public, extensions as $$
declare sid uuid;
begin
  perform owner_guard(p_session);
  insert into scheduled_shouts(body, kind, at) values (p_body, coalesce(nullif(trim(p_kind), ''), 'notice'), p_at) returning id into sid;
  perform owner_log('schedule_shout', sid::text, jsonb_build_object('at', p_at));
  return sid;
end $$;

create or replace function owner_scheduled(p_session uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t) order by t.at) from (
    select id, body, kind, at, done from scheduled_shouts order by at limit 100) t), '[]'::jsonb);
end $$;

create or replace function owner_cancel_scheduled(p_session uuid, p_id uuid)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  delete from scheduled_shouts where id = p_id;
  perform owner_log('cancel_scheduled', p_id::text);
  return true;
end $$;

-- publish whatever is due; every client calls app_public_state, so a scheduled
-- announcement really does go out at its time, not when the panel happens to open
create or replace function publish_due_shouts()
returns void language plpgsql security definer set search_path = public, extensions as $$
declare r record;
begin
  for r in select * from scheduled_shouts where not done and at <= now() loop
    insert into owner_shouts(kind, body, active) values (r.kind, r.body, true);
    update scheduled_shouts set done = true where id = r.id;
  end loop;
end $$;

create or replace function owner_reset_config(p_session uuid)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session, true);
  update app_config set maintenance = false, message = null, updated_at = now();
  perform owner_log('reset_config', null);
  return true;
end $$;

create or replace function owner_rotate_invites(p_session uuid, p_n int default 3)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

create or replace function owner_db_stats(p_session uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t) order by t.bytes desc) from (
    select relname as table, n_live_tup as rows, n_dead_tup as dead,
           pg_total_relation_size(relid) as bytes, last_vacuum, last_autovacuum
      from pg_stat_user_tables order by pg_total_relation_size(relid) desc limit 25) t), '[]'::jsonb);
end $$;

create or replace function owner_slow_queries(p_session uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t) order by t.mean_ms desc) from (
    select left(regexp_replace(query, '\s+', ' ', 'g'), 120) as query, calls,
           round(mean_exec_time::numeric, 1) as mean_ms, round(total_exec_time::numeric, 0) as total_ms
      from pg_stat_statements where query not ilike '%pg_stat_statements%'
     order by mean_exec_time desc limit 10) t), '[]'::jsonb);
end $$;

create or replace function owner_top_users(p_session uuid, p_limit int default 15)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t)) from (
    select p.username, count(m.id) as sent
      from profiles p left join messages m on m.sender = p.id
     group by p.username order by sent desc limit least(coalesce(p_limit, 15), 50)) t), '[]'::jsonb);
end $$;

create or replace function owner_lurkers(p_session uuid, p_limit int default 20)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t) order by t.created_at desc) from (
    select p.id, p.username, p.created_at from profiles p
     where not exists (select 1 from messages m where m.sender = p.id)
     order by p.created_at desc limit least(coalesce(p_limit, 20), 100)) t), '[]'::jsonb);
end $$;

create or replace function owner_dup_handles(p_session uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t)) from (
    select lower(username) as handle, count(*) as n from profiles where username is not null
     group by lower(username) having count(*) > 1) t), '[]'::jsonb);
end $$;

-- ---------------------------------------------------------------- app_public_state now publishes what is due

create or replace function app_public_state()
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform publish_due_shouts();
  return jsonb_build_object(
    'announcements', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'kind', s.kind, 'body', s.body, 'at', s.created_at) order by s.created_at desc)
                               from owner_shouts s where s.active), '[]'::jsonb),
    'flags', coalesce((select jsonb_object_agg(f.key, f.enabled) from feature_flags f), '{}'::jsonb),
    'platforms', coalesce((select jsonb_object_agg(a.platform, jsonb_build_object('min', a.min_version, 'latest', a.latest_version,
                               'maintenance', a.maintenance, 'message', a.message)) from app_config a), '{}'::jsonb)
  );
end $$;


-- groups carry their locked and archived state to the panel
create or replace function owner_groups(p_session uuid, p_limit int default 60)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;
grant execute on function owner_groups(uuid, int) to authenticated;

-- ---------------------------------------------------------------- grants
grant execute on function owner_pin_message(uuid, uuid, boolean) to authenticated;
grant execute on function owner_clear_chat(uuid, uuid, uuid) to authenticated;
grant execute on function owner_export_chat(uuid, uuid, uuid) to authenticated;
grant execute on function owner_mute(uuid, uuid, uuid, int) to authenticated;
grant execute on function owner_warn(uuid, uuid, text) to authenticated;
grant execute on function owner_strikes(uuid, uuid) to authenticated;
grant execute on function owner_strike_clear(uuid, uuid) to authenticated;
grant execute on function owner_reset_avatar(uuid, uuid) to authenticated;
grant execute on function owner_verify(uuid, uuid, boolean) to authenticated;
grant execute on function owner_revoke_all_roles(uuid, uuid) to authenticated;
grant execute on function owner_delete_user(uuid, uuid) to authenticated;
grant execute on function owner_word_test(uuid, text) to authenticated;
grant execute on function owner_group_rename(uuid, uuid, text, text) to authenticated;
grant execute on function owner_group_transfer(uuid, uuid, uuid) to authenticated;
grant execute on function owner_group_kick(uuid, uuid, uuid) to authenticated;
grant execute on function owner_group_lock(uuid, uuid, boolean) to authenticated;
grant execute on function owner_group_archive(uuid, uuid, boolean) to authenticated;
grant execute on function owner_broadcast_all(uuid, text, text) to authenticated;
grant execute on function owner_schedule_shout(uuid, timestamptz, text, text) to authenticated;
grant execute on function owner_scheduled(uuid) to authenticated;
grant execute on function owner_cancel_scheduled(uuid, uuid) to authenticated;
grant execute on function owner_reset_config(uuid) to authenticated;
grant execute on function owner_rotate_invites(uuid, int) to authenticated;
grant execute on function owner_db_stats(uuid) to authenticated;
grant execute on function owner_slow_queries(uuid) to authenticated;
grant execute on function owner_top_users(uuid, int) to authenticated;
grant execute on function owner_lurkers(uuid, int) to authenticated;
grant execute on function owner_dup_handles(uuid) to authenticated;
grant execute on function publish_due_shouts() to authenticated;
