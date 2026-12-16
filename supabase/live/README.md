# Hush live database schema

This folder is the real database, written out as SQL. Before this, most of the
schema existed only inside the Supabase project: the older files in `supabase/`
cover the owner console, channels and streaks, and nothing else.

Dumped from project `qgdicbumwnqahjxunlma` on 16 December 2026 by reading
Postgres itself (`pg_catalog`, `information_schema`, `pg_get_functiondef`),
not written by hand. Nothing in here is data: no accounts, no messages, no
media.

Apply in this order on an empty database:

| file | what it holds |
| --- | --- |
| `00_tables.sql` | extensions, sequences, and the 53 tables with their columns, types, defaults and nullability |
| `01_constraints.sql` | primary keys, unique keys, foreign keys, check constraints |
| `02_indexes.sql` | every non-primary index |
| `03_views.sql` | the `chat_streaks` view |
| `04_functions.sql` | all 161 functions, including the owner console and the guards (rate limits, blocked words, invite-only signup, channel permissions, account caps) |
| `05_triggers.sql` | the 19 triggers that call those guards |
| `06_policies.sql` | row level security policies |
| `07_grants.sql` | table grants for `anon`, `authenticated` and `service_role` |

Two things this dump cannot carry, because they live outside the `public` schema:
Supabase Auth's own tables (`auth.users`, `auth.identities`; accounts and their
password hashes) and Storage's `storage.objects` (the files in the `media`
bucket). Both were captured separately in the data backup that came with it.

Restoring a working copy means: run these files, then recreate the accounts and
the storage objects from that backup.
