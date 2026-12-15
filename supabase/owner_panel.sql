-- Hush owner panel: one backend, two locks, an audit trail.
-- Lock 1 is the owner identity plus Face ID on the device (client side).
-- Lock 2 is a passphrase that only the server can verify, exchanged for a short
-- elevated session. Being signed in as owner is never enough on its own.
-- Nothing here is readable or writable by a client except through these functions.

create table if not exists owner_secret (
  id int primary key default 1 check (id = 1),
  pass_hash text not null,
  updated_at timestamptz not null default now()
);

create table if not exists owner_sessions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  device text,
  revoked boolean not null default false
);

create table if not exists owner_audit (
  id bigserial primary key,
  at timestamptz not null default now(),
  actor uuid,
  action text not null,
  target text,
  detail jsonb
);

create table if not exists feature_flags (
  key text primary key,
  enabled boolean not null default false,
  note text,
  updated_at timestamptz not null default now()
);

create table if not exists app_config (
  platform text primary key check (platform in ('ios','android','web')),
  min_version text,
  latest_version text,
  maintenance boolean not null default false,
  message text,
  updated_at timestamptz not null default now()
);

alter table profiles add column if not exists banned boolean not null default false;

alter table owner_secret enable row level security;
alter table owner_sessions enable row level security;
alter table owner_audit enable row level security;
alter table feature_flags enable row level security;
alter table app_config enable row level security;

revoke all on owner_secret, owner_sessions, owner_audit, feature_flags, app_config from anon, authenticated;

create or replace function owner_ok()
returns boolean language sql stable security definer set search_path = public, extensions as $$
  select exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'owner');
$$;

create or replace function owner_log(p_action text, p_target text default null, p_detail jsonb default null)
returns void language sql security definer set search_path = public, extensions as $$
  insert into owner_audit(actor, action, target, detail) values (auth.uid(), p_action, p_target, p_detail);
$$;

create or replace function owner_guard(p_session uuid, p_destructive boolean default false)
returns owner_sessions language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

create or replace function owner_elevate(p_pass text, p_device text default null)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

create or replace function owner_lock(p_session uuid)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  update owner_sessions set revoked = true where id = p_session;
  perform owner_log('lock', p_session::text);
  return true;
end $$;

create or replace function owner_session_state(p_session uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare s owner_sessions;
begin
  s := owner_guard(p_session);
  return jsonb_build_object('session', s.id, 'expires_at', s.expires_at, 'fresh', s.created_at > now() - interval '5 minutes');
end $$;

create or replace function owner_stats(p_session uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

create or replace function owner_users(p_session uuid, p_query text default null, p_limit int default 50)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

create or replace function owner_set_role(p_session uuid, p_user uuid, p_role text)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session, true);
  if p_role not in ('owner', 'tester', 'member') then raise exception 'unknown role %', p_role; end if;
  if p_user = auth.uid() and p_role <> 'owner' then raise exception 'you cannot demote yourself' using errcode = '42501'; end if;
  update profiles set role = p_role where id = p_user;
  perform owner_log('set_role', p_user::text, jsonb_build_object('role', p_role));
  return true;
end $$;

create or replace function owner_set_ban(p_session uuid, p_user uuid, p_banned boolean)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session, true);
  if p_user = auth.uid() then raise exception 'you cannot ban yourself' using errcode = '42501'; end if;
  update profiles set banned = p_banned where id = p_user;
  perform owner_log(case when p_banned then 'ban' else 'unban' end, p_user::text);
  return true;
end $$;

create or replace function owner_delete_message(p_session uuid, p_message uuid)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session, true);
  update messages set body = '', attachment_url = null, deleted_at = now() where id = p_message;
  perform owner_log('delete_message', p_message::text);
  return true;
end $$;

create or replace function owner_shout(p_session uuid, p_body text, p_kind text default 'info')
returns uuid language plpgsql security definer set search_path = public, extensions as $$
declare nid uuid;
begin
  perform owner_guard(p_session);
  insert into owner_shouts(kind, body, active) values (p_kind, p_body, true) returning id into nid;
  perform owner_log('shout', nid::text, jsonb_build_object('kind', p_kind));
  return nid;
end $$;

