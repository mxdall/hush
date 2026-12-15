-- Owner console, fourth pass: the backends that were missing, built for real.
-- Comments, saved replies, scheduled messages, rate limits, address blocks,
-- word severity, private notes, thresholds, invite batches, per-user overrides,
-- bulk actions, CSV, a read-only query runner, table backup and restore, and a
-- health check that measures latency.

-- ---------------------------------------------------------------- comments

create table if not exists comments (
  id uuid primary key default gen_random_uuid(),
  video_id uuid not null,
  user_id uuid not null,
  body text not null,
  hidden boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists comments_off (
  user_id uuid primary key,
  until timestamptz,
  reason text
);

create or replace function owner_comments(p_session uuid, p_video uuid default null, p_limit int default 60)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t) order by t.at desc) from (
    select c.id, c.body, c.hidden, c.created_at as at, c.video_id, p.username, v.caption
      from comments c left join profiles p on p.id = c.user_id left join videos v on v.id = c.video_id
     where p_video is null or c.video_id = p_video
     order by c.created_at desc limit least(coalesce(p_limit, 60), 300)) t), '[]'::jsonb);
end $$;

create or replace function owner_comment_delete(p_session uuid, p_id uuid)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session, true);
  delete from comments where id = p_id;
  perform owner_log('comment_delete', p_id::text);
  return true;
end $$;

create or replace function owner_comment_hide(p_session uuid, p_id uuid, p_on boolean default true)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  update comments set hidden = p_on where id = p_id;
  perform owner_log(case when p_on then 'comment_hide' else 'comment_show' end, p_id::text);
  return true;
end $$;

create or replace function owner_comments_off(p_session uuid, p_user uuid, p_days int default 7, p_reason text default null)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  insert into comments_off(user_id, until, reason)
    values (p_user, case when coalesce(p_days, 7) > 0 then now() + (p_days || ' days')::interval else null end, p_reason)
    on conflict (user_id) do update set until = excluded.until, reason = excluded.reason;
  perform owner_log('comments_off', p_user::text, jsonb_build_object('days', p_days, 'reason', p_reason));
  return true;
end $$;

-- a user whose comments are off cannot comment: enforced at the row, not in a client
create or replace function guard_comments_off()
returns trigger language plpgsql security definer set search_path = public, extensions as $$
begin
  if exists (select 1 from comments_off o where o.user_id = new.user_id and (o.until is null or o.until > now())) then
    raise exception 'Commenting is turned off for this account.' using errcode = '42501';
  end if;
  return new;
end $$;

drop trigger if exists guard_comments_off_t on comments;
create trigger guard_comments_off_t before insert on comments for each row execute function guard_comments_off();

-- ---------------------------------------------------------------- saved replies

create table if not exists templates (
  id uuid primary key default gen_random_uuid(),
  label text not null,
  body text not null,
  created_at timestamptz not null default now()
);

create or replace function owner_templates(p_session uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t) order by t.label) from (select id, label, body, created_at from templates) t), '[]'::jsonb);
end $$;

create or replace function owner_template_add(p_session uuid, p_label text, p_body text)
returns uuid language plpgsql security definer set search_path = public, extensions as $$
declare nid uuid;
begin
  perform owner_guard(p_session);
  insert into templates(label, body) values (p_label, p_body) returning id into nid;
  perform owner_log('template_add', nid::text, jsonb_build_object('label', p_label));
  return nid;
end $$;

create or replace function owner_template_del(p_session uuid, p_id uuid)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  delete from templates where id = p_id;
  perform owner_log('template_del', p_id::text);
  return true;
end $$;

-- ---------------------------------------------------------------- scheduled messages

create table if not exists scheduled_messages (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null,
  body text not null,
  at timestamptz not null,
  done boolean not null default false,
  created_at timestamptz not null default now()
);

create or replace function owner_sched_msg(p_session uuid, p_user uuid, p_body text, p_at timestamptz)
returns uuid language plpgsql security definer set search_path = public, extensions as $$
declare nid uuid;
begin
  perform owner_guard(p_session);
  insert into scheduled_messages(user_id, body, at) values (p_user, p_body, p_at) returning id into nid;
  perform owner_log('sched_msg', nid::text, jsonb_build_object('user', p_user, 'at', p_at));
  return nid;
end $$;

create or replace function owner_sched_msgs(p_session uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t) order by t.at) from (
    select s.id, s.body, s.at, s.done, p.username from scheduled_messages s left join profiles p on p.id = s.user_id
     order by s.at limit 100) t), '[]'::jsonb);
end $$;

create or replace function owner_sched_msg_cancel(p_session uuid, p_id uuid)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  delete from scheduled_messages where id = p_id;
  perform owner_log('sched_msg_cancel', p_id::text);
  return true;
end $$;

-- ---------------------------------------------------------------- rate limits

create table if not exists rate_limits (
  user_id uuid primary key,
  per_minute int not null default 60,
  note text,
  updated_at timestamptz not null default now()
);

