import 'dart:convert';
import 'dart:io';

import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:test/test.dart';

/// Locates the real bundled asset from either `app/` or the package directory.
File _endingAsset() {
  for (final path in <String>[
    'assets/endings.json',
    '../../assets/endings.json',
    '../assets/endings.json',
  ]) {
    final file = File(path);
    if (file.existsSync()) {
      return file;
    }
  }
  throw StateError('Could not find app/assets/endings.json.');
}

EndingAssetException _errorOf(Object? Function() action) {
  try {
    action();
  } on EndingAssetException catch (error) {
    return error;
  }
  fail('Expected an EndingAssetException.');
}

Future<EndingAssetException> _asyncErrorOf(
  Future<void> Function() action,
) async {
  try {
    await action();
  } on EndingAssetException catch (error) {
    return error;
  }
  fail('Expected an EndingAssetException.');
}

Map<String, Object?> _validAsset() => {
  'source': 'https://www.tarkovproject.app/en/storyline',
  'sourceName': 'TarkovProject',
  'attribution': 'Adapted from TarkovProject.',
  'endings': [
    {
      'id': 'survivor',
      'name': 'Survivor',
      'tagline': 'Take the money and leave.',
      'allies': ['Prapor'],
      'summary': 'Pay Prapor and unlock the Terminal route.',
      'sourceUrl': 'https://www.tarkovproject.app/en/storyline/survivor',
      'phases': [
        {
          'id': 'prep',
          'name': 'Preparation and case',
          'steps': [
            {'id': 'survivor-prep-1', 'title': 'Start with The Ticket'},
          ],
        },
      ],
    },
  ],
};

void main() {
  group('real asset', () {
    test('parses all four paths with the expected totals and phases', () {
      final catalog = parseEndingCatalog(_endingAsset().readAsStringSync());

      expect(catalog.sourceName, 'TarkovProject');
      expect(catalog.source, contains('tarkovproject.app'));
      expect(catalog.endings.map((ending) => ending.id), [
        'survivor',
        'savior',
        'fallen',
        'debtor',
      ]);
      expect(
        {for (final ending in catalog.endings) ending.id: ending.totalSteps},
        {'survivor': 29, 'savior': 46, 'fallen': 45, 'debtor': 45},
      );
      expect(catalog.totalSteps, 165);

      for (final ending in catalog.endings) {
        expect(ending.name, isNotEmpty);
        expect(ending.tagline, isNotEmpty);
        expect(ending.summary, isNotEmpty);
        expect(ending.allies, isNotEmpty);
        expect(ending.sourceUrl, contains('/${ending.id}'));
        expect(ending.phases, hasLength(5));
        expect(ending.phases.map((phase) => phase.name), [
          'Preparation and case',
          'Keycard and decisions',
          'Ending requirements',
          'Escape attempt',
          'Ending and rewards',
        ]);
        expect(ending.phases.every((phase) => phase.total > 0), isTrue);
        expect(ending.stepIds, hasLength(ending.totalSteps));
      }

      // Stable ids are globally unique and follow the documented shape.
      final ids = [for (final ending in catalog.endings) ...ending.stepIds];
      expect(ids.toSet(), hasLength(ids.length));
      for (final id in ids) {
        expect(id, matches(RegExp(r'^(survivor|savior|fallen|debtor)-')));
      }

      expect(catalog.byId('survivor')?.allies, ['Prapor']);
      expect(catalog.byId('savior')?.allies, ['Mr. Kerman', 'Fence']);
      expect(catalog.byId('debtor')?.allies, ['Lightkeeper']);
    });

    test('repository loads the asset once and caches it', () async {
      var loads = 0;
      final repository = EndingRepository(
        loadSource: () async {
          loads++;
          return _endingAsset().readAsStringSync();
        },
      );

      final first = await repository.load();
      final second = await repository.load();

      expect(loads, 1);
      expect(identical(first, second), isTrue);
      expect(repository.cached, same(first));
    });
  });

  group('validation', () {
    test('rejects malformed JSON with a typed problem', () {
      final error = _errorOf(() => parseEndingCatalog('{not json'));
      expect(error.problem, EndingAssetProblem.malformedJson);
      expect(error.message, isNotEmpty);
    });

    test('rejects a duplicate ending id', () {
      final asset = _validAsset();
      final endings = List<Object?>.from(asset['endings']! as List<Object?>);
      endings.add(endings.first);
      asset['endings'] = endings;
      final error = _errorOf(() => parseEndingCatalog(jsonEncode(asset)));
      expect(error.problem, EndingAssetProblem.duplicateEndingId);
      expect(error.path, endsWith('.id'));
    });

    test('rejects a duplicate step id across endings', () {
      final asset = _validAsset();
      final endings = List<Object?>.from(asset['endings']! as List<Object?>);
      final copy =
          jsonDecode(jsonEncode(endings.first)) as Map<String, Object?>;
      copy['id'] = 'savior';
      asset['endings'] = [...endings, copy];
      final error = _errorOf(() => parseEndingCatalog(jsonEncode(asset)));
      expect(error.problem, EndingAssetProblem.duplicateStepId);
    });

    test('rejects an empty label', () {
      final asset = _validAsset();
      final ending =
          (asset['endings']! as List<Object?>).first as Map<String, Object?>;
      ending['name'] = '  ';
      final error = _errorOf(() => parseEndingCatalog(jsonEncode(asset)));
      expect(error.problem, EndingAssetProblem.emptyLabel);
      expect(error.path, endsWith('.name'));
    });

    test('rejects an ending without phases', () {
      final asset = _validAsset();
      final ending =
          (asset['endings']! as List<Object?>).first as Map<String, Object?>;
      ending['phases'] = <Object?>[];
      final error = _errorOf(() => parseEndingCatalog(jsonEncode(asset)));
      expect(error.problem, EndingAssetProblem.emptyContent);
    });

    test('rejects a phase without steps', () {
      final asset = _validAsset();
      final ending =
          (asset['endings']! as List<Object?>).first as Map<String, Object?>;
      final phase =
          (ending['phases']! as List<Object?>).first as Map<String, Object?>;
      phase['steps'] = <Object?>[];
      final error = _errorOf(() => parseEndingCatalog(jsonEncode(asset)));
      expect(error.problem, EndingAssetProblem.emptyContent);
    });

    test('rejects an empty catalog', () {
      final asset = _validAsset()..['endings'] = <Object?>[];
      final error = _errorOf(() => parseEndingCatalog(jsonEncode(asset)));
      expect(error.problem, EndingAssetProblem.emptyCatalog);
    });

    test(
      'wraps a loader failure as unreadable and retries afterwards',
      () async {
        var attempts = 0;
        final repository = EndingRepository(
          loadSource: () async {
            attempts++;
            if (attempts == 1) {
              throw const FileSystemException('missing asset');
            }
            return jsonEncode(_validAsset());
          },
        );

        final error = await _asyncErrorOf(() => repository.load());
        expect(error.problem, EndingAssetProblem.unreadable);
        expect(repository.cached, isNull);

        final catalog = await repository.load();
        expect(catalog.endings, hasLength(1));
        expect(attempts, 2);
      },
    );
  });
}
