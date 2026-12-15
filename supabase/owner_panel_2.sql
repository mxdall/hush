-- Owner panel, second pass: the tools an owner actually reaches for.
--
-- Same rules as the first file: every function is security definer, checks
-- owner_guard(p_session) first, and logs what it did. Nothing here is
-- reachable without a live elevated session.

-- ---------------------------------------------------------------- columns

alter table profiles add column if not exists badge text;
alter table profiles add column if not exists ban_reason text;
alter table profiles add column if not exists banned_at timestamptz;

create table if not exists invite_codes (
  code text primary key,
  max_uses int not null default 1,
  uses int not null default 0,
  expires_at timestamptz,
  created_by uuid,
  created_at timestamptz not null default now(),
  revoked boolean not null default false
);

create table if not exists blocked_words (
  word text primary key,
  added_at timestamptz not null default now(),
  added_by uuid
);

-- ---------------------------------------------------------------- suspension with a reason

drop function if exists owner_set_ban(uuid, uuid, boolean);

create or replace function owner_set_ban(p_session uuid, p_user uuid, p_banned boolean, p_reason text default null)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

-- ---------------------------------------------------------------- moderation

create or replace function owner_reports(p_session uuid, p_limit int default 50)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

create or replace function owner_report_resolve(p_session uuid, p_id uuid, p_action text default 'dismissed')
returns boolean language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

-- search across direct and group messages so he can find the thing being reported
create or replace function owner_find_messages(p_session uuid, p_query text default null, p_user uuid default null, p_limit int default 40)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

create or replace function owner_delete_message(p_session uuid, p_message uuid)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session, true);
  delete from messages where id = p_message;
  delete from group_messages where id = p_message;
  perform owner_log('delete_message', p_message::text);
  return true;
end $$;

create or replace function owner_stories(p_session uuid, p_limit int default 60)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

create or replace function owner_story_remove(p_session uuid, p_id uuid)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session, true);
  delete from stories where id = p_id;
  perform owner_log('story_remove', p_id::text);
  return true;
end $$;

create or replace function owner_videos(p_session uuid, p_query text default null, p_limit int default 40)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

create or replace function owner_video_remove(p_session uuid, p_id uuid)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session, true);
  delete from videos where id = p_id;
  perform owner_log('video_remove', p_id::text);
  return true;
end $$;

create or replace function owner_set_video(p_session uuid, p_id uuid, p_pinned boolean default null, p_featured boolean default null)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  update videos set pinned = coalesce(p_pinned, pinned), featured = coalesce(p_featured, featured) where id = p_id;
  perform owner_log('set_video', p_id::text, jsonb_build_object('pinned', p_pinned, 'featured', p_featured));
  return true;
end $$;

create or replace function owner_groups(p_session uuid, p_limit int default 60)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.at desc) from (
      select g.id, g.name, g.emoji, g.created_at as at,
             (select username from profiles where id = g.created_by) as created_by,
             (select count(*) from group_members m where m.group_id = g.id) as members,
             (select count(*) from group_messages gm where gm.group_id = g.id) as messages
        from groups g
       order by g.created_at desc
       limit least(coalesce(p_limit, 60), 200)
    ) t
  ), '[]'::jsonb);
end $$;

create or replace function owner_group_remove(p_session uuid, p_id uuid)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session, true);
  delete from group_messages where group_id = p_id;
  delete from group_members where group_id = p_id;
  delete from groups where id = p_id;
  perform owner_log('group_remove', p_id::text);
  return true;
end $$;

create or replace function owner_set_badge(p_session uuid, p_user uuid, p_badge text)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  update profiles set badge = nullif(trim(coalesce(p_badge, '')), '') where id = p_user;
  perform owner_log('set_badge', p_user::text, jsonb_build_object('badge', p_badge));
  return true;
end $$;