create or replace function owner_set_rate(p_session uuid, p_user uuid, p_per_minute int)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  insert into rate_limits(user_id, per_minute, updated_at) values (p_user, greatest(p_per_minute, 1), now())
    on conflict (user_id) do update set per_minute = excluded.per_minute, updated_at = now();
  perform owner_log('set_rate', p_user::text, jsonb_build_object('per_minute', p_per_minute));
  return true;
end $$;

create or replace function owner_rates(p_session uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t)) from (
    select r.user_id, p.username, r.per_minute, r.updated_at from rate_limits r left join profiles p on p.id = r.user_id) t), '[]'::jsonb);
end $$;

-- the limit bites at insert time
create or replace function guard_rate_limit()
returns trigger language plpgsql security definer set search_path = public, extensions as $$
declare lim int; recent int;
begin
  select per_minute into lim from rate_limits where user_id = new.sender;
  if lim is null then return new; end if;
  select count(*) into recent from messages where sender = new.sender and created_at > now() - interval '1 minute';
  if recent >= lim then
    raise exception 'Slow down: % messages a minute is the limit on this account.', lim using errcode = '42501';
  end if;
  return new;
end $$;

drop trigger if exists guard_rate_limit_t on messages;
create trigger guard_rate_limit_t before insert on messages for each row execute function guard_rate_limit();

-- ---------------------------------------------------------------- address blocks

create table if not exists blocked_ips (
  ip text primary key,
  reason text,
  at timestamptz not null default now(),
  by uuid
);

create or replace function owner_block_ip(p_session uuid, p_ip text, p_reason text default null)
returns int language plpgsql security definer set search_path = public, extensions as $$
declare n int;
begin
  perform owner_guard(p_session, true);
  insert into blocked_ips(ip, reason, by) values (p_ip, p_reason, auth.uid()) on conflict (ip) do update set reason = excluded.reason;
  /* auth.sessions.ip is inet, the panel sends text */
  delete from auth.sessions where ip = p_ip::inet;
  get diagnostics n = row_count;
  perform owner_log('block_ip', p_ip, jsonb_build_object('sessions_killed', n, 'reason', p_reason));
  return n;
end $$;

create or replace function owner_blocked_ips(p_session uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t) order by t.at desc) from (select ip, reason, at from blocked_ips) t), '[]'::jsonb);
end $$;

create or replace function owner_unblock_ip(p_session uuid, p_ip text)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  delete from blocked_ips where ip = p_ip;
  perform owner_log('unblock_ip', p_ip);
  return true;
end $$;

-- ---------------------------------------------------------------- word severity

alter table blocked_words add column if not exists severity text not null default 'block';
alter table blocked_words add column if not exists auto_action text;

create or replace function owner_set_word(p_session uuid, p_word text, p_severity text default 'block', p_action text default null)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  insert into blocked_words(word, added_by, severity, auto_action)
    values (lower(trim(p_word)), auth.uid(), coalesce(p_severity, 'block'), p_action)
    on conflict (word) do update set severity = excluded.severity, auto_action = excluded.auto_action;
  perform owner_log('set_word', lower(trim(p_word)), jsonb_build_object('severity', p_severity, 'action', p_action));
  return true;
end $$;

-- ---------------------------------------------------------------- private notes

create table if not exists user_notes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null,
  body text not null,
  by uuid,
  at timestamptz not null default now()
);

create or replace function owner_note_add(p_session uuid, p_user uuid, p_body text)
returns uuid language plpgsql security definer set search_path = public, extensions as $$
declare nid uuid;
begin
  perform owner_guard(p_session);
  insert into user_notes(user_id, body, by) values (p_user, p_body, auth.uid()) returning id into nid;
  perform owner_log('note_add', p_user::text);
  return nid;
end $$;

create or replace function owner_notes(p_session uuid, p_user uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(t) order by t.at desc) from (
    select id, body, at from user_notes where user_id = p_user limit 100) t), '[]'::jsonb);
end $$;

create or replace function owner_note_del(p_session uuid, p_id uuid)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  delete from user_notes where id = p_id;
  perform owner_log('note_del', p_id::text);
  return true;
end $$;

-- ---------------------------------------------------------------- settings and thresholds

create table if not exists owner_settings (
  key text primary key,
  value text,
  updated_at timestamptz not null default now()
);

create or replace function owner_settings(p_session uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_object_agg(key, value) from owner_settings), '{}'::jsonb);
end $$;

create or replace function owner_set_setting(p_session uuid, p_key text, p_value text)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  insert into owner_settings(key, value, updated_at) values (p_key, p_value, now())
    on conflict (key) do update set value = excluded.value, updated_at = now();
  perform owner_log('set_setting', p_key, jsonb_build_object('value', p_value));
  return true;
end $$;

