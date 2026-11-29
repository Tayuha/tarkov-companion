import 'dart:io';

import 'package:tarkov_companion_data/tarkov_companion_data.dart';

/// The real bundled ending asset, resolved from either `app/` or the features
/// package directory.
String readEndingAsset() {
  for (final path in <String>[
    'assets/endings.json',
    '../../assets/endings.json',
    '../assets/endings.json',
  ]) {
    final file = File(path);
    if (file.existsSync()) {
      return file.readAsStringSync();
    }
  }
  throw StateError('Could not find app/assets/endings.json.');
}

/// A repository over the real asset.
EndingRepository endingRepository() =>
    EndingRepository(loadSource: () async => readEndingAsset());

/// Opens an in-memory database with a regular and a PvE profile.
Future<AppDatabase> openEndingFixtureDatabase() async {
  final database = AppDatabase.memory();
  await database.customSelect('SELECT 1').get();
  final now = DateTime.utc(2026, 11, 29, 12).millisecondsSinceEpoch ~/ 1000;
  for (final profile in const [
    (id: 'profile-regular', mode: 'regular'),
    (id: 'profile-pve', mode: 'pve'),
  ]) {
    await database.customStatement(
      'INSERT INTO profiles (id, gameMode, playerLevel, createdAt, updatedAt) '
      'VALUES (?, ?, 1, ?, ?)',
      [profile.id, profile.mode, now, now],
    );
  }
  return database;
}

const endingFixtureRegular = 'profile-regular';
const endingFixturePve = 'profile-pve';
