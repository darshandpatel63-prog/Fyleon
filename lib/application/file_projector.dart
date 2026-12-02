/// Applies replicated file announcements (`file`). Only the description of a
/// file travels as an op (name, size, hash, chunks); the bytes travel
/// separately and are checked against the hash.
///
/// A file id is announced once. If two different announcements ever claim
/// the same id, EVERY device keeps the one with the earliest HLC stamp, so
/// they all agree on which description the id points to.
library;

import '../core/sync/op.dart';
import '../core/sync/op_projector.dart';
import '../domain/files/shared_file.dart';
import '../domain/repositories.dart';

/// The agreed description for [ops] (all `file` ops seen for one id), or null.
SharedFile? reduceFile(String id, List<Op> ops) {
  final ordered = List<Op>.of(ops)
    ..sort((a, b) => a.stamp.compareTo(b.stamp));
  for (final op in ordered) {
    if (op.kind != OpKind.add) {
      continue;
    }
    try {
      final file = SharedFile.fromJson(op.payload);
      if (file.id == id && file.senderId == op.authorMemberId) {
        return file;
      }
    } on Object {
      continue;
    }
  }
  return null;
}

final class FileProjector implements OpProjector {
  FileProjector({required this.files});

  final FileRepository files;

  final Map<String, List<Op>> _logs = <String, List<Op>>{};
  final Set<String> _seen = <String>{};

  @override
  Future<void> apply(Op op) async {
    if (op.entity != 'file' || !_seen.add(op.id)) {
      return;
    }
    final log = _logs.putIfAbsent(op.entityId, () => <Op>[])..add(op);
    await _publish(op.entityId, log);
  }

  /// Loads many ops (for example at startup), then rebuilds each file once.
  Future<void> restore(Iterable<Op> ops) async {
    for (final op in ops) {
      if (op.entity == 'file' && _seen.add(op.id)) {
        _logs.putIfAbsent(op.entityId, () => <Op>[]).add(op);
      }
    }
    for (final entry in _logs.entries) {
      await _publish(entry.key, entry.value);
    }
  }

  Future<void> _publish(String id, List<Op> log) async {
    final file = reduceFile(id, log);
    if (file != null) {
      await files.saveFile(file);
    }
  }
}
