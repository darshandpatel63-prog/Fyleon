import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Session 34: the audio editor must never sit on a spinner while a long waveform is read.
void main() {
  final kt = File('tool/templates/AudioEditor.kt').readAsStringSync();
  final main = File('tool/templates/MainActivity.kt').readAsStringSync();
  final editor = File('lib/features/editor/audio_editor_screen.dart').readAsStringSync();
  final merge = File('lib/features/editor/merge_screen.dart').readAsStringSync();
  final bridge = File('lib/core/native/native_bridge.dart').readAsStringSync();

  test('the waveform has its own thread and can be cancelled', () {
    expect(kt, contains('private val peakPool = Executors.newSingleThreadExecutor()'));
    expect(kt, contains('fun cancelPeaks()'));
    expect(kt, contains('peaksGen != myGen'));
    // the waveform must not reset the cancel flag of a running save
    final peaksBody = kt.substring(kt.indexOf('fun peaks('), kt.indexOf('class Segment'));
    expect(peaksBody.contains('cancelled = false'), isFalse);
    expect(peaksBody, contains('peakPool.execute'));
    expect(peaksBody, contains('progress(pct)'));
  });

  test('native methods and the bridge match', () {
    expect(main, contains('"audioPeaksCancel"'));
    expect(main, contains('"peaksProgress"'));
    expect(bridge, contains("'peaksProgress'"));
    expect(bridge, contains('cancelAudioPeaks'));
    expect(bridge, contains('onPeaksProgress'));
  });

  test('the editor opens first and reads the waveform afterwards, with progress and cancel', () {
    final load = editor.substring(editor.indexOf('Future<void> _load()'), editor.indexOf('Future<void> _loadPeaks()'));
    expect(load, contains('_loading = false'));
    expect(load.contains('audioPeaks'), isFalse); // the waveform is NOT awaited inside _load
    expect(load, contains('.timeout('));
    expect(editor, contains('Reading the waveform'));
    expect(editor, contains('NativeBridge.instance.cancelAudioPeaks()'));
  });

  test('the merge screen cannot hang on a tag read either', () {
    expect(merge, contains('.timeout('));
  });

  test('Android copies equal the templates', () {
    expect(File('android/app/src/main/kotlin/com/fyleon/app/AudioEditor.kt').readAsStringSync(), kt);
    expect(File('android/app/src/main/kotlin/com/fyleon/app/MainActivity.kt').readAsStringSync(), main);
  });
}
