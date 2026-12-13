import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('dialogs and controllers', () {
    test('no TextEditingController is disposed right after its dialog (red screen in debug builds)', () {
      // Pattern: "await showDialog(...)" followed within a few lines by "<name>.dispose();" of a controller that the dialog used.
      final offenders = <String>[];
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        final lines = f.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          if (!lines[i].contains('showDialog')) continue;
          // find the end of this statement: the first line at the same indent that closes it with ");"
          final indent = lines[i].length - lines[i].trimLeft().length;
          var j = i + 1;
          while (j < lines.length && !(lines[j].startsWith('${' ' * indent});') || lines[j].startsWith('${' ' * indent}),'))) {
            j++;
          }
          for (var k = j + 1; k < lines.length && k <= j + 2; k++) {
            if (RegExp(r'^\s*\w+\.dispose\(\);').hasMatch(lines[k]) && !lines[k].contains('super.')) offenders.add('${f.path}:${k + 1}');
          }
        }
      }
      expect(offenders, isEmpty, reason: 'use disposeLater(controller) from shared/utils/dispose_later.dart');
    });

    test('the Code Studio status list is shown in debug builds only', () {
      final s = File('lib/features/codestudio/code_studio_home.dart').readAsStringSync();
      expect(s.contains('if (kDebugMode) ...['), isTrue);
    });
  });
}
