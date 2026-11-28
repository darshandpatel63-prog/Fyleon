/// Undo / redo for the photo editor (pure, unit tested).
///
/// Buttons call [commit] (one step per tap). Sliders call [checkpoint] when the finger goes down,
/// then [update] while it moves, so one drag = one undo step.
class EditHistory<T> {
  EditHistory(this._current, {this.limit = 60});

  final int limit;
  T _current;
  final List<T> _undo = [];
  final List<T> _redo = [];

  T get current => _current;

  bool get canUndo => _undo.any((s) => s != _current);

  bool get canRedo => _redo.isNotEmpty;

  /// Remembers the current state before a change starts.
  void checkpoint() {
    _undo.add(_current);
    if (_undo.length > limit) _undo.removeAt(0);
    _redo.clear();
  }

  /// Changes the state without a new undo step (use after [checkpoint]).
  void update(T next) => _current = next;

  /// One undo step for a single change.
  void commit(T next) {
    checkpoint();
    _current = next;
  }

  /// Goes one step back. Steps that did not change anything (a slider touched but not moved) are skipped.
  bool undo() {
    while (_undo.isNotEmpty) {
      final prev = _undo.removeLast();
      if (prev == _current) continue;
      _redo.add(_current);
      _current = prev;
      return true;
    }
    return false;
  }

  bool redo() {
    if (_redo.isEmpty) return false;
    _undo.add(_current);
    _current = _redo.removeLast();
    return true;
  }
}
