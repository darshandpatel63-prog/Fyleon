/// Pure state of the editor tabs of one project (no Flutter). Tested.
class OpenTabs {
  OpenTabs({this.maxTabs = 8});

  final int maxTabs;
  final List<String> paths = [];
  int active = -1;

  String? get activePath => (active >= 0 && active < paths.length) ? paths[active] : null;

  /// Opens (or just activates) a file. Returns false when the tab limit is reached, so memory stays small on phones.
  bool open(String path) {
    final i = paths.indexOf(path);
    if (i >= 0) {
      active = i;
      return true;
    }
    if (paths.length >= maxTabs) return false;
    paths.add(path);
    active = paths.length - 1;
    return true;
  }

  /// Closes a tab; the neighbour on the left (or the first one) becomes active.
  void close(String path) {
    final i = paths.indexOf(path);
    if (i < 0) return;
    paths.removeAt(i);
    if (paths.isEmpty) {
      active = -1;
    } else if (active > i || active >= paths.length) {
      active = (active - 1).clamp(0, paths.length - 1);
    }
  }

  /// A file was renamed or moved: keep its tab.
  void rename(String from, String to) {
    final i = paths.indexOf(from);
    if (i >= 0) paths[i] = to;
  }

  /// A file or folder was deleted: close the tabs inside it. Returns the closed paths.
  List<String> closeUnder(String path, String separator) {
    final gone = paths.where((x) => x == path || x.startsWith('$path$separator')).toList();
    for (final g in gone) {
      close(g);
    }
    return gone;
  }
}
