import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/features/recorder/recorder_logic.dart';

void main() {
  group('interrupted recording recovery', () {
    test('working file names', () {
      expect(isWorkingFileName('.recording_1764405185000.m4a'), isTrue);
      expect(isWorkingFileName('.recording_1764405185000.wav'), isTrue);
      expect(isWorkingFileName('.recording_abc.m4a'), isFalse);
      expect(isWorkingFileName('recording_1764405185000.m4a'), isFalse);
      expect(isWorkingFileName('.recording_1764405185000.mp3'), isFalse);
      expect(isWorkingFileName('Recording 2026-11-29 10-13-05.m4a'), isFalse);
    });

    test('a working name is exactly what the recorder creates', () {
      final t = DateTime.fromMillisecondsSinceEpoch(1764405185000);
      final name = workingFileName(t, 'm4a');
      expect(isWorkingFileName(name), isTrue);
      expect(workingStartTime(name), t);
      expect(workingExtension(name), 'm4a');
      expect(workingExtension(workingFileName(t, 'wav')), 'wav');
    });

    test('start time of a name that is not a working file', () {
      expect(workingStartTime('song.m4a'), isNull);
      expect(workingExtension('song.m4a'), 'm4a');
    });

    test('recovered name', () {
      expect(recoveredFileName(DateTime(2026, 11, 29, 10, 13, 5), 'm4a'), 'Recovered recording 2026-11-29 10-13-05.m4a');
      expect(recoveredFileName(DateTime(2026, 1, 2, 3, 4, 5), 'wav'), 'Recovered recording 2026-01-02 03-04-05.wav');
    });
  });

  group('recording service (native side)', () {
    final service = File('tool/templates/RecordingService.kt').readAsStringSync();
    final main = File('tool/templates/MainActivity.kt').readAsStringSync();
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

    test('service shows a notification with Pause / Resume / Stop and uses the microphone type', () {
      expect(service, contains('class RecordingService : Service()'));
      expect(service, contains('FOREGROUND_SERVICE_TYPE_MICROPHONE'));
      expect(service, contains('"Pause"'));
      expect(service, contains('"Resume"'));
      expect(service, contains('"Stop"'));
      expect(service, contains('setOngoing(true)'));
      expect(service, contains('START_NOT_STICKY'));
    });

    test('MainActivity connects the service to Dart', () {
      for (final m in ['"recServiceStart"', '"recServiceState"', '"recServiceStop"', '"recControl"']) {
        expect(main, contains(m));
      }
    });

    test('manifest declares the service, the type and the permissions', () {
      expect(manifest, contains('android:name=".RecordingService"'));
      expect(manifest, contains('android:foregroundServiceType="microphone"'));
      expect(manifest, contains('android.permission.FOREGROUND_SERVICE_MICROPHONE'));
      expect(manifest, contains('android.permission.RECORD_AUDIO'));
    });

    test('files are in the Android project and equal the templates', () {
      expect(File('android/app/src/main/kotlin/com/fyleon/app/RecordingService.kt').readAsStringSync(), service);
      expect(File('android/app/src/main/kotlin/com/fyleon/app/MainActivity.kt').readAsStringSync(), main);
      expect(File('android/app/src/main/res/drawable/ic_stat_recording.xml').existsSync(), isTrue);
      expect(File('tool/patch_android.py').readAsStringSync(), contains('patch_recording_service()'));
    });
  });
}
