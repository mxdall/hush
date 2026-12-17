# Hush for Android

A native Android client for Hush, written in Kotlin with Jetpack Compose against
the same Supabase project as the web client (https://mxdall.github.io/hush/) and
the iOS app in `ios/` of the Hush repo. Same accounts, same messages, same rows.
This is not a WebView wrapper.

Last build handed over: **1.13.0, versionCode 33**. Delivered through the in-app
updater (`Check for updates` in the You tab) against
`https://github.com/mxdall/hush/releases/download/android/android.json`.

**Shipping is frozen** by the owner until the new Hush is finished and approved.
Build and test locally, but do not publish an APK and do not change
`android.json` without an explicit go-ahead.

## Building

Requires JDK 17 and the Android SDK (platform 34, build-tools 34.0.0). The
Gradle wrapper pins Gradle 8.7, so no separate Gradle install is needed:

    ./gradlew :app:compileReleaseKotlin
    ./gradlew :app:assembleRelease

Output: `app/build/outputs/apk/release/app-release.apk`. It is arm64-v8a only
and R8-shrunk, which keeps it around 8.6 MB; a four-ABI debug build is about
64 MB.

On the original build box the toolchain lives outside the project and there is
only 2 GB of RAM with a one-minute-per-call limit, so `build.sh` points Gradle
at it and the build is run in two steps (compile, then package); a single
`assembleRelease` call gets killed part way and the second call finishes the
packaging from cache:

    bash build.sh :app:compileReleaseKotlin
    bash build.sh :app:assembleRelease

    /tmp/toolchain/jdk-17.0.21.1+2   Temurin JDK 17
    /tmp/toolchain/android-sdk       SDK: platforms;android-34, build-tools;34.0.0
    /tmp/toolchain/gradle-8.7        Gradle 8.7 (only used by build.sh)

`gradle.properties` caps the JVM heap at 1 GB and runs one worker, which is what
fits on that box. On a normal machine raise `org.gradle.jvmargs` and drop
`org.gradle.workers.max=1`. `proguard-rules.pro` must keep `-dontoptimize`;
without it R8 exceeds the memory cap.

### Signing

Signing material is deliberately not in version control. Copy
`keystore.properties.example` to `keystore.properties` and fill it in:

    storeFile=hush-debug.keystore
    storePassword=...
    keyAlias=androiddebugkey
    keyPassword=...

`storeFile` is relative to the repository root. Without `keystore.properties` the
build still compiles and produces an unsigned APK, so a fresh clone is usable.

The keystore is the key that signs **every** update, so losing it means existing
installs can never be updated in place - they would have to be uninstalled first.
Certificate SHA-256 of the key used through 1.13.0:
`b623a8d7d275237f8a5aa4d46325e5c9b3d6f220fe64e14186a41eb6fdf91892`.
Back the keystore up somewhere safe outside the repo.

The keystore from the earlier wrapper build was not on the box when this project
started, so an APK from this project will not install over that wrapper: the old
app has to be uninstalled once.

### Releasing through the in-app updater

The app reads one JSON file and compares `versionCode` with its own:

    https://github.com/mxdall/hush/releases/download/android/android.json

    {"versionCode":33,"versionName":"1.13.0",
     "apkUrl":"https://github.com/mxdall/hush/releases/download/android/Hush-1.13.0.apk"}

To ship: bump `versionCode` and `versionName` in `app/build.gradle.kts`, build,
upload the APK as a release asset, then point `android.json` at it. Publishing
happens outside this project; this repo only produces the APK. Verify what is
actually served, not what was uploaded:

    curl -sL https://github.com/mxdall/hush/releases/download/android/android.json
    aapt2 dump badging app-release.apk | head -1        # versionCode, versionName
    md5sum app-release.apk                              # must match the download
    apksigner verify --print-certs app-release.apk      # must be the same signer

## Layout

    app/src/main/java/com/mxdall/hush/
      MainActivity.kt        Compose host, Google OAuth redirect handling
      HushApp.kt             Application entry
      CallService.kt         foreground service for an ongoing call (mic/camera)
      ProjectionService.kt   foreground service for screen sharing
      HushService.kt         keeps the process alive for realtime and calls
      core/
        Api.kt               Supabase REST, storage, auth (mirrors ios/Hush/API.swift)
        Realtime.kt          Supabase Realtime websocket: message inserts and group_channels
        CallChannel.kt       Realtime broadcast channel for call signalling
        Calls.kt             WebRTC peer connection, audio route, camera, screen share
        GroupCall.kt         mesh group calls (voice and video)
        Session.kt           all app state, polling, outbox, offline cache, calls, videos,
                             channels, streaks, announcements and notices
        Store.kt             JSON-file cache: session, chats, threads, outbox, seen counters
        Models.kt            Profile, Friendship, Message, Presence, Group, Channel, VideoItem, ...
        Updater.kt           reads android.json and reports Newer / Current / Failed
        Theme.kt             the web's 14 palettes and accent mixing
        Dates.kt             ISO timestamp parsing and the web's date labels
        Notifier.kt          notifications and the call channel
        Audio.kt             ringtones and the audio route
        Hush.kt              process-wide holder for the Session
      ui/
        HushRoot.kt          boot / signed-out / signed-in, bottom bar, notices, wave, call overlay
        SignInScreen.kt      sign in, sign up, Continue with Google
        ChatListScreen.kt    chats, groups, announcements, the owner bar, the streak chip
        ChatScreen.kt        thread, bubbles, composer, reactions, attachments, gestures
        ChatBackgrounds.kt   the web's CHAT_BGS list and the background sheet
        Voice.kt             voice note recorder and waveform player
        Groups.kt            new group sheet, group chat, channel strip, pins, channel permissions
        CallScreen.kt        call UI, floating bar, incoming call sheet
        GroupCallScreen.kt   group call grid
        CameraScreen.kt      camera-first capture, photo and 30 s video
        VideosScreen.kt      video feed, likes, saves, posting, the owner's controls on a post
        FriendsScreen.kt     requests, search, friends
        EditProfileScreen.kt profile editing
        ProfileSheet.kt      someone else's profile, role badges
        SettingsSheet.kt     settings
        YouScreen.kt         profile, invite link, themes, diagnostics, updater, sign out
        Components.kt        avatar, fields, buttons, banners, the streak pulse
        Style.kt             the design layer: glass cards, hairlines, spotlight, pills, sheets

## Design

The look follows the dark component-library reference: true black grounds (dark
themes blend 50 percent into black), glass panels with a one pixel hairline and a
soft top light, light rays behind the sign in mark and the audio call avatar,
small tight pills, and small uppercase kickers over big tight-tracked titles.
`ui/Style.kt` holds GlassCard, SheetSurface, Spotlight, Kicker, Pill and Hairline;
everything else uses those rather than one-off surfaces.

## What the app does

- Sign in with username and password (`<username>@hush.local` on GoTrue), sign up
  with a separate display name, Continue with Google through Supabase's OAuth
  endpoint in a Custom Tab returning on `hush://auth-callback`.
- Chats list: groups and friends ordered by last message, avatar, presence dot,
  unread dot, relative time, streak chip.
- Chat: bubbles with the web's asymmetric tail, day separators, reply quoting,
  reaction chips, photo, file, video and voice note sending, typing indicator,
  Sent / Seen / Failed with the server's own reason and tap to retry, swipe to
  quote, long press for the reaction picker, disappearing-message timer,
  mute and archive.
- Groups: create, chat, leave; channels inside a group with unread counts, a
  channel strip that follows realtime, per-channel pins and per-channel
  permissions (locked channels, read-only channels, the role picker from
  `roles_catalog`); group voice and video calls over a WebRTC mesh.
- Stories: strip, viewer, audience, delete, who watched.
- Videos: feed, play, like, save, post, and the owner's own controls on a post -
  feature it to the top of the feed, pin it, change who can see it, remove it.
  Feed order is featured, then pinned, then newest.
- Streaks: read from the `chat_streaks` view only, never counted on the device.
  Shown in the chat list and the thread header, with a pulse when the count goes
  up, and named as broken when the view stops returning the row.
- Owner broadcasts: the announcement bar and the full-screen wave from
  `owner_shouts`, the dismissible pill from `app_public_state.announcements`, and
  per-user notices from `my_notices` marked seen through `notices_seen`.
- Maintenance: a full-screen pause when `app_public_state` reports Android under
  maintenance. Feature flags: `flags.stories === false` hides the stories strip.
- Profile: display name, emoji avatar, avatar photo, accent, bio, pronouns, link,
  ring style, banner style, role badges.
- Themes: all 14 palettes. Chat backgrounds: all 18 from the web plus a photo.
- Calls: WebRTC voice and video over the same signalling as the web and iOS
  clients, with mute, audio route, camera toggle, in-app screen sharing, an
  incoming call sheet, a minimised floating bar, missed-call entries.
- Offline: the last known chats and threads are read from disk before the first
  frame; messages written offline queue in an outbox and go out when the network
  returns or on the 15-second retry.
- Updater: `Check for updates` reads `android.json` and offers the new APK.

## Performance notes

The app polls rather than relying only on the socket, so the cost of a poll
matters on a 2 GB phone:

- The chats poll runs every 5 s. Messages are fetched incrementally
  (`created_at=gte.<newest held>`) with a full 400-row sweep every 30 ticks;
  friendships every 6th tick; profiles only for people not already known, with a
  full refresh every 60 ticks.
- The open thread polls every 4 s while the realtime socket is up, 2 s when it is
  not.
- The offline cache is only rewritten when what would be written changed.
- Avatars decode at the size they are drawn (a 44 dp circle used to decode the
  full uploaded photo).
- The You tab shows requests, kilobytes received and the last poll duration since
  launch, which is how the next round should be judged.

## What has not been run

Nothing here has been launched on a real device or emulator: the build box has no
KVM, no emulator image and 2 GB of RAM. The APK builds, is signed, and its
manifest, package name, SDK levels and native ABIs were checked with `aapt2` and
`apksigner`. No screen has been seen running, no tap has been made, no message
sent, no voice note recorded and no call placed through the app. Treat every
screen as unverified until someone runs it.

## Building in CI (unsigned)

`.github/workflows/android-release.yml` builds the release APK on ubuntu-latest with JDK 17 and the
Android SDK 34, R8 and resource shrinking on, and uploads the APK as an artifact. It signs nothing:
a checkout without `keystore.properties` produces an unsigned APK, which is then signed wherever the
key lives with `apksigner`. The key is never a repository secret.

    $ANDROID_HOME/build-tools/34.0.0/zipalign -p -f 4 app-release-unsigned.apk aligned.apk
    $ANDROID_HOME/build-tools/34.0.0/apksigner sign --ks <keystore> --ks-key-alias <alias> \
        --out Hush.apk aligned.apk
    $ANDROID_HOME/build-tools/34.0.0/apksigner verify --print-certs Hush.apk
