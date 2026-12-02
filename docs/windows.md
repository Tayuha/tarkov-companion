# Windows build (preview)

The Flutter client builds for Windows x64. The artifact is a **portable zip**
built by CI; there is no installer or code signing yet.

## Download

Each `v*.*.*` tag release attaches `TarkovCompanion-<version>-windows-x64.zip`
and `SHA256SUMS.windows` to the GitHub Release, next to the Linux assets. Unzip
the archive and run `tarkov_companion.exe`; keep the sibling DLLs and the
`data` folder in place.

`.github/workflows/release-windows.yml` runs on tag pushes and on every `app/**`
push to `main`. On a branch push it builds `flutter build windows --release`,
packages `build/windows/x64/runner/Release` plus `WINDOWS-UNSIGNED.txt` into the
zip, writes `SHA256SUMS.windows`, and uploads both as the
`tarkov-companion-windows-x64` workflow artifact, which requires a GitHub login
to download. Tag pushes publish the same zip publicly on the release page.

## Wine (testing only)

Wine can start the preview build for smoke testing on Linux, but it is not a
supported runtime. Wine's built-in `d3dcompiler` cannot build one of ANGLE's
shaders, so without the Microsoft compiler the first frame renders and then the
window freezes while the process spins. Install the native compiler into the
prefix first:

```bash
export WINEPREFIX=~/.local/share/wine/tarkov-companion
mkdir -p "$WINEPREFIX" && WINEARCH=win64 wineboot -u
winetricks -q d3dcompiler_47
cd TarkovCompanion-0.1.2-windows-x64
wine tarkov_companion.exe
```

With native `d3dcompiler_47` the 0.1.2 build starts, downloads and ingests the
dataset (5,498 items, 506 tasks, 19 maps) and renders the Maps screen on Wine
11.23 with Mesa RADV. Expect font and media fallbacks; verify behaviour on a
real Windows machine before calling the build supported.

## Local build

Requires Windows 10/11 with Visual Studio 2022 (Desktop development with C++),
the Flutter SDK, and the standard Windows toolchain:

```powershell
cd app
flutter pub get
flutter build windows --release
# output: build\windows\x64\runner\Release\
```

## Runtime differences

- Data root: `%APPDATA%\dev.tarkovcompanion\Tarkov Companion\tarkov_companion`
  via `path_provider`. Linux keeps the XDG layout.
- Desktop-only Linux layers are skipped: the single-instance socket, GTK window
  geometry and CLI/URI deep links are not implemented on Windows yet. A second
  launch opens a second window.
- Networking follows the same HTTPS allowlist; no new hosts.
- External links and progress file dialogs use the Windows plugin
  implementations.

## Known limits

- **Unsigned.** SmartScreen may warn. Verify `SHA256SUMS.windows` before running;
  signing is deferred until Windows packaging is approved (see
  `docs/release.md`).
- Portable zip only; no MSI/Inno Setup installer.
- No window geometry persistence and no single-instance focus.
- Wine is a smoke-test target only; the build is validated on Windows CI but not
  yet exercised on a physical Windows desktop.
