# Build history

Reconstructed from the delivery reports sent as each build went out. The early
1.0.x builds predate the versionCode/versionName pair being recorded here, so
their detail is thinner. Every entry was built, signed and inspected; none of
them has been run on a device or emulator.

| version | code | what landed |
| --- | --- | --- |
| 1.13.0 | 33 | Performance round two: incremental message fetch with a full sweep every 30 ticks, profiles fetched only when unknown, friendships every 6th tick, cache written only on change, thread poll 4 s with the socket up, avatars decoded at draw size, and a Network row in the You tab. |
| 1.12.0 | 32 | Fix: the broken-streak marker no longer fires before the `chat_streaks` view has answered, so a cold or offline launch cannot claim every streak broke. |
| 1.11.0 | 31 | Streaks: chat list and thread header from the `chat_streaks` view, a pulse when the count goes up, and "N broken" when the view stops returning the row. |
| 1.10.0 | 30 | Owner broadcasts from `owner_shouts`: the announcement bar (polled every 20 s) and the full-screen wave, shown once per wave row and only while under three minutes old. |
| 1.9.0 | 29 | Per-channel pins with a pinned bar and an unpin sheet; per-channel permissions with lock icons, a read-only composer and the role picker from `roles_catalog`; owner controls on your own video post (feature, pin, audience, remove) and featured/pinned/newest feed order. |
| 1.8.0 | 28 | Announcement pill from `app_public_state`, notices from `my_notices` as a bottom card marked seen through `notices_seen`, Android-only maintenance screen, stories strip honouring the feature flag, channel strip following realtime on `group_channels`. |
| 1.7.0 | 27 | Video snaps in the camera (photo/video switch, 30 s cap with sound, loop preview, send to a chat or a story), per-channel unread badges, the composer naming its destination channel. |
| 1.6.0 | 24 | Composer disappearing-message timer writing `chat_prefs`, and channels inside groups: strip with counts, open, post, create, rename, delete. Voice channels display only. |
| 1.5.0 | 23 | Camera-first capture with swipe between chats and camera, flip, shutter, then send to a chat or post to a story (CameraX, about 700 KB). |
| 1.4.x | 20-22 | Performance round one, crash recorder shown in the You tab, role badges on the profile sheet via `roles_all()`. |
| 1.3.9 | 21 | In-app updater against `android.json`, three states: Newer, Current, Failed. |
| 1.3.8 | 19 | Group calling: voice and video mesh over WebRTC with an incoming group call sheet. |
| 1.0.x-1.3.x | - | The foundation: sign in and sign up, Continue with Google, chats list, threads with Sent/Seen/Failed and retry, reactions, replies, attachments, voice notes, friends, groups, stories, calls, themes, chat backgrounds, offline cache and outbox. |

## Known gaps

- Voice channels in a group are display only; tapping one does not join anything.
- Nothing in this project has ever run on a device or emulator (no KVM on the
  build box), so every screen is unverified.
- The `chat_streaks` view's SQL lives only in the database, not in this repo, so
  the streak rule is documented from the web and iOS clients' own comments:
  consecutive days where both people wrote, a row only while the streak is alive.
