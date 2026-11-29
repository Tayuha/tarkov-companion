import 'package:tarkov_companion_data/tarkov_companion_data.dart';
import 'package:test/test.dart';

import '../support/database_helpers.dart';

void main() {
  late AppDatabase database;
  late EndingProgressRepository repository;
  final now = DateTime.utc(2026, 11, 29, 12);

  setUp(() async {
    database = await openMemoryDatabase();
    await insertProfile(database, now: now);
    await insertProfile(database, id: 'profile-pve', gameMode: 'pve', now: now);
    repository = EndingProgressRepository(database, clock: () => now);
  });

  tearDown(() => database.close());

  test(
    'toggling stores only completed rows and flips back by deleting',
    () async {
      expect(
        await repository.snapshot('profile-regular'),
        isA<EndingProgressSnapshot>(),
      );
      expect((await repository.snapshot('profile-regular')).isEmpty, isTrue);

      expect(
        await repository.toggle(
          profileId: 'profile-regular',
          endingId: 'survivor',
          stepId: 'survivor-prep-1',
        ),
        isTrue,
      );
      expect(
        await repository.isDone(
          profileId: 'profile-regular',
          endingId: 'survivor',
          stepId: 'survivor-prep-1',
        ),
        isTrue,
      );

      final rows = await database.select(database.endingProgress).get();
      expect(rows, hasLength(1));
      expect(rows.single.done, isTrue);
      expect(rows.single.updatedAt.toUtc(), now);

      expect(
        await repository.toggle(
          profileId: 'profile-regular',
          endingId: 'survivor',
          stepId: 'survivor-prep-1',
        ),
        isFalse,
      );
      expect(await database.select(database.endingProgress).get(), isEmpty);
      expect(
        await repository.isDone(
          profileId: 'profile-regular',
          endingId: 'survivor',
          stepId: 'survivor-prep-1',
        ),
        isFalse,
      );
    },
  );

  test('setDone is idempotent and keeps one row per step', () async {
    for (var attempt = 0; attempt < 2; attempt++) {
      await repository.setDone(
        profileId: 'profile-regular',
        endingId: 'savior',
        stepId: 'savior-req-1',
        done: true,
      );
    }
    final rows = await database.select(database.endingProgress).get();
    expect(rows, hasLength(1));

    await repository.setDone(
      profileId: 'profile-regular',
      endingId: 'savior',
      stepId: 'savior-req-1',
      done: false,
    );
    expect(await database.select(database.endingProgress).get(), isEmpty);
  });

  test('lists completed steps per ending and ignores other endings', () async {
    for (final step in const [
      ('survivor', 'survivor-prep-1'),
      ('survivor', 'survivor-prep-2'),
      ('debtor', 'debtor-final-1'),
    ]) {
      await repository.setDone(
        profileId: 'profile-regular',
        endingId: step.$1,
        stepId: step.$2,
        done: true,
      );
    }

    expect(await repository.completedStepIds('profile-regular', 'survivor'), {
      'survivor-prep-1',
      'survivor-prep-2',
    });
    expect(await repository.completedStepIds('profile-regular', 'debtor'), {
      'debtor-final-1',
    });
    expect(
      await repository.completedStepIds('profile-regular', 'fallen'),
      isEmpty,
    );

    final snapshot = await repository.snapshot('profile-regular');
    expect(snapshot.completedFor('survivor'), 2);
    expect(snapshot.total, 3);
  });

  test('resetEnding clears one path only and returns the row count', () async {
    for (final ending in const ['survivor', 'savior']) {
      await repository.setDone(
        profileId: 'profile-regular',
        endingId: ending,
        stepId: '$ending-prep-1',
        done: true,
      );
    }

    expect(await repository.resetEnding('profile-regular', 'survivor'), 1);
    final snapshot = await repository.snapshot('profile-regular');
    expect(snapshot.completedFor('survivor'), 0);
    expect(snapshot.completedFor('savior'), 1);

    expect(await repository.resetEnding('profile-regular', 'survivor'), 0);
  });

  test('progress is isolated per profile', () async {
    await repository.setDone(
      profileId: 'profile-regular',
      endingId: 'survivor',
      stepId: 'survivor-prep-1',
      done: true,
    );

    expect(await repository.completedStepIds('profile-regular', 'survivor'), {
      'survivor-prep-1',
    });
    expect(
      await repository.completedStepIds('profile-pve', 'survivor'),
      isEmpty,
    );

    await repository.setDone(
      profileId: 'profile-pve',
      endingId: 'survivor',
      stepId: 'survivor-prep-1',
      done: true,
    );
    expect(await repository.completedStepIds('profile-regular', 'survivor'), {
      'survivor-prep-1',
    });
    expect(await repository.completedStepIds('profile-pve', 'survivor'), {
      'survivor-prep-1',
    });

    expect(await repository.resetProfile('profile-regular'), 1);
    expect(await repository.completedStepIds('profile-pve', 'survivor'), {
      'survivor-prep-1',
    });
  });

  test('deleting a profile cascades to its ending progress', () async {
    await repository.setDone(
      profileId: 'profile-regular',
      endingId: 'fallen',
      stepId: 'fallen-prep-1',
      done: true,
    );
    await repository.setDone(
      profileId: 'profile-pve',
      endingId: 'fallen',
      stepId: 'fallen-prep-1',
      done: true,
    );

    await (database.delete(
      database.profiles,
    )..where((row) => row.id.equals('profile-regular'))).go();

    expect(
      await repository.snapshot('profile-regular'),
      isA<EndingProgressSnapshot>(),
    );
    expect((await repository.snapshot('profile-regular')).isEmpty, isTrue);
    expect(await repository.completedStepIds('profile-pve', 'fallen'), {
      'fallen-prep-1',
    });
  });

  test('rejects an empty profile or id before touching the table', () async {
    expect(repository.snapshot(' '), throwsArgumentError);
    expect(
      repository.toggle(
        profileId: 'profile-regular',
        endingId: '',
        stepId: 'step',
      ),
      throwsArgumentError,
    );
    expect(await database.select(database.endingProgress).get(), isEmpty);
  });
}
