-- The rest of the owner's toolbox: notices, errors, storage, devices,
-- profile edits, and an export. Same rules as before: security definer,
-- owner_guard first, every action logged.

-- ---------------------------------------------------------------- notices
-- An in-app notice for one person. This is not a lock-screen push: Hush has
-- no push server, so the clients read these when they next load or poll.

create table if not exists notices (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null,
  body text not null,
  kind text not null default 'notice',
  created_at timestamptz not null default now(),
  seen_at timestamptz
);

create or replace function owner_notify(p_session uuid, p_user uuid, p_body text, p_kind text default 'notice')
returns uuid language plpgsql security definer set search_path = public, extensions as $$
declare nid uuid;
begin
  perform owner_guard(p_session);
  if coalesce(trim(p_body), '') = '' then raise exception 'nothing to send'; end if;
  insert into notices(user_id, body, kind) values (p_user, p_body, coalesce(nullif(trim(p_kind), ''), 'notice')) returning id into nid;
  perform owner_log('notify', p_user::text, jsonb_build_object('body', left(p_body, 80)));
  return nid;
end $$;

-- what a signed-in client reads for itself
create or replace function my_notices()
returns jsonb language sql stable security definer set search_path = public, extensions as $$
  select coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'body', n.body, 'kind', n.kind, 'at', n.created_at) order by n.created_at desc)
                     from notices n where n.user_id = auth.uid() and n.seen_at is null), '[]'::jsonb);
$$;

create or replace function notices_seen(p_ids uuid[])
returns int language sql security definer set search_path = public, extensions as $$
  with u as (update notices set seen_at = now() where user_id = auth.uid() and id = any(p_ids) returning 1)
  select count(*)::int from u;
$$;

create or replace function owner_notices(p_session uuid, p_limit int default 40)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.at desc) from (
      select n.id, n.body, n.kind, n.created_at as at, n.seen_at, p.username
        from notices n left join profiles p on p.id = n.user_id
       order by n.created_at desc limit least(coalesce(p_limit, 40), 200)
    ) t
  ), '[]'::jsonb);
end $$;

-- ---------------------------------------------------------------- error log

create table if not exists error_log (
  id uuid primary key default gen_random_uuid(),
  at timestamptz not null default now(),
  user_id uuid,
  where_at text,
  message text,
  detail text,
  platform text
);

-- any signed-in client may report a crash; only the owner reads them
create or replace function log_error(p_where text, p_message text, p_detail text default null, p_platform text default 'web')
returns void language sql security definer set search_path = public, extensions as $$
  insert into error_log(user_id, where_at, message, detail, platform)
  values (auth.uid(), left(coalesce(p_where, ''), 200), left(coalesce(p_message, ''), 500), left(coalesce(p_detail, ''), 4000), left(coalesce(p_platform, 'web'), 20));
$$;

create or replace function owner_errors(p_session uuid, p_limit int default 60)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.at desc) from (
      select e.id, e.at, e.where_at, e.message, e.detail, e.platform, p.username
        from error_log e left join profiles p on p.id = e.user_id
       order by e.at desc limit least(coalesce(p_limit, 60), 300)
    ) t
  ), '[]'::jsonb);
end $$;

create or replace function owner_clear_errors(p_session uuid)
returns int language plpgsql security definer set search_path = public, extensions as $$
declare n int;
begin
  perform owner_guard(p_session, true);
  delete from error_log where at < now();
  get diagnostics n = row_count;
  perform owner_log('clear_errors', null, jsonb_build_object('n', n));
  return n;
end $$;

-- ---------------------------------------------------------------- storage and devices

create or replace function owner_storage(p_session uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return jsonb_build_object(
    'objects', (select count(*) from storage.objects),
    'bytes', coalesce((select sum((metadata->>'size')::bigint) from storage.objects), 0),
    'buckets', coalesce((select jsonb_agg(jsonb_build_object('bucket', bucket_id, 'objects', n, 'bytes', b) order by b desc)
                          from (select bucket_id, count(*) n, coalesce(sum((metadata->>'size')::bigint), 0) b
                                  from storage.objects group by bucket_id) s), '[]'::jsonb)
  );
end $$;

create or replace function owner_devices(p_session uuid, p_user uuid default null, p_limit int default 60)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

-- ---------------------------------------------------------------- profile edit

create or replace function owner_set_profile(p_session uuid, p_user uuid, p_username text default null,
  p_display text default null, p_bio text default null)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

-- ---------------------------------------------------------------- export

create or replace function owner_export(p_session uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

-- ---------------------------------------------------------------- grants
grant execute on function owner_notify(uuid, uuid, text, text) to authenticated;
grant execute on function owner_notices(uuid, int) to authenticated;
grant execute on function my_notices() to authenticated;
grant execute on function notices_seen(uuid[]) to authenticated;
grant execute on function log_error(text, text, text, text) to anon, authenticated;
grant execute on function owner_errors(uuid, int) to authenticated;
grant execute on function owner_clear_errors(uuid) to authenticated;
grant execute on function owner_storage(uuid) to authenticated;
grant execute on function owner_devices(uuid, uuid, int) to authenticated;
grant execute on function owner_set_profile(uuid, uuid, text, text, text) to authenticated;
grant execute on function owner_export(uuid) to authenticated;
