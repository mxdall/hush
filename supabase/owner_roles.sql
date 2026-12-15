-- Roles: a catalog an owner can hand out, each with a meaning the server can
-- enforce. One person can hold several at once. Nothing here is decorative
-- where the schema lets us enforce it: the send/post gates below are triggers,
-- so a muted or readonly account is refused by the database itself.

create table if not exists roles (
  key text primary key,
  label text not null,
  emoji text,
  grp text not null,
  color text,
  rank int not null default 0,
  note text,
  can_send boolean not null default true,
  can_story boolean not null default true,
  can_video boolean not null default true,
  can_group_call boolean not null default true,
  can_moderate boolean not null default false,
  can_invite boolean not null default false,
  can_broadcast boolean not null default false,
  deny_send boolean not null default false,
  deny_story boolean not null default false,
  deny_video boolean not null default false,
  deny_group_call boolean not null default false,
  hidden boolean not null default false,
  staff boolean not null default false
);

create table if not exists user_roles (
  user_id uuid not null,
  role text not null references roles(key) on delete cascade,
  granted_by uuid,
  granted_at timestamptz not null default now(),
  expires_at timestamptz,
  primary key (user_id, role)
);

-- ---------------------------------------------------------------- the catalog

insert into roles (key, label, emoji, grp, color, rank, note, can_moderate, can_invite, can_broadcast, deny_send, deny_story, deny_video, deny_group_call, hidden, staff) values
  ('guest',      'Guest',      '👋', 'Base',   '#8b8b93', 10, 'Signed up, has not posted yet. Normal limits.', false, false, false, false, false, false, false, false, false),
  ('newcomer',   'Newcomer',   '🌱', 'Base',   '#8b8b93', 20, 'First week. Nothing restricted, just labelled.', false, false, false, false, false, false, false, false, false),
  ('member',     'Member',     '👤', 'Base',   '#b9b9c2', 30, 'The default. Everything on.', false, false, false, false, false, false, false, false, false),
  ('regular',    'Regular',    '🔁', 'Base',   '#b9b9c2', 40, 'Shows up most days.', false, false, false, false, false, false, false, false, false),
  ('trusted',    'Trusted',    '🤝', 'Base',   '#7ee787', 50, 'Long clean history. Allowed to invite.', false, true, false, false, false, false, false, false, false),
  ('veteran',    'Veteran',    '🎖', 'Base',   '#7ee787', 60, 'Been here since the start.', false, true, false, false, false, false, false, false, false),
  ('legend',     'Legend',     '🏆', 'Base',   '#ffd166', 70, 'Rare. Recognised on the profile card.', false, true, false, false, false, false, false, false, false),

  ('owner',      'Owner',      '👑', 'Team',   '#ffb86b', 100, 'You. Bypasses every gate here.', true, true, true, false, false, false, false, false, true),
  ('admin',      'Admin',      '🛡', 'Team',   '#ff8b90', 90, 'Full moderation, can broadcast.', true, true, true, false, false, false, false, false, true),
  ('staff',      'Staff',      '💼', 'Team',   '#ff8b90', 80, 'Works on Hush. Sees reports.', true, true, false, false, false, false, false, false, true),
  ('moderator',  'Moderator',  '⚖️', 'Team',   '#ff8b90', 70, 'Clears reports and removes content.', true, false, false, false, false, false, false, false, true),
  ('helper',     'Helper',     '🧭', 'Team',   '#8ecae6', 60, 'Answers people. No moderation powers.', false, true, false, false, false, false, false, false, false),
  ('curator',    'Curator',    '🎨', 'Team',   '#8ecae6', 55, 'Picks the featured clip.', false, true, false, false, false, false, false, false, false),
  ('support',    'Support',    '🎧', 'Team',   '#8ecae6', 50, 'Can reset passwords and sign people out.', false, false, false, false, false, false, false, false, true),

  ('verified',   'Verified',   '✅', 'Status', '#8ecae6', 60, 'The check on the profile card.', false, false, false, false, false, false, false, false, false),
  ('creator',    'Creator',    '🎬', 'Status', '#ffd166', 60, 'Posts clips. Gets the creator ring.', false, false, false, false, false, false, false, false, false),
  ('vip',        'VIP',        '💎', 'Status', '#c792ea', 60, 'Gold ring, listed on the VIP row.', false, true, false, false, false, false, false, false, false),
  ('partner',    'Partner',    '🔗', 'Status', '#c792ea', 55, 'Brand or community partner.', false, true, false, false, false, false, false, false, false),
  ('press',      'Press',      '📰', 'Status', '#8b8b93', 50, 'Journalist account.', false, false, false, false, false, false, false, false, false),
  ('investor',   'Investor',   '📈', 'Status', '#ffd166', 50, 'Read-only interest. Never moderates.', false, false, false, false, false, false, false, false, false),
  ('advisor',    'Advisor',    '🧠', 'Status', '#8b8b93', 50, 'Advises on the product.', false, false, false, false, false, false, false, false, false),
  ('ambassador', 'Ambassador', '📣', 'Status', '#7ee787', 55, 'Brings people in, can hand out invites.', false, true, false, false, false, false, false, false, false),

  ('beta',       'Beta',       '🧪', 'Beta',   '#8ecae6', 40, 'Gets new features first.', false, false, false, false, false, false, false, false, false),
  ('tester',     'Tester',     '🔬', 'Beta',   '#8ecae6', 45, 'Sees the owner-only themes.', false, false, false, false, false, false, false, false, false),
  ('early',      'Early access','⏱', 'Beta',   '#8ecae6', 42, 'On the list before a launch.', false, false, false, false, false, false, false, false, false),

  ('muted',      'Muted',      '🔇', 'Limits', '#ff8b90', 0, 'Cannot send anything until it is lifted.', false, false, false, true, false, false, false, false, false),
  ('readonly',   'Read-only',  '👁', 'Limits', '#ff8b90', 0, 'Can read, cannot post anything at all.', false, false, false, true, true, true, true, false, false),
  ('slowmode',   'Slow mode',  '🐢', 'Limits', '#ffd166', 0, 'Flagged for rate limiting by clients.', false, false, false, false, false, false, false, false, false),
  ('watchlist',  'Watchlist',  '👀', 'Limits', '#ffd166', 0, 'Moderators see this person first in reports.', false, false, false, false, false, false, false, false, true),
  ('shadow',     'Shadow',     '🕶', 'Limits', '#8b8b93', 0, 'Kept in the dark. Used with a ban instead of a message.', false, false, false, false, false, false, false, false, true),
  ('restricted', 'Restricted', '⛔️', 'Limits', '#ff8b90', 0, 'No group calls, no stories, can still type in DMs.', false, false, false, false, true, false, true, false, false),
  ('archived',   'Archived',   '🗄', 'Limits', '#5b5b66', 0, 'Account frozen. Nothing in or out.', false, false, false, true, true, true, true, false, false),

  ('bot',        'Bot',        '🤖', 'System', '#5b5b66', 30, 'Automated account.', false, false, false, false, false, false, false, false, false),
  ('service',    'Service',    '⚙️', 'System', '#5b5b66', 30, 'Integration account.', false, false, false, false, false, false, false, false, false),
  ('system',     'System',     '🧩', 'System', '#5b5b66', 30, 'Internal. Hidden from search.', false, false, false, false, false, false, false, false, true)
