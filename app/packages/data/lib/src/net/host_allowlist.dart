/// The documented set of hosts the client is permitted to contact.
///
/// This list is a privacy and safety boundary, not a convenience: the client
/// is local-first and collects no telemetry, so every destination it can reach
/// is written down here and in `docs/network.md`.
library;

/// Hosts the shipped client may contact.
///
/// Matching is case-insensitive and exact (no subdomain or suffix match). A
/// host that is not listed is rejected by `AllowlistedHttpClient` before any
/// request is created.
abstract final class NetworkAllowlist {
  /// The production allowlist.
  ///
  /// * `github.com` — the stable release-manifest URL
  ///   (`https://github.com/Tayuha/tarkov-companion/releases/download/...`).
  ///   GitHub answers a release-asset download with a redirect to a CDN host
  ///   below. The client has no browser/update launcher, so no release page is
  ///   opened from here.
  /// * `objects.githubusercontent.com` — one of the two hosts GitHub redirects
  ///   release-asset downloads to. It is where the manifest and the
  ///   `.jsonl.zst` dataset bytes are actually served.
  /// * `release-assets.githubusercontent.com` — the newer release-asset CDN
  ///   host GitHub redirects to. GitHub has used both names and may switch a
  ///   download between them, so both must be allowed for the same release URL
  ///   to keep working.
  /// * `assets.tarkov.dev` — item, task and category images referenced by the
  ///   tarkov.dev data (`iconLink`, `imageLink`, ...).
  /// * `json.tarkov.dev` — the official per-item flea price series
  ///   (`/<mode>/prices/<itemId>`) drawn by the item detail chart. No other
  ///   `tarkov.dev` endpoint is contacted.
  static const Set<String> productionHosts = {
    'github.com',
    'objects.githubusercontent.com',
    'release-assets.githubusercontent.com',
    'assets.tarkov.dev',
    'json.tarkov.dev',
  };
}
