import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:test/test.dart';

/// A client that answers one fixed body and records the requested URI.
final class _RecordingClient extends http.BaseClient {
  _RecordingClient(this._respond);

  final Future<http.Response> Function(http.Request request) _respond;
  final List<Uri> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    requests.add(request.url);
    return MockClient(_respond).send(request);
  }
}

Map<String, Object?> _entry(int price, DateTime at, {int? priceMin}) => {
  'price': price,
  'priceMin': priceMin,
  'timestamp': at.millisecondsSinceEpoch,
};

void main() {
  final now = DateTime.utc(2026, 11, 30, 12);

  TarkovDevPriceHistorySource source(
    http.BaseClient inner, {
    GameMode mode = GameMode.regular,
  }) {
    final client = AllowlistedHttpClient(innerClient: inner);
    addTearDown(client.close);
    return TarkovDevPriceHistorySource(client, mode: mode, clock: () => now);
  }

  _RecordingClient responding(Object body, {int status = 200}) {
    return _RecordingClient(
      (_) async => http.Response(
        body is String ? body : jsonEncode(body),
        status,
        headers: {'content-type': 'application/json'},
      ),
    );
  }

  group('normal response', () {
    test('parses, sorts and converts millisecond timestamps to UTC', () async {
      final inner = responding({
        'data': [
          _entry(
            15000,
            now.subtract(const Duration(hours: 1)),
            priceMin: 14500,
          ),
          _entry(
            12000,
            now.subtract(const Duration(hours: 3)),
            priceMin: 11000,
          ),
          _entry(14000, now.subtract(const Duration(hours: 2))),
        ],
      });

      final points = await source(inner).fetch('item-1');

      expect(inner.requests.single.toString(), contains('/regular/prices/'));
      expect(points, hasLength(3));
      expect(points.map((point) => point.price), [12000, 14000, 15000]);
      expect(points.every((point) => point.observedAt.isUtc), isTrue);
      expect(points.first.observedAt, now.subtract(const Duration(hours: 3)));
      expect(points.first.priceMin, 11000);
      expect(points[1].priceMin, isNull);
    });

    test('skips malformed entries but keeps the valid ones', () async {
      final inner = responding({
        'data': [
          _entry(12000, now.subtract(const Duration(hours: 2))),
          'not an object',
          {'price': 'expensive', 'timestamp': 1},
          {'price': 13000},
          {'price': -1, 'timestamp': 1},
          _entry(14000, now.subtract(const Duration(hours: 1))),
        ],
      });

      final points = await source(inner).fetch('item-1');

      expect(points.map((point) => point.price), [12000, 14000]);
    });
  });

  group('shape failures', () {
    test('invalid JSON raises a typed format error', () async {
      await expectLater(
        source(responding('{not json')).fetch('item-1'),
        throwsA(isA<PriceHistoryFormatException>()),
      );
    });

    test('a root that is not an object raises a format error', () async {
      await expectLater(
        source(responding([1, 2, 3])).fetch('item-1'),
        throwsA(isA<PriceHistoryFormatException>()),
      );
    });

    test('a missing or non-array data field raises a format error', () async {
      for (final body in [
        <String, Object?>{},
        {'data': 'nope'},
        {'data': null},
      ]) {
        await expectLater(
          source(responding(body)).fetch('item-1'),
          throwsA(isA<PriceHistoryFormatException>()),
          reason: '$body should be rejected',
        );
      }
    });

    test('a non-2xx response raises a typed HTTP error', () async {
      final inner = responding('{"error":"down"}', status: 503);

      await expectLater(
        source(inner).fetch('item-1'),
        throwsA(
          isA<PriceHistoryHttpException>()
              .having((error) => error.statusCode, 'statusCode', 503)
              .having((error) => error.itemId, 'itemId', 'item-1'),
        ),
      );
    });
  });

  test('empty data is a valid answer', () async {
    final points = await source(responding({'data': <Object?>[]})).fetch('i');

    expect(points, isEmpty);
  });

  group('seven-day retention', () {
    test(
      'drops old and future timestamps and keeps the cutoff instant',
      () async {
        final inner = responding({
          'data': [
            _entry(1000, now.subtract(const Duration(days: 8))),
            _entry(2000, now.subtract(const Duration(days: 7))),
            _entry(3000, now.subtract(const Duration(days: 3))),
            _entry(4000, now.add(const Duration(hours: 1))),
          ],
        });

        final points = await source(inner).fetch('item-1');

        expect(points.map((point) => point.price), [2000, 3000]);
      },
    );

    test('respects an injected clock', () async {
      final inner = responding({
        'data': [_entry(5000, now.add(const Duration(hours: 1)))],
      });

      final points = await source(inner).fetch('item-1');
      expect(points, isEmpty);

      // The same body is in the window once the clock moves forward.
      final later = TarkovDevPriceHistorySource(
        AllowlistedHttpClient(
          innerClient: responding({
            'data': [_entry(5000, now.add(const Duration(hours: 1)))],
          }),
        ),
        clock: () => now.add(const Duration(hours: 6)),
      );
      expect(await later.fetch('item-1'), hasLength(1));
    });
  });

  group('URL per mode', () {
    test('uses the mode wire value in the path', () {
      expect(
        TarkovDevPriceHistorySource.uriFor(
          'item-1',
          mode: GameMode.regular,
        ).toString(),
        'https://json.tarkov.dev/regular/prices/item-1',
      );
      expect(
        TarkovDevPriceHistorySource.uriFor(
          'item-1',
          mode: GameMode.pve,
        ).toString(),
        'https://json.tarkov.dev/pve/prices/item-1',
      );
      expect(
        TarkovDevPriceHistorySource.uriFor(
          'item-1',
          mode: GameMode.pvpSeason,
        ).toString(),
        'https://json.tarkov.dev/pvp-season/prices/item-1',
      );
    });

    test('fetch requests the mode-specific series', () async {
      final inner = responding({'data': <Object?>[]});

      await source(inner, mode: GameMode.pve).fetch('item-1');

      expect(
        inner.requests.single,
        Uri.parse('https://json.tarkov.dev/pve/prices/item-1'),
      );
    });

    test('a blank id performs no request', () async {
      final inner = responding({'data': <Object?>[]});

      expect(await source(inner).fetch('  '), isEmpty);
      expect(inner.requests, isEmpty);
    });
  });
}
