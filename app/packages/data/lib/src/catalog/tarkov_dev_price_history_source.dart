/// The official per-item flea price series from `json.tarkov.dev`.
///
/// The published bundle has no history dataset. The community tarkov.dev site
/// exposes the same series its own item graph draws at
/// `https://json.tarkov.dev/<mode>/prices/<itemId>`:
///
/// ```json
/// {"data":[{"price":21344,"priceMin":17555,"timestamp":1648080000000}]}
/// ```
///
/// This source validates that shape, keeps only the last seven days relative to
/// an injected clock, and returns the points oldest first. Malformed entries
/// are skipped instead of failing the whole item, while a document that is not
/// the expected envelope raises a typed error so
/// [PriceHistoryRepository] can fall back to its cache.
library;

import 'dart:convert';

import '../bundle/game_mode.dart';
import '../net/allowlisted_http_client.dart';
import '../net/http_errors.dart';
import 'price_history.dart';

/// Base class for a failure while fetching or parsing price history.
///
/// The repository treats every error as a cache-fallback signal; the typed
/// subclasses exist so a caller (or a log line) can tell an upstream outage
/// from a document that no longer has the expected shape.
sealed class PriceHistorySourceException implements Exception {
  const PriceHistorySourceException(this.itemId, this.message);

  /// The item whose series could not be loaded.
  final String itemId;

  /// Human-readable reason. Safe to log; never contains credentials.
  final String message;

  @override
  String toString() => '$runtimeType($itemId): $message';
}

/// The request failed before a usable document was returned.
///
/// [statusCode] is set for a final non-2xx response and `null` for a policy or
/// transport failure (timeout, TLS, disallowed host).
final class PriceHistoryHttpException extends PriceHistorySourceException {
  const PriceHistoryHttpException(
    String itemId, {
    required this.uri,
    required this.statusCode,
    required this.cause,
  }) : super(itemId, 'The price history request failed.');

  /// The URI that was requested.
  final Uri uri;

  /// Final HTTP status, or `null` when no response was received.
  final int? statusCode;

  /// The underlying client failure.
  final HttpClientException cause;
}

/// The response was not the documented `{"data":[...]}` envelope.
final class PriceHistoryFormatException extends PriceHistorySourceException {
  const PriceHistoryFormatException(String itemId, {required this.reason})
    : super(itemId, 'The price history document has an unexpected shape.');

  /// What part of the document was rejected.
  final String reason;
}

/// Fetches the seven-day flea series from `json.tarkov.dev`.
///
/// The URL is mode-aware: `regular`, `pve` and `pvp-season` each have their own
/// series. Only an [AllowlistedHttpClient] is accepted, so the destination is
/// checked against the same allowlist as every other request.
final class TarkovDevPriceHistorySource implements PriceHistorySource {
  TarkovDevPriceHistorySource(
    this._client, {
    this.mode = GameMode.regular,
    this.retention = const Duration(days: 7),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// The host documented in `docs/network.md` and `NetworkAllowlist`.
  static const String host = 'json.tarkov.dev';

  final AllowlistedHttpClient _client;
  final GameMode mode;

  /// How much history is kept, measured back from the clock at fetch time.
  final Duration retention;

  final DateTime Function() _clock;

  /// The series URL for [itemId] in [mode].
  static Uri uriFor(String itemId, {GameMode mode = GameMode.regular}) {
    return Uri(
      scheme: 'https',
      host: host,
      pathSegments: [mode.wireValue, 'prices', itemId],
    );
  }

  @override
  Future<List<PriceHistoryPoint>> fetch(String itemId) async {
    final id = itemId.trim();
    if (id.isEmpty) {
      return const [];
    }

    final uri = uriFor(id, mode: mode);
    final String body;
    try {
      body = await _client.getText(uri);
    } on HttpClientException catch (error) {
      throw PriceHistoryHttpException(
        id,
        uri: error.uri,
        statusCode: error is HttpStatusException ? error.statusCode : null,
        cause: error,
      );
    }

    return parse(body, itemId: id, now: _clock().toUtc(), retention: retention);
  }

  /// Parses one response body.
  ///
  /// Exposed for tests; [fetch] is the production entry point. Throws
  /// [PriceHistoryFormatException] when the envelope is not
  /// `{"data": [...]}`. Entries that are not a map with a numeric `price` and
  /// `timestamp` are skipped. A timestamp after [now] or before
  /// `now - retention` is dropped, as is a negative price.
  static List<PriceHistoryPoint> parse(
    String body, {
    required String itemId,
    required DateTime now,
    Duration retention = const Duration(days: 7),
  }) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw PriceHistoryFormatException(itemId, reason: 'not valid JSON');
    }
    if (decoded is! Map<String, Object?>) {
      throw PriceHistoryFormatException(
        itemId,
        reason: 'the root is not an object',
      );
    }
    final data = decoded['data'];
    if (data is! List<Object?>) {
      throw PriceHistoryFormatException(
        itemId,
        reason: '"data" is missing or not an array',
      );
    }

    final cutoff = now.subtract(retention);
    final points = <PriceHistoryPoint>[];
    for (final entry in data) {
      if (entry is! Map) {
        continue;
      }
      final price = entry['price'];
      final timestamp = entry['timestamp'];
      if (price is! num || timestamp is! num) {
        continue;
      }
      final value = price.toInt();
      if (value < 0) {
        continue;
      }
      final observedAt = DateTime.fromMillisecondsSinceEpoch(
        timestamp.toInt(),
        isUtc: true,
      );
      if (observedAt.isBefore(cutoff) || observedAt.isAfter(now)) {
        continue;
      }
      final min = entry['priceMin'];
      points.add(
        PriceHistoryPoint(
          observedAt: observedAt,
          price: value,
          priceMin: min is num ? min.toInt() : null,
        ),
      );
    }

    points.sort((a, b) => a.observedAt.compareTo(b.observedAt));
    return List.unmodifiable(points);
  }
}
