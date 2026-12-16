-- Hush live database schema, dumped from the Supabase project qgdicbumwnqahjxunlma
-- on 2026-12-16 (EET) by the STEP 0 audit. Generated from pg_catalog, not hand written.

CREATE OR REPLACE VIEW public.chat_streaks AS
 WITH d AS (
         SELECT LEAST(m.sender, m.recipient) AS a,
            GREATEST(m.sender, m.recipient) AS b,
            ((m.created_at AT TIME ZONE 'Africa/Cairo'::text))::date AS day,
            bool_or((m.sender = LEAST(m.sender, m.recipient))) AS a_sent,
            bool_or((m.sender = GREATEST(m.sender, m.recipient))) AS b_sent
           FROM messages m
          WHERE ((m.deleted_at IS NULL) AND (m.sender IS NOT NULL) AND (m.recipient IS NOT NULL))
          GROUP BY LEAST(m.sender, m.recipient), GREATEST(m.sender, m.recipient), (((m.created_at AT TIME ZONE 'Africa/Cairo'::text))::date)
        ), bothdays AS (
         SELECT d.a,
            d.b,
            d.day
           FROM d
          WHERE (d.a_sent AND d.b_sent)
        ), runs AS (
         SELECT bothdays.a,
            bothdays.b,
            bothdays.day,
            (bothdays.day - (row_number() OVER (PARTITION BY bothdays.a, bothdays.b ORDER BY bothdays.day))::integer) AS grp
           FROM bothdays
        ), agg AS (
         SELECT runs.a,
            runs.b,
            runs.grp,
            (count(*))::integer AS count,
            max(runs.day) AS last_day
           FROM runs
          GROUP BY runs.a, runs.b, runs.grp
        )
 SELECT a AS user_a,
    b AS user_b,
    count,
    last_day,
    (last_day = ((now() AT TIME ZONE 'Africa/Cairo'::text))::date) AS counted_today
   FROM agg
  WHERE (last_day >= (((now() AT TIME ZONE 'Africa/Cairo'::text))::date - 1));;