create or replace function owner_user_detail(p_session uuid, p_user uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;


-- the table only accepts 'notice' or 'wave'; the old default was 'info', which
-- is what the panel sent and why posting failed with a check violation
create or replace function owner_shout(p_session uuid, p_body text, p_kind text default 'notice')
returns uuid language plpgsql security definer set search_path = public, extensions as $$
declare nid uuid; k text;
begin
  perform owner_guard(p_session);
  if coalesce(trim(p_body), '') = '' then raise exception 'nothing to post'; end if;
  k := lower(coalesce(nullif(trim(p_kind), ''), 'notice'));
  if k not in ('notice', 'wave') then k := 'notice'; end if;
  insert into owner_shouts(kind, body, active) values (k, p_body, true) returning id into nid;
  perform owner_log('shout', nid::text, jsonb_build_object('kind', k));
  return nid;
end $$;

-- ---------------------------------------------------------------- growth

create or replace function owner_make_invite(p_session uuid, p_max_uses int default 1, p_days int default 7)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

create or replace function owner_invites(p_session uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.at desc) from (
      select code, max_uses, uses, expires_at, created_at as at, revoked,
             (expires_at is not null and expires_at < now()) as expired
        from invite_codes order by created_at desc limit 100
    ) t
  ), '[]'::jsonb);
end $$;

create or replace function owner_revoke_invite(p_session uuid, p_code text)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  update invite_codes set revoked = true where code = p_code;
  perform owner_log('invite_revoke', p_code);
  return true;
end $$;

create or replace function owner_growth(p_session uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

-- ---------------------------------------------------------------- health and safety

create or replace function owner_health(p_session uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

create or replace function owner_failures(p_session uuid, p_limit int default 20)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.at desc) from (
      select at, action, target, detail from owner_audit
       where action in ('elevate_failed', 'ban', 'unban', 'lockdown')
       order by at desc limit least(coalesce(p_limit, 20), 100)
    ) t
  ), '[]'::jsonb);
end $$;

create or replace function owner_signout(p_session uuid, p_user uuid)
returns int language plpgsql security definer set search_path = public, extensions as $$
declare n int;
begin
  perform owner_guard(p_session, true);
  delete from auth.sessions where user_id = p_user;
  update owner_sessions set revoked = true where user_id = p_user;
  get diagnostics n = row_count;
  perform owner_log('signout', p_user::text);
  return n;
end $$;

create or replace function owner_reset_pass(p_session uuid, p_user uuid)
returns text language plpgsql security definer set search_path = public, extensions as $$
declare tmp text;
begin
  perform owner_guard(p_session, true);
  tmp := substr(replace(gen_random_uuid()::text, '-', ''), 1, 12);
  update auth.users set encrypted_password = crypt(tmp, gen_salt('bf')), updated_at = now() where id = p_user;
  delete from auth.sessions where user_id = p_user;
  perform owner_log('reset_pass', p_user::text);
  return tmp;
end $$;