on conflict (key) do update set
  label = excluded.label, emoji = excluded.emoji, grp = excluded.grp, color = excluded.color,
  rank = excluded.rank, note = excluded.note,
  can_send = excluded.can_send, can_story = excluded.can_story, can_video = excluded.can_video,
  can_group_call = excluded.can_group_call, can_moderate = excluded.can_moderate,
  can_invite = excluded.can_invite, can_broadcast = excluded.can_broadcast,
  deny_send = excluded.deny_send, deny_story = excluded.deny_story,
  deny_video = excluded.deny_video, deny_group_call = excluded.deny_group_call,
  hidden = excluded.hidden, staff = excluded.staff;

-- ---------------------------------------------------------------- reading roles

create or replace function roles_catalog()
returns jsonb language sql stable security definer set search_path = public, extensions as $$
  select coalesce((select jsonb_agg(row_to_json(r) order by r.grp, r.rank desc, r.label) from roles r), '[]'::jsonb);
$$;

create or replace function roles_for(p_user uuid)
returns jsonb language sql stable security definer set search_path = public, extensions as $$
  select coalesce((select jsonb_agg(jsonb_build_object('key', r.key, 'label', r.label, 'emoji', r.emoji, 'color', r.color)
                                   order by r.rank desc)
                     from user_roles ur join roles r on r.key = ur.role
                    where ur.user_id = p_user and (ur.expires_at is null or ur.expires_at > now())), '[]'::jsonb);
