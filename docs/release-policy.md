# Versioning and release policy

## Versions

- **App:** SemVer from `app/pubspec.yaml`. The user-visible version is the part
  before `+`; the build number is the part after it. A release tag is
  `v<version>` (for example `v0.1.0`).
- **Bundle schema:** versioned independently in the manifest
  (`bundleSchemaVersion`). A client that cannot read a newer bundle refuses it
  and keeps the last applied dataset.
- **Progress format:** versioned independently (`progressFormatVersion`). Newer
  files are rejected with a typed error; older supported versions import.

## Support window

Pre-1.0 the project supports **the latest release only**. There is no LTS
branch and no guarantee that an older client can read a newer bundle or progress
file. Breaking changes bump the app minor version and the relevant format
version.

## Release flow

1. Merge to `main` only with the full CI gate green.
2. Push a `v*.*.*` tag that matches `app/pubspec.yaml`.
3. `.github/workflows/release-linux.yml` builds the AppImage, optional `.deb`,
   `SHA256SUMS` and release notes, then publishes the GitHub Release.
4. Download and verify the assets; the release is unsigned, so `SHA256SUMS` is
   the only integrity evidence beyond the workflow run.
5. If a release is wrong, edit or delete it and publish a corrected tag. Never
   leave a known-bad artifact up.

Linux is the first target. Android is a testing build; Windows and iOS remain
buildable but packaging is deferred.

## Withdrawing a bad bundle

Bundles are release assets and are safe to re-publish under the same tag only
before anyone consumed them. After publication, bump the dataset checksum and
manifest version; clients keep their last applied dataset until a verified
replacement is available. Never delete a bundle that clients may have cached
without publishing a replacement.
