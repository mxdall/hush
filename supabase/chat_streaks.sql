-- The streak rule, in the database and now in the repo too.
--
-- This view existed only in the live database, which means it could drift from
-- what the clients show and nobody would see it in a review. This file is the
-- live definition.
--
-- The rule: for each pair, a day counts when BOTH people sent at least one
-- message that day, deleted messages excluded, and a day is a calendar day in
-- Africa/Cairo. Consecutive counted days form a run; the view returns a pair's
-- run only while its last day is today or yesterday, so a streak that missed a
-- whole day disappears. count is the length of that run, and counted_today says
-- whether the run includes today.
--
-- The days used to be UTC. For a user in Cairo that put anything sent between
-- midnight and 2am on the previous day, so a message written "today" greyed the
-- flame as if today were uncounted. The app is for Egyptian users, so the day
-- is Cairo's now, and "today" is Cairo's too: CURRENT_DATE follows the session's
-- timezone, which is UTC on the pooler, so it cannot be used here.
--
-- security_invoker=true is load bearing: without it the view would run as its
-- owner and hand any signed-in account every pair's streak. With it, the
-- messages row level security applies and a caller only ever sees pairs they
-- are part of.

create or replace view public.chat_streaks
with (security_invoker = true) as
with d as (
  select least(m.sender, m.recipient) as a,
         greatest(m.sender, m.recipient) as b,
         (m.created_at at time zone 'Africa/Cairo')::date as day,
         bool_or(m.sender = least(m.sender, m.recipient)) as a_sent,
         bool_or(m.sender = greatest(m.sender, m.recipient)) as b_sent
    from public.messages m
   where m.deleted_at is null
     and m.sender is not null
     and m.recipient is not null
   group by 1, 2, 3
), bothdays as (
  select a, b, day from d where a_sent and b_sent
), runs as (
  select a, b, day,
         day - (row_number() over (partition by a, b order by day))::integer as grp
    from bothdays
), agg as (
  select a, b, grp, count(*)::integer as count, max(day) as last_day
    from runs
   group by a, b, grp
)
select a as user_a,
       b as user_b,
       count,
       last_day,
       (last_day = (now() at time zone 'Africa/Cairo')::date) as counted_today
  from agg
 where last_day >= ((now() at time zone 'Africa/Cairo')::date - 1);

grant select on public.chat_streaks to authenticated;
