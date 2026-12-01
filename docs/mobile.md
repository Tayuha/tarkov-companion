# Mobile build (Android testing)

The Flutter client builds for Android from the same `app/` project. Linux is
still the primary release target; the Android APK is a testing artifact with
debug signing.

## Toolchain

Tested with:

- Flutter **3.50.1** (Dart 3.14)
- **JDK 21** — JDK 27 fails Gradle's Kotlin DSL with `Unsupported class file
  major version 71`
- Android SDK **Platform 36 / Build-Tools 36.0.0**, platform-tools, CMake 3.22.1
- `ANDROID_HOME=$HOME/Android/Sdk`

Set a local JDK 21 for the build; the repository does not hardcode a machine
path:

```bash
export JAVA_HOME="$HOME/.local/jdk21"
export ANDROID_HOME="$HOME/Android/Sdk"
cd app
flutter build apk --release
# or
flutter build apk --debug
```

The release build uses the debug signing config from the Flutter template, so
it installs for testing but is not store-ready.

## Runtime differences

- **Data root:** Android/iOS use the platform application-support directory via
  `path_provider` (`.../tarkov_companion`). The XDG layout remains for Linux.
- **Desktop-only layers:** single-instance sockets, GTK window geometry and CLI
  launch arguments are skipped unless `Platform.isLinux`.
- **Network:** the manifest requests `INTERNET` and disables cleartext traffic;
  the same HTTPS allowlist applies.
- **Navigation:** six destinations do not fit a phone bottom bar. Phones use a
  `NavigationDrawer`; five or fewer destinations keep the bottom bar.
- **Progress export:** Android's file-selector has no save dialog, so
  `PlatformProgressFilePicker` falls back to
  `<app documents>/exports/<name>.json` and the screen shows the path. Import
  uses the platform file picker.
- **Deep links:** the CLI/URI forms are desktop-only for now.
- **Maps/price history:** both need one online view to populate their caches;
  the rest is local.

## Smoke test

The APK was installed on an API 35 x86_64 emulator (Pixel 6 profile) on
2026-12-01. First-run gate, the 2.3 MB dataset download and the shell all work;
item images load, map tiles render, and the six-tab drawer opens and switches
destinations. Use `adb install -r app-release.apk`, then launch
`Tarkov Companion`.

## Known limits

- No Play Store metadata, signing key or iOS build.
- No inventory/stash tracking (hideout and quest needs are requirement counts).
- The FigCraft design files remain desktop-scale; mobile layouts use the shared
  responsive primitives.