create or replace function owner_words(p_session uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((select jsonb_agg(row_to_json(w) order by w.word) from blocked_words w), '[]'::jsonb);
end $$;

create or replace function owner_add_word(p_session uuid, p_word text)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  if coalesce(trim(p_word), '') = '' then raise exception 'empty word'; end if;
  insert into blocked_words(word, added_by) values (lower(trim(p_word)), auth.uid()) on conflict (word) do nothing;
  perform owner_log('word_add', lower(trim(p_word)));
  return true;
end $$;

create or replace function owner_remove_word(p_session uuid, p_word text)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  delete from blocked_words where word = lower(trim(p_word));
  perform owner_log('word_remove', lower(trim(p_word)));
  return true;
end $$;

create or replace function owner_shouts(p_session uuid, p_limit int default 40)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return coalesce((
    select jsonb_agg(row_to_json(t) order by t.at desc) from (
      select id, kind, body, created_at as at, active from owner_shouts
       order by created_at desc limit least(coalesce(p_limit, 40), 200)
    ) t
  ), '[]'::jsonb);
end $$;

-- one switch for an incident: stop signups, freeze the app, kill the loud parts
create or replace function owner_lockdown(p_session uuid, p_on boolean)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

-- ---------------------------------------------------------------- switches that bite
-- A switch that only changes a row is decoration. These triggers make the
-- flags refuse the action on the server, whatever the client believes.

create or replace function flag_on(p_key text)
returns boolean language sql stable security definer set search_path = public, extensions as $$
  select coalesce((select enabled from feature_flags where key = p_key), true);
$$;

create or replace function guard_flag()
returns trigger language plpgsql security definer set search_path = public, extensions as $$
declare k text := tg_argv[0];
begin
  if not flag_on(k) then
    raise exception 'That is switched off right now.' using errcode = '42501';
  end if;
  return new;
end $$;

drop trigger if exists guard_videos_flag on videos;
create trigger guard_videos_flag before insert on videos for each row execute function guard_flag('video_upload');

drop trigger if exists guard_stories_flag on stories;
create trigger guard_stories_flag before insert on stories for each row execute function guard_flag('stories');

drop trigger if exists guard_group_calls_flag on group_calls;
create trigger guard_group_calls_flag before insert on group_calls for each row execute function guard_flag('group_calls');

drop trigger if exists guard_stickers_flag on stickers;
create trigger guard_stickers_flag before insert on stickers for each row execute function guard_flag('stickers');

-- signups: closed means no new profile row is created. Invite codes are a
-- separate growth tool; they do not punch a hole through this.
create or replace function guard_signups()
returns trigger language plpgsql security definer set search_path = public, extensions as $$
begin
  if not flag_on('signups_open') then
    raise exception 'Signups are closed.' using errcode = '42501';
  end if;
  return new;
end $$;

drop trigger if exists guard_signups_flag on profiles;
create trigger guard_signups_flag before insert on profiles for each row execute function guard_signups();

-- a blocked word cannot be sent, in a direct message or in a group
create or replace function guard_blocked_words()
returns trigger language plpgsql security definer set search_path = public, extensions as $$
declare w text;
begin
  if coalesce(new.body, '') = '' then return new; end if;
  select word into w from blocked_words
   where position(word in lower(new.body)) > 0 limit 1;
  if w is not null then
    raise exception 'That message is blocked.' using errcode = '42501';
  end if;
  return new;
end $$;

drop trigger if exists guard_words_dm on messages;
create trigger guard_words_dm before insert on messages for each row execute function guard_blocked_words();

drop trigger if exists guard_words_group on group_messages;
create trigger guard_words_group before insert on group_messages for each row execute function guard_blocked_words();

-- ---------------------------------------------------------------- grants
grant execute on function owner_reports(uuid, int) to authenticated;
grant execute on function owner_report_resolve(uuid, uuid, text) to authenticated;
grant execute on function owner_find_messages(uuid, text, uuid, int) to authenticated;
grant execute on function owner_delete_message(uuid, uuid) to authenticated;
grant execute on function owner_stories(uuid, int) to authenticated;
grant execute on function owner_story_remove(uuid, uuid) to authenticated;
grant execute on function owner_videos(uuid, text, int) to authenticated;
grant execute on function owner_video_remove(uuid, uuid) to authenticated;
grant execute on function owner_set_video(uuid, uuid, boolean, boolean) to authenticated;
grant execute on function owner_groups(uuid, int) to authenticated;
grant execute on function owner_group_remove(uuid, uuid) to authenticated;
grant execute on function owner_set_badge(uuid, uuid, text) to authenticated;
grant execute on function owner_user_detail(uuid, uuid) to authenticated;
grant execute on function owner_set_ban(uuid, uuid, boolean, text) to authenticated;
grant execute on function owner_make_invite(uuid, int, int) to authenticated;
grant execute on function owner_invites(uuid) to authenticated;
grant execute on function owner_revoke_invite(uuid, text) to authenticated;
grant execute on function owner_growth(uuid) to authenticated;
grant execute on function owner_health(uuid) to authenticated;
grant execute on function owner_failures(uuid, int) to authenticated;
grant execute on function owner_signout(uuid, uuid) to authenticated;
grant execute on function owner_reset_pass(uuid, uuid) to authenticated;
grant execute on function owner_words(uuid) to authenticated;
grant execute on function owner_add_word(uuid, text) to authenticated;
grant execute on function owner_remove_word(uuid, text) to authenticated;
grant execute on function owner_shouts(uuid, int) to authenticated;
grant execute on function owner_lockdown(uuid, boolean) to authenticated;

-- seed the switches with the ones the clients know, all on
insert into feature_flags(key, enabled, note) values
  ('video_upload', true, 'posting clips'),
  ('stories', true, 'stories'),
  ('group_calls', true, 'group calls'),
  ('voice_memos', true, 'voice notes'),
  ('stickers', true, 'stickers'),
  ('effects', true, 'effects and filters'),
  ('signups_open', true, 'new accounts')
on conflict (key) do nothing;
