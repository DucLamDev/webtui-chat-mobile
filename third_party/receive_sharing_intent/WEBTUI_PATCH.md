# WebTUI shared-content patch

This directory vendors `receive_sharing_intent` 1.8.1 from pub.dev
(https://pub.dev/packages/receive_sharing_intent, upstream
https://github.com/KasemJaffer/receive_sharing_intent). The method / event
channel names are unchanged; the native file handling differs on both platforms.
Dart changes: two lint-only edits so the app's `flutter analyze` stays clean,
`SharedMediaFile.shareId`, and `reset(shareIds: ...)` to confirm shares.
The `example/` and `test/` folders of the upstream package are not vendored.

## Android (`android/src/main/kotlin/com/kasem/receive_sharing_intent/`)

- `FileDirectory.getAbsolutePath` only accepts `content://` URIs. Every accepted
  URI is copied through `ContentResolver` into
  `cacheDir/receive_sharing_intent/<random>/<name>`; `file://` and other schemes
  return `null`. The upstream special cases that returned a computed external
  storage path or a `_data` column are removed.
- The file name comes from `SharedFileNames.sanitize`: last path segment only,
  control and reserved characters removed, leading dots removed, length bounded;
  an empty result falls back to `shared_file.<ext from MIME>`.
- `SharedFileNames.confinedChild` checks the canonical target path stays
  directly inside the share directory before anything is written.
- `toJsonObject` drops a stream URI that could not be copied (keeps the shared
  text, if any). Video thumbnails are written next to the copied file.
- Only `SEND` / `SEND_MULTIPLE` count as shared content. `VIEW` links (app links,
  the sign-in callback) belong to the app's deep link handling; upstream emitted
  them as shared URLs.
- Shares that arrive before Dart listens are all queued for `getInitialMedia`;
  upstream kept only the launch intent and lost the ones from `onNewIntent`.

## iOS (`ios/Classes/`)

- The upstream `RSIShareViewController` (share UI inside the plugin, files kept
  in the App Group forever, metadata in `UserDefaults`) is removed. The share
  sheet entry is the app's own target in `ios/ShareExtension/`, added to the
  Xcode project by `tool/enable_ios_share_extension.dart`.
- `ShareInbox.swift` is the hand-over format, compiled into BOTH the plugin and
  the extension: one folder per share in the App Group, `manifest.json` written
  last, deleted only when the app confirms it with `reset(shareIds: ...)`.
- `SwiftReceiveSharingIntentPlugin` copies the files to
  `Library/Caches/receive_sharing_intent/<random>/<index>/<name>` when the app
  opens through `ShareMedia-<bundle id>:share` or becomes active, then emits
  them on the upstream channels, once per app run. Until Dart listens it reads
  nothing, so a share survives the app being killed on the sign-in screen. The
  URL itself carries no data.
- Unclaimed shares are deleted after 24 hours, received files after 7 days.

The app side (`lib/core/platform/shared_file_path_guard.dart`) only accepts
shared files inside `<temporary directory>/receive_sharing_intent`, which must
stay in sync with `SharedFileNames.SHARE_CACHE_DIR` and `cacheDirectoryName`.

When updating upstream, port these changes and re-run
`test/release/receive_sharing_intent_patch_test.dart`,
`test/release/ios_share_extension_test.dart`,
`test/core/platform/shared_file_path_guard_test.dart` and
`tool/ios_share_inbox_check` (macOS, see the CI job `ios-compile-check`).
