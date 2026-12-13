import 'package:flutter/foundation.dart';

/// Disposes a controller AFTER a dialog has finished closing.
/// `await showDialog(...)` returns when the dialog is popped, but the dialog (and its TextField) stays on screen for the
/// closing animation. Disposing the controller right away makes Flutter's debug mode show a red error screen
/// ("'_dependents.isEmpty': is not true"). Use this instead of `controller.dispose()` right after `showDialog`.
void disposeLater(ChangeNotifier controller) {
  Future<void>.delayed(const Duration(milliseconds: 600), controller.dispose);
}