$$;

-- effective permissions: base allows, a deny role wins, an owner wins over both
create or replace function caps_for(p_user uuid)
returns jsonb language sql stable security definer set search_path = public, extensions as $$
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
$$;

-- ---------------------------------------------------------------- the owner's side

create or replace function owner_roles(p_session uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

create or replace function owner_user_roles(p_session uuid, p_user uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session);
  return jsonb_build_object(
    'roles', coalesce((select jsonb_agg(ur.role order by ur.role) from user_roles ur
                        where ur.user_id = p_user and (ur.expires_at is null or ur.expires_at > now())), '[]'::jsonb),
    'caps', caps_for(p_user)
  );
end $$;

create or replace function owner_grant_role(p_session uuid, p_user uuid, p_role text, p_days int default null)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

create or replace function owner_revoke_role(p_session uuid, p_user uuid, p_role text)
returns boolean language plpgsql security definer set search_path = public, extensions as $$
begin
  perform owner_guard(p_session, true);
  delete from user_roles where user_id = p_user and role = p_role;
  perform owner_log('revoke_role', p_user::text, jsonb_build_object('role', p_role));
  return true;
end $$;

create or replace function owner_role_holders(p_session uuid, p_role text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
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
end $$;

-- ---------------------------------------------------------------- gates

create or replace function guard_caps()
returns trigger language plpgsql security definer set search_path = public, extensions as $$
declare cap text := tg_argv[0]; uid uuid; c jsonb;
begin
  /* only touch the column this table actually has: a CASE referenced every
     branch, so messages were asked for started_by and every send failed */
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
end $$;

drop trigger if exists guard_caps_send on messages;
create trigger guard_caps_send before insert on messages for each row execute function guard_caps('send');

drop trigger if exists guard_caps_story on stories;
create trigger guard_caps_story before insert on stories for each row execute function guard_caps('story');

drop trigger if exists guard_caps_video on videos;
create trigger guard_caps_video before insert on videos for each row execute function guard_caps('video');

drop trigger if exists guard_caps_group_call on group_calls;
create trigger guard_caps_group_call before insert on group_calls for each row execute function guard_caps('group_call');

-- ---------------------------------------------------------------- grants
grant execute on function roles_catalog() to anon, authenticated;
grant execute on function roles_for(uuid) to anon, authenticated;
grant execute on function caps_for(uuid) to authenticated;
grant execute on function owner_roles(uuid) to authenticated;
grant execute on function owner_user_roles(uuid, uuid) to authenticated;
grant execute on function owner_grant_role(uuid, uuid, text, int) to authenticated;
grant execute on function owner_revoke_role(uuid, uuid, text) to authenticated;
grant execute on function owner_role_holders(uuid, text) to authenticated;
