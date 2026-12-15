-- Every function in this schema was reachable by an anonymous caller.
--
-- Postgres grants EXECUTE on a new function to PUBLIC. Granting it to
-- authenticated as well does not take the PUBLIC grant away, so "grant execute
-- ... to authenticated" left every one of these functions callable with the
-- publishable key and no session at all. group_channels_for proved it: an
-- anonymous POST returned a group's channel names, counts and lock state.
--
-- The rule now: nothing in public is callable by anon except the handful of
-- functions a signed-out visitor genuinely needs, and everything else is
-- granted to authenticated explicitly. Functions that check auth.uid() or
-- owner_guard() themselves keep doing that; this only closes the door in front
-- of them.

-- The keep list: what the signed-out page and the sign-up form use.
--   app_public_state   announcements, feature flags, platform minimums
--   username_available the sign-up form asks before creating the account
--   roles_all          role badges for profile cards, all users in one call
--   roles_catalog      the role catalog, labels and colours only
--   flag_on            one feature flag by key
do $$
declare f record;
begin
  for f in
    select p.oid, p.proname, pg_get_function_identity_arguments(p.oid) as args
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.prokind = 'f'
       and p.proname not in ('app_public_state', 'username_available', 'roles_all', 'roles_catalog', 'flag_on')
  loop
    execute format('revoke all on function public.%I(%s) from public', f.proname, f.args);
    execute format('revoke all on function public.%I(%s) from anon', f.proname, f.args);
  end loop;
end $$;

-- Everything a signed-in client calls. Triggers and helpers are included: a
-- signed-in caller reaching them does no harm, and leaving them granted keeps
-- this list honest rather than clever.
do $$
declare f record;
begin
  for f in
    select p.oid, p.proname, pg_get_function_identity_arguments(p.oid) as args
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.prokind = 'f'
       and p.proname not in ('merge_profiles')
  loop
    execute format('grant execute on function public.%I(%s) to authenticated', f.proname, f.args);
  end loop;
end $$;

-- merge_profiles rewrites profile rows and deletes one of them, and it checked
-- nothing about the caller. An anonymous POST to it returned 204, which means
-- an attacker with the publishable key could have merged and deleted profiles.
-- Nothing in either client calls it; it is a migration helper, so it is now
-- service-role only.
revoke all on function public.merge_profiles(uuid, uuid) from public, anon, authenticated;

-- The signed-out keep list, stated again so a later revoke cannot take it away.
grant execute on function public.app_public_state() to anon, authenticated;
grant execute on function public.username_available(text) to anon, authenticated;
grant execute on function public.roles_all() to anon, authenticated;
grant execute on function public.roles_catalog() to anon, authenticated;
grant execute on function public.flag_on(text) to anon, authenticated;
