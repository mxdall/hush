-- Hush live database schema, dumped from the Supabase project qgdicbumwnqahjxunlma
-- on 2026-12-16 (EET) by the STEP 0 audit. Generated from pg_catalog, not hand written.

CREATE EXTENSION IF NOT EXISTS plpgsql WITH SCHEMA pg_catalog;
CREATE EXTENSION IF NOT EXISTS pg_stat_statements WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS "uuid-ossp" WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS supabase_vault WITH SCHEMA vault;
CREATE EXTENSION IF NOT EXISTS pg_net WITH SCHEMA public;

CREATE SEQUENCE IF NOT EXISTS public.owner_audit_id_seq;

CREATE TABLE public.app_config (
  platform text NOT NULL,
  min_version text,
  latest_version text,
  maintenance boolean NOT NULL DEFAULT false,
  message text,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.blocked_ips (
  ip text NOT NULL,
  reason text,
  at timestamp with time zone NOT NULL DEFAULT now(),
  by uuid
);

CREATE TABLE public.blocked_words (
  word text NOT NULL,
  added_at timestamp with time zone NOT NULL DEFAULT now(),
  added_by uuid,
  severity text NOT NULL DEFAULT 'block'::text,
  auto_action text
);

CREATE TABLE public.blocks (
  blocker uuid NOT NULL,
  blocked uuid NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.calls (
  id uuid NOT NULL,
  caller uuid NOT NULL,
  callee uuid NOT NULL,
  kind text NOT NULL DEFAULT 'audio'::text,
  status text NOT NULL DEFAULT 'ringing'::text,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.chat_prefs (
  user_id uuid NOT NULL,
  peer uuid NOT NULL,
  muted_until timestamp with time zone,
  archived_at timestamp with time zone,
  disappear_seconds integer,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.chat_themes (
  owner uuid NOT NULL,
  peer uuid NOT NULL,
  theme text NOT NULL
);

CREATE TABLE public.comments (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  video_id uuid NOT NULL,
  user_id uuid NOT NULL,
  body text NOT NULL,
  hidden boolean NOT NULL DEFAULT false,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.comments_off (
  user_id uuid NOT NULL,
  until timestamp with time zone,
  reason text
);

CREATE TABLE public.error_log (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  at timestamp with time zone NOT NULL DEFAULT now(),
  user_id uuid,
  where_at text,
  message text,
  detail text,
  platform text
);

CREATE TABLE public.feature_flags (
  key text NOT NULL,
  enabled boolean NOT NULL DEFAULT false,
  note text,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.friendships (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  requester uuid NOT NULL,
  addressee uuid NOT NULL,
  status text NOT NULL DEFAULT 'pending'::text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  responded_at timestamp with time zone
);

CREATE TABLE public.group_call_members (
  call_id uuid NOT NULL,
  user_id uuid NOT NULL,
  status text NOT NULL DEFAULT 'invited'::text,
  joined_at timestamp with time zone
);

CREATE TABLE public.group_calls (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL,
  started_by uuid NOT NULL,
  kind text NOT NULL DEFAULT 'audio'::text,
  status text NOT NULL DEFAULT 'ringing'::text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  ended_at timestamp with time zone
);

CREATE TABLE public.group_channel_perms (
  channel_id uuid NOT NULL,
  role text NOT NULL,
  can_read boolean NOT NULL DEFAULT true,
  can_post boolean NOT NULL DEFAULT true
);

CREATE TABLE public.group_channels (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL,
  name text NOT NULL,
  kind text NOT NULL DEFAULT 'text'::text,
  "position" integer NOT NULL DEFAULT 0,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  created_by uuid
);

CREATE TABLE public.group_members (
  group_id uuid NOT NULL,
  user_id uuid NOT NULL,
  joined_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.group_messages (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL,
  sender uuid NOT NULL,
  body text,
  attachment_url text,
  attachment_type text,
  attachment_meta jsonb,
  reply_to uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  channel_id uuid,
  pinned boolean NOT NULL DEFAULT false,
  pinned_by uuid,
  pinned_at timestamp with time zone
);

CREATE TABLE public.groups (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  name text NOT NULL,
  emoji text DEFAULT '👥'::text,
  created_by uuid NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  locked boolean NOT NULL DEFAULT false,
  archived boolean NOT NULL DEFAULT false
);

CREATE TABLE public.invite_codes (
  code text NOT NULL,
  max_uses integer NOT NULL DEFAULT 1,
  uses integer NOT NULL DEFAULT 0,
  expires_at timestamp with time zone,
  created_by uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  revoked boolean NOT NULL DEFAULT false,
  batch text
);

CREATE TABLE public.message_marks (
  message_id uuid NOT NULL,
  user_id uuid NOT NULL,
  kind text NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.message_reactions (
  message_id uuid NOT NULL,
  user_id uuid NOT NULL,
  emoji text NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.messages (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  sender uuid NOT NULL,
  recipient uuid NOT NULL,
  body text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  attachment_url text,
  attachment_type text,
  attachment_meta jsonb,
  reply_to uuid,
  seen_at timestamp with time zone,
  edited_at timestamp with time zone,
  deleted_at timestamp with time zone,
  expires_at timestamp with time zone,
  forwarded_from text
);

CREATE TABLE public.nicknames (
  owner uuid NOT NULL,
  peer uuid NOT NULL,
  nickname text NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.notices (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL,
  body text NOT NULL,
  kind text NOT NULL DEFAULT 'notice'::text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  seen_at timestamp with time zone
);

CREATE TABLE public.owner_audit (
  id bigint NOT NULL DEFAULT nextval('owner_audit_id_seq'::regclass),
  at timestamp with time zone NOT NULL DEFAULT now(),
  actor uuid,
  action text NOT NULL,
  target text,
  detail jsonb
);

CREATE TABLE public.owner_secret (
  id integer NOT NULL DEFAULT 1,
  pass_hash text NOT NULL,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.owner_sessions (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  expires_at timestamp with time zone NOT NULL,
  device text,
  revoked boolean NOT NULL DEFAULT false
);

CREATE TABLE public.owner_settings (
  key text NOT NULL,
  value text,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.owner_shouts (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  kind text NOT NULL,
  body text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  active boolean NOT NULL DEFAULT true
);

CREATE TABLE public.presence (
  user_id uuid NOT NULL,
  last_seen timestamp with time zone NOT NULL DEFAULT now(),
  visible boolean NOT NULL DEFAULT true
);

CREATE TABLE public.profile_migrations (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  old_id uuid NOT NULL,
  new_id uuid NOT NULL,
  kind text NOT NULL DEFAULT 'merge'::text,
  snapshot jsonb NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.profiles (
  id uuid NOT NULL,
  username text NOT NULL,
  display_name text,
  bio text NOT NULL DEFAULT ''::text,
  pronouns text NOT NULL DEFAULT ''::text,
  link text NOT NULL DEFAULT ''::text,
  accent text NOT NULL DEFAULT '#6f7cff'::text,
  avatar_emoji text NOT NULL DEFAULT '🙂'::text,
  avatar_url text,
  banner_url text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  updated_at timestamp with time zone NOT NULL DEFAULT now(),
  presence text NOT NULL DEFAULT 'online'::text,
  ring text NOT NULL DEFAULT 'none'::text,
  banner_style text NOT NULL DEFAULT 'aurora'::text,
  app_theme text NOT NULL DEFAULT 'midnight'::text,
  role text NOT NULL DEFAULT 'member'::text,
  email text,
  mood text,
  banned boolean NOT NULL DEFAULT false,
  badge text,
  ban_reason text,
  banned_at timestamp with time zone
);

CREATE TABLE public.push_subs (
  endpoint text NOT NULL,
  user_id uuid NOT NULL,
  p256dh text NOT NULL,
  auth text NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.rate_limits (
  user_id uuid NOT NULL,
  per_minute integer NOT NULL DEFAULT 60,
  note text,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.recovery_codes (
  user_id uuid NOT NULL,
  code_hash text NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  used_at timestamp with time zone
);

CREATE TABLE public.reports (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  reporter uuid NOT NULL,
  video_id uuid,
  reason text NOT NULL DEFAULT 'video'::text,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.roles (
  key text NOT NULL,
  label text NOT NULL,
  emoji text,
  grp text NOT NULL,
  color text,
  rank integer NOT NULL DEFAULT 0,
  note text,
  can_send boolean NOT NULL DEFAULT true,
  can_story boolean NOT NULL DEFAULT true,
  can_video boolean NOT NULL DEFAULT true,
  can_group_call boolean NOT NULL DEFAULT true,
  can_moderate boolean NOT NULL DEFAULT false,
  can_invite boolean NOT NULL DEFAULT false,
  can_broadcast boolean NOT NULL DEFAULT false,
  deny_send boolean NOT NULL DEFAULT false,
  deny_story boolean NOT NULL DEFAULT false,
  deny_video boolean NOT NULL DEFAULT false,
  deny_group_call boolean NOT NULL DEFAULT false,
  hidden boolean NOT NULL DEFAULT false,
  staff boolean NOT NULL DEFAULT false
);

CREATE TABLE public.scheduled_messages (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL,
  body text NOT NULL,
  at timestamp with time zone NOT NULL,
  done boolean NOT NULL DEFAULT false,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.scheduled_shouts (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  body text NOT NULL,
  kind text NOT NULL DEFAULT 'notice'::text,
  at timestamp with time zone NOT NULL,
  done boolean NOT NULL DEFAULT false,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.stickers (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  owner uuid NOT NULL,
  url text NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.stories (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  owner uuid NOT NULL,
  kind text NOT NULL DEFAULT 'image'::text,
  media_url text NOT NULL,
  caption text,
  audience text NOT NULL DEFAULT 'friends'::text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  expires_at timestamp with time zone NOT NULL DEFAULT (now() + '24:00:00'::interval)
);

CREATE TABLE public.story_views (
  story_id uuid NOT NULL,
  viewer uuid NOT NULL,
  seen_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.strikes (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL,
  reason text,
  by uuid,
  at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.templates (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  label text NOT NULL,
  body text NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.typing (
  user_id uuid NOT NULL,
  peer_id uuid NOT NULL,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.user_flags (
  user_id uuid NOT NULL,
  key text NOT NULL,
  enabled boolean NOT NULL,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.user_notes (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL,
  body text NOT NULL,
  by uuid,
  at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.user_roles (
  user_id uuid NOT NULL,
  role text NOT NULL,
  granted_by uuid,
  granted_at timestamp with time zone NOT NULL DEFAULT now(),
  expires_at timestamp with time zone
);

CREATE TABLE public.video_likes (
  video_id uuid NOT NULL,
  user_id uuid NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.video_saves (
  video_id uuid NOT NULL,
  user_id uuid NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.video_shares (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  video_id uuid NOT NULL,
  user_id uuid NOT NULL,
  created_at timestamp with time zone NOT NULL DEFAULT now()
);

CREATE TABLE public.videos (
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  owner uuid NOT NULL,
  video_url text NOT NULL,
  poster_url text,
  caption text,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  audience text NOT NULL DEFAULT 'everyone'::text,
  pinned boolean NOT NULL DEFAULT false,
  featured boolean NOT NULL DEFAULT false
);
