# Windows build (preview)

The Flutter client builds for Windows x64. The artifact is a **portable zip**
built by CI; there is no installer or code signing yet.

## CI artifact

`.github/workflows/release-windows.yml` runs on every `app/**` push to `main`
and on manual dispatch. It builds `flutter build windows --release`, packages
`build/windows/x64/runner/Release` plus `WINDOWS-UNSIGNED.txt` into
`TarkovCompanion-<version>-windows-x64.zip`, writes `SHA256SUMS.windows`, and
uploads both as the `tarkov-companion-windows-x64` workflow artifact.

Download it from the run's **Artifacts** section, unzip, and run
`tarkov_companion.exe`.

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

- Data root: `%APPDATA%\tarkov_companion` via `path_provider`. Linux keeps the
  XDG layout.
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
- Windows releases are not attached to GitHub Releases yet; use the workflow
  artifact while the packaging flow is validated.
