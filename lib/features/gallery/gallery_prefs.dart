import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/prefs.dart';
import 'gallery_logic.dart';

class GalleryPrefs {
  const GalleryPrefs({this.mode = GroupMode.day, this.columns = 4, this.useTaken = false});

  final GroupMode mode;

  /// true = the timeline uses the date the photo was TAKEN (EXIF) instead of the file date.
  final bool useTaken;

  /// Pictures per row on a phone (2..6).
  final int columns;

  GalleryPrefs copyWith({GroupMode? mode, int? columns, bool? useTaken}) =>
      GalleryPrefs(mode: mode ?? this.mode, columns: (columns ?? this.columns).clamp(2, 6), useTaken: useTaken ?? this.useTaken);
}

class GalleryPrefsNotifier extends Notifier<GalleryPrefs> {
  static const _kMode = 'gallery_group_v1';
  static const _kCols = 'gallery_cols_v1';
  static const _kTaken = 'gallery_taken_v1';

  @override
  GalleryPrefs build() {
    final prefs = ref.read(sharedPrefsProvider);
    final m = prefs.getInt(_kMode) ?? 0;
    return GalleryPrefs(
      mode: GroupMode.values[m.clamp(0, GroupMode.values.length - 1)],
      columns: (prefs.getInt(_kCols) ?? 4).clamp(2, 6),
      useTaken: prefs.getBool(_kTaken) ?? false,
    );
  }

  Future<void> setMode(GroupMode m) async {
    state = state.copyWith(mode: m);
    await ref.read(sharedPrefsProvider).setInt(_kMode, m.index);
  }

  Future<void> setUseTaken(bool v) async {
    state = state.copyWith(useTaken: v);
    await ref.read(sharedPrefsProvider).setBool(_kTaken, v);
  }

  Future<void> setColumns(int c) async {
    state = state.copyWith(columns: c);
    await ref.read(sharedPrefsProvider).setInt(_kCols, state.columns);
  }
}

final galleryPrefsProvider = NotifierProvider<GalleryPrefsNotifier, GalleryPrefs>(GalleryPrefsNotifier.new);
