import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/storage/prefs.dart';

/// Pure helper (tested): put [path] first, remove duplicates, keep at most [max].
List<String> pushRecentProject(List<String> list, String path, {int max = 8}) {
  final out = [path, ...list.where((x) => x != path)];
  return out.length > max ? out.sublist(0, max) : out;
}

String projectNameOf(String path) => p.basename(path.endsWith('/') ? path.substring(0, path.length - 1) : path);

/// Recently opened project folders (only paths, stored in SharedPreferences).
class RecentProjectsNotifier extends Notifier<List<String>> {
  static const _key = 'codestudio_recent_projects';

  @override
  List<String> build() => ref.read(sharedPrefsProvider).getStringList(_key) ?? const [];

  Future<void> add(String path) async {
    state = pushRecentProject(state, path);
    await ref.read(sharedPrefsProvider).setStringList(_key, state);
  }

  Future<void> remove(String path) async {
    state = state.where((x) => x != path).toList();
    await ref.read(sharedPrefsProvider).setStringList(_key, state);
  }
}

final recentProjectsProvider = NotifierProvider<RecentProjectsNotifier, List<String>>(RecentProjectsNotifier.new);
