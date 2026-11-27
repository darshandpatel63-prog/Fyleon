import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/prefs.dart';

/// A kind of file that Fyleon can show as a live preview (web view) instead of its code.
class PreviewType {
  const PreviewType(this.id, this.label, this.extensions, this.hint);

  final String id;
  final String label;
  final Set<String> extensions;
  final String hint;
}

/// Every type the preview screen can draw. Add new ones here (and in PreviewScreen).
const previewTypes = <PreviewType>[
  PreviewType('html', 'HTML web pages', {'html', 'htm'}, '.html .htm (with their CSS, JS and pictures)'),
  PreviewType('svg', 'SVG pictures', {'svg'}, '.svg drawings and icons'),
  PreviewType('md', 'Markdown', {'md', 'markdown'}, '.md .markdown notes and READMEs'),
];

/// The preview type of a file extension, or null when it has no preview.
PreviewType? previewTypeOf(String ext) {
  final e = ext.toLowerCase();
  for (final t in previewTypes) {
    if (t.extensions.contains(e)) return t;
  }
  return null;
}

bool hasPreview(String ext) => previewTypeOf(ext) != null;

/// Pure rule (tested): should a tap on a file with [ext] open the preview first?
bool opensAsPreview(String ext, Set<String> previewFirstIds) {
  final t = previewTypeOf(ext);
  return t != null && previewFirstIds.contains(t.id);
}

/// Which types open as a preview first. Default: none (a tap shows the code, as before).
class PreviewFirstNotifier extends Notifier<Set<String>> {
  static const _key = 'preview_first_v1';

  @override
  Set<String> build() {
    final list = ref.read(sharedPrefsProvider).getStringList(_key);
    if (list == null) return const {};
    final valid = previewTypes.map((t) => t.id).toSet();
    return list.where(valid.contains).toSet();
  }

  Future<void> _save(Set<String> next) async {
    state = next;
    await ref.read(sharedPrefsProvider).setStringList(_key, next.toList()..sort());
  }

  Future<void> set(String id, bool on) => _save(on ? {...state, id} : ({...state}..remove(id)));

  /// The common switch: all types on or all off. Single types can be switched off again afterwards.
  Future<void> setAll(bool on) => _save(on ? previewTypes.map((t) => t.id).toSet() : <String>{});

  bool get allOn => previewTypes.every((t) => state.contains(t.id));
}

final previewFirstProvider = NotifierProvider<PreviewFirstNotifier, Set<String>>(PreviewFirstNotifier.new);
