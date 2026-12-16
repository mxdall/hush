# Hush iOS wrapper

The web client in a WKWebView, built to sit in place of the old iOS app.

- Bundle identifier com.mxdall.hush, version 2.0.1 (build 35). The team is set
  in Xcode; nothing here chooses a signing identity.
- The page loads from https://mxdall.github.io/hush-app/ so its origin is the
  real one and localStorage, the service worker and the backend session behave
  as they do in Safari. With no network the bundled copy in Hush/web opens
  instead, so the app still starts.
- Mic and camera are granted to the page without a prompt per session; the file
  picker is the system one; links to other sites open outside the app; the web
  view runs edge to edge and the page draws its own safe-area insets.
- The icon and the launch screen come from the mark, on black.

Build: xcodegen generate, open Hush.xcodeproj, set the team, run. For a device
build, archive and upload to TestFlight.

Not compiled here: this machine has no Xcode. The Swift is written against the
iOS 15 SDK and reviewed by eye only, so the first build may need small fixes.