create or replace function owner_shout_off(p_session uuid, p_id uuid)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  update owner_shouts set active = false where id = p_id;
  perform owner_log('shout_off', p_id::text);
  return true;
end $$;

create or replace function owner_set_flag(p_session uuid, p_key text, p_enabled boolean, p_note text default null)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  insert into feature_flags(key, enabled, note, updated_at) values (p_key, p_enabled, p_note, now())
    on conflict (key) do update set enabled = excluded.enabled, note = coalesce(excluded.note, feature_flags.note), updated_at = now();
  perform owner_log('set_flag', p_key, jsonb_build_object('enabled', p_enabled));
  return true;
end $$;

create or replace function owner_flags(p_session uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(f) order by f.key) from feature_flags f), '[]'::jsonb);
end $$;

create or replace function owner_set_app_config(p_session uuid, p_platform text, p_min text default null,
  p_latest text default null, p_maintenance boolean default false, p_message text default null)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  insert into app_config(platform, min_version, latest_version, maintenance, message, updated_at)
    values (p_platform, p_min, p_latest, coalesce(p_maintenance, false), p_message, now())
    on conflict (platform) do update set min_version = excluded.min_version, latest_version = excluded.latest_version,
      maintenance = excluded.maintenance, message = excluded.message, updated_at = now();
  perform owner_log('set_app_config', p_platform, jsonb_build_object('min', p_min, 'latest', p_latest, 'maintenance', p_maintenance));
  return true;
end $$;

create or replace function owner_app_config(p_session uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(a) order by a.platform) from app_config a), '[]'::jsonb);
end $$;

create or replace function owner_audit_list(p_session uuid, p_limit int default 100)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.at desc) from (
      select a.id, a.at, a.actor, p.username as actor_name, a.action, a.target, a.detail
      from owner_audit a left join profiles p on p.id = a.actor
      order by a.at desc limit least(coalesce(p_limit, 100), 500)
    ) t
  ), '[]'::jsonb);
end $$;

-- what every signed-in client may read: live announcements, flags, platform config
create or replace function app_public_state()
returns jsonb language sql stable security definer set search_path = public, extensions as $$
  select jsonb_build_object(
    'announcements', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'kind', s.kind, 'body', s.body, 'at', s.created_at) order by s.created_at desc)
                               from owner_shouts s where s.active), '[]'::jsonb),
    'flags', coalesce((select jsonb_object_agg(f.key, f.enabled) from feature_flags f), '{}'::jsonb),
    'platforms', coalesce((select jsonb_object_agg(a.platform, jsonb_build_object('min', a.min_version, 'latest', a.latest_version,
                               'maintenance', a.maintenance, 'message', a.message)) from app_config a), '{}'::jsonb)
  );
$$;

-- a banned account cannot send anything, enforced in the database rather than in a client
create or replace function guard_banned_sender()
returns trigger language plpgsql security definer set search_path = public, extensions as $$
begin
  if exists (select 1 from profiles p where p.id = new.sender and p.banned) then
    raise exception 'this account is suspended' using errcode = '42501';
  end if;
  return new;
end $$;

drop trigger if exists messages_guard_banned on messages;
create trigger messages_guard_banned before insert on messages for each row execute function guard_banned_sender();

grant execute on function owner_ok() to authenticated;
grant execute on function owner_elevate(text, text) to authenticated;
grant execute on function owner_lock(uuid) to authenticated;
grant execute on function owner_session_state(uuid) to authenticated;
grant execute on function owner_stats(uuid) to authenticated;
grant execute on function owner_users(uuid, text, int) to authenticated;
grant execute on function owner_set_role(uuid, uuid, text) to authenticated;
grant execute on function owner_set_ban(uuid, uuid, boolean) to authenticated;
grant execute on function owner_delete_message(uuid, uuid) to authenticated;
grant execute on function owner_shout(uuid, text, text) to authenticated;
grant execute on function owner_shout_off(uuid, uuid) to authenticated;
grant execute on function owner_set_flag(uuid, text, boolean, text) to authenticated;
grant execute on function owner_flags(uuid) to authenticated;
grant execute on function owner_set_app_config(uuid, text, text, text, boolean, text) to authenticated;
grant execute on function owner_app_config(uuid) to authenticated;
grant execute on function owner_audit_list(uuid, int) to authenticated;
grant execute on function app_public_state() to authenticated;
