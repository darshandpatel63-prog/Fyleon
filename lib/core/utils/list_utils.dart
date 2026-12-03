/// Moves one item inside a list the way Flutter's ReorderableListView reports it (Session 31, unit tested):
/// when an item is dragged DOWN, [newIndex] is counted before the item is removed, so it is reduced by one.
List<T> reordered<T>(List<T> list, int oldIndex, int newIndex) {
  if (oldIndex < 0 || oldIndex >= list.length) return List<T>.of(list);
  var target = newIndex;
  if (target > oldIndex) target -= 1;
  target = target.clamp(0, list.length - 1);
  final out = List<T>.of(list);
  final item = out.removeAt(oldIndex);
  out.insert(target, item);
  return out;
}
