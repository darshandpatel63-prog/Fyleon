import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/prefs.dart';
import 'gallery_logic.dart';

class GalleryPrefs {
  const GalleryPrefs({this.mode = GroupMode.day, this.columns = 4});

  final GroupMode mode;

  /// Pictures per row on a phone (2..6).
  final int columns;

  GalleryPrefs copyWith({GroupMode? mode, int? columns}) => GalleryPrefs(mode: mode ?? this.mode, columns: (columns ?? this.columns).clamp(2, 6));
}

class GalleryPrefsNotifier extends Notifier<GalleryPrefs> {
  static const _kMode = 'gallery_group_v1';
  static const _kCols = 'gallery_cols_v1';

  @override
  GalleryPrefs build() {
    final prefs = ref.read(sharedPrefsProvider);
    final m = prefs.getInt(_kMode) ?? 0;
    return GalleryPrefs(
      mode: GroupMode.values[m.clamp(0, GroupMode.values.length - 1)],
      columns: (prefs.getInt(_kCols) ?? 4).clamp(2, 6),
    );
  }

  Future<void> setMode(GroupMode m) async {
    state = state.copyWith(mode: m);
    await ref.read(sharedPrefsProvider).setInt(_kMode, m.index);
  }

  Future<void> setColumns(int c) async {
    state = state.copyWith(columns: c);
    await ref.read(sharedPrefsProvider).setInt(_kCols, state.columns);
  }
}

final galleryPrefsProvider = NotifierProvider<GalleryPrefsNotifier, GalleryPrefs>(GalleryPrefsNotifier.new);
