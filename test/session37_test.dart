import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/core/remote/remote_settings.dart';
import 'package:fyleon/features/codestudio/code_studio_home.dart';

void main() {
  group('banner policy (Code Studio)', () {
    // A banner must never cover the place where the user writes code.
    test('no banner ad in the code editor or Code Studio files', () {
      final files = <File>[
        File('lib/features/editor/editor_screen.dart'),
        File('lib/features/editor/code_tools.dart'),
        File('lib/features/editor/highlighting_controller.dart'),
        ...Directory('lib/features/codestudio').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')),
      ];
      for (final f in files) {
        expect(f.existsSync(), isTrue, reason: f.path);
        expect(f.readAsStringSync().contains('BannerAdWidget'), isFalse, reason: '${f.path} must not show a banner');
      }
    });
  });

  group('Code Studio status list is honest', () {
    test('only features that exist are marked ready', () {
      final ready = studioItems.where((i) => i.ready).map((i) => i.title).toSet();
      expect(ready, {'Code editor', 'Web preview', 'Open any code file', 'Projects & many tabs', 'Older versions', 'Split view, shortcuts, cursor pad', 'Big files', 'Preview Studio', 'ZIP workspace', 'Bug reporter', 'GitHub connection', 'GitHub repositories', 'GitHub Actions', 'Pull requests and issues', 'Releases and files', 'Checks and deployments', 'Fyleon Forge', 'Fyleon Actions (local steps)', 'Terminal', 'Fyleon Actions with GitHub'});
      expect(studioItems.where((i) => !i.ready), isNotEmpty);
    });
  });

  group('ads', () {
    test('native ads are large (medium template, video allowed)', () {
      final s = File('lib/features/ads/native_ad_tile.dart').readAsStringSync();
      expect(s.contains('TemplateType.medium'), isTrue);
      expect(s.contains('VideoOptions'), isTrue);
    });
    test('native ad default spacing is 6 items', () {
      expect(const RemoteSettings().nativeEveryNItems, 6);
    });
  });

  group('version input in the build workflow', () {
    test('android.yml has an app_version input and keeps the debug / release choice', () {
      final y = File('.github/workflows/android.yml').readAsStringSync();
      expect(y.contains('app_version:'), isTrue);
      expect(y.contains('build_variant:'), isTrue);
      expect(y.contains('- debug'), isTrue);
      expect(y.contains('- release'), isTrue);
    });
  });
}