-- a warning that pushes them over the threshold suspends the account by itself
drop function if exists owner_warn(uuid, uuid, text);
create or replace function owner_warn(p_session uuid, p_user uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

-- ---------------------------------------------------------------- invite batches

alter table invite_codes add column if not exists batch text;

create or replace function owner_invite_batch(p_session uuid, p_n int default 5, p_uses int default 1, p_days int default 30, p_label text default null)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

-- ---------------------------------------------------------------- per-user overrides

create table if not exists user_flags (
  user_id uuid not null,
  key text not null,
  enabled boolean not null,
  updated_at timestamptz not null default now(),
  primary key (user_id, key)
);

create or replace function owner_set_user_flag(p_session uuid, p_user uuid, p_key text, p_enabled boolean)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  insert into user_flags(user_id, key, enabled, updated_at) values (p_user, p_key, p_enabled, now())
    on conflict (user_id, key) do update set enabled = excluded.enabled, updated_at = now();
  perform owner_log('set_user_flag', p_user::text, jsonb_build_object('key', p_key, 'on', p_enabled));
  return true;
end $$;

create or replace function owner_user_flags(p_session uuid, p_user uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_object_agg(key, enabled) from user_flags where user_id = p_user), '{}'::jsonb);
end $$;

-- what a client may read about itself
create or replace function my_flags()
returns jsonb language sql stable security definer set search_path = public, extensions as $$
  select coalesce((select jsonb_object_agg(key, enabled) from user_flags where user_id = auth.uid()), '{}'::jsonb);
$$;

-- ---------------------------------------------------------------- bulk

create or replace function owner_bulk(p_session uuid, p_action text, p_ids uuid[], p_value text default null)
returns int language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

-- ---------------------------------------------------------------- csv and queries

create or replace function owner_csv(p_session uuid, p_table text)
returns text language plpgsql security definer set search_path = public, extensions as $$
declare out text;
begin
  perform owner_guard(p_session, true);
  if p_table not in ('profiles','messages','group_messages','videos','stories','groups','comments','reports','strikes','user_roles','invite_codes','owner_audit','notices') then
    raise exception 'not an exportable table: %', p_table;
  end if;
  execute format('select coalesce(string_agg(row_to_json(t)::text, E''\n''), '''') from (select * from %I limit 5000) t', p_table) into out;
  perform owner_log('csv', p_table);
  return out;
end $$;

create or replace function owner_query(p_session uuid, p_sql text, p_limit int default 200)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

-- ---------------------------------------------------------------- backup and restore

create or replace function owner_backup(p_session uuid, p_table text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare out jsonb;
begin
  perform owner_guard(p_session, true);
  if p_table not in ('feature_flags','app_config','roles','user_roles','invite_codes','owner_settings','templates') then
    raise exception 'not a backed-up table: %', p_table;
  end if;
  execute format('select coalesce(jsonb_agg(row_to_json(t)), ''[]''::jsonb) from %I t', p_table) into out;
  perform owner_log('backup', p_table, jsonb_build_object('rows', jsonb_array_length(out)));
  return out;
end $$;

create or replace function owner_restore(p_session uuid, p_table text, p_rows jsonb)
returns int language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

-- ---------------------------------------------------------------- health with real latency

create or replace function owner_ping(p_session uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

-- ---------------------------------------------------------------- grants
grant execute on function owner_comments(uuid, uuid, int) to authenticated;
grant execute on function owner_comment_delete(uuid, uuid) to authenticated;
grant execute on function owner_comment_hide(uuid, uuid, boolean) to authenticated;
grant execute on function owner_comments_off(uuid, uuid, int, text) to authenticated;
grant execute on function owner_templates(uuid) to authenticated;
grant execute on function owner_template_add(uuid, text, text) to authenticated;
grant execute on function owner_template_del(uuid, uuid) to authenticated;
grant execute on function owner_sched_msg(uuid, uuid, text, timestamptz) to authenticated;
grant execute on function owner_sched_msgs(uuid) to authenticated;
grant execute on function owner_sched_msg_cancel(uuid, uuid) to authenticated;
grant execute on function owner_set_rate(uuid, uuid, int) to authenticated;
grant execute on function owner_rates(uuid) to authenticated;
grant execute on function owner_block_ip(uuid, text, text) to authenticated;
grant execute on function owner_blocked_ips(uuid) to authenticated;
grant execute on function owner_unblock_ip(uuid, text) to authenticated;
grant execute on function owner_set_word(uuid, text, text, text) to authenticated;
grant execute on function owner_note_add(uuid, uuid, text) to authenticated;
grant execute on function owner_notes(uuid, uuid) to authenticated;
grant execute on function owner_note_del(uuid, uuid) to authenticated;
grant execute on function owner_settings(uuid) to authenticated;
grant execute on function owner_set_setting(uuid, text, text) to authenticated;
grant execute on function owner_warn(uuid, uuid, text) to authenticated;
grant execute on function owner_invite_batch(uuid, int, int, int, text) to authenticated;
grant execute on function owner_set_user_flag(uuid, uuid, text, boolean) to authenticated;
grant execute on function owner_user_flags(uuid, uuid) to authenticated;
grant execute on function my_flags() to authenticated;
grant execute on function owner_bulk(uuid, text, uuid[], text) to authenticated;
grant execute on function owner_csv(uuid, text) to authenticated;
grant execute on function owner_query(uuid, text, int) to authenticated;
grant execute on function owner_backup(uuid, text) to authenticated;
grant execute on function owner_restore(uuid, text, jsonb) to authenticated;
grant execute on function owner_ping(uuid) to authenticated;
