-- The streak rule, in the database and now in the repo too.
--
-- This view existed only in the live database, which means it could drift from
-- what the clients show and nobody would see it in a review. This file is the
-- live definition, copied out unchanged.
--
-- The rule: for each pair, a day counts when BOTH people sent at least one
-- message that day, deleted messages excluded, and a day is a UTC calendar day
-- (created_at AT TIME ZONE 'utc', then the date). Consecutive counted days form
-- a run; the view returns a pair's run only while its last day is today or
-- yesterday, so a streak that missed a whole day disappears. count is the
-- length of that run, and counted_today says whether the run includes today.
--
-- security_invoker=true is load bearing: without it the view would run as its
-- owner and hand any signed-in account every pair's streak. With it, the
-- messages row level security applies and a caller only ever sees pairs they
-- are part of.

create or replace view public.chat_streaks
with (security_invoker = true) as
WITH d AS (
         SELECT LEAST(messages.sender, messages.recipient) AS a,
            GREATEST(messages.sender, messages.recipient) AS b,
            (messages.created_at AT TIME ZONE 'utc'::text)::date AS day,
            bool_or(messages.sender = LEAST(messages.sender, messages.recipient)) AS a_sent,
            bool_or(messages.sender = GREATEST(messages.sender, messages.recipient)) AS b_sent
           FROM messages
          WHERE messages.deleted_at IS NULL AND messages.sender IS NOT NULL AND messages.recipient IS NOT NULL
          GROUP BY (LEAST(messages.sender, messages.recipient)), (GREATEST(messages.sender, messages.recipient)), ((messages.created_at AT TIME ZONE 'utc'::text)::date)
        ), bothdays AS (
         SELECT d.a,
            d.b,
            d.day
           FROM d
          WHERE d.a_sent AND d.b_sent
        ), runs AS (
         SELECT bothdays.a,
            bothdays.b,
            bothdays.day,
            bothdays.day - row_number() OVER (PARTITION BY bothdays.a, bothdays.b ORDER BY bothdays.day)::integer AS grp
           FROM bothdays
        ), agg AS (
         SELECT runs.a,
            runs.b,
            runs.grp,
            count(*)::integer AS count,
            max(runs.day) AS last_day
           FROM runs
          GROUP BY runs.a, runs.b, runs.grp
        )
 SELECT a AS user_a,
    b AS user_b,
    count,
    last_day,
    last_day = CURRENT_DATE AS counted_today
   FROM agg
  WHERE last_day >= (CURRENT_DATE - 1);

grant select on public.chat_streaks to authenticated;
