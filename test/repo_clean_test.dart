import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards against the incident of 2026-12-01: files of other projects (Tuviboo / RemoteLinkDesk) were imported into this repo
/// and overwrote pubspec.yaml. If this test fails, run Actions > Remove foreign files (see HANDOVER.md).
void main() {
  test('pubspec.yaml belongs to Fyleon and has its core packages', () {
    final y = File('pubspec.yaml').readAsStringSync();
    expect(y, contains('name: fyleon'));
    for (final pkg in ['flutter_riverpod', 'just_audio', 'google_mobile_ads', 'shared_preferences', 'record']) {
      expect(y, contains('  $pkg:'), reason: pkg);
    }
  });

  test('no file or folder of another project is in the repo', () {
    final lines = File('tool/foreign_paths.txt').readAsLinesSync().map((l) => l.trim()).where((l) => l.isNotEmpty && !l.startsWith('#'));
    // Build products of "flutter pub get" (git-ignored) are not foreign files.
    const generated = {'.dart_tool', '.flutter-plugins-dependencies'};
    final present = [for (final p in lines) if (!generated.contains(p) && FileSystemEntity.typeSync(p) != FileSystemEntityType.notFound) p];
    expect(present, isEmpty, reason: 'These do not belong to Fyleon: $present');
  });
}
