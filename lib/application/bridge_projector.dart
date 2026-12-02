/// Applies replicated Family Bridge ops (`bridgeApproval`) between the devices
/// of ONE family: the proposal, our family's approval, who of us takes part,
/// and leaving.
///
/// The link is rebuilt from the ops seen, in HLC order, so any arrival order
/// gives the same result: the first proposal fixes the label; our approval and
/// participants only add; a leave is final (participants are cleared and no
/// one is added afterwards).
///
/// NOT replicated here: `remoteApproved`. It means "the OTHER family
/// approved", and proving that needs a signed message from the other family
/// (cross-family trust comes with the mesh layer). Until then each device
/// keeps what it recorded itself, and a rebuild never wipes it.
library;

import '../core/sync/op.dart';
import '../core/sync/op_projector.dart';
import '../domain/bridge/bridge_link.dart';
import '../domain/repositories.dart';

/// Null when no proposal has been seen. Never sets `remoteApproved`.
BridgeLink? reduceBridge(String id, List<Op> ops) {
  final ordered = List<Op>.of(ops)
    ..sort((a, b) => a.stamp.compareTo(b.stamp));
  String? label;
  int? createdAt;
  var approved = false;
  int? leftAt;
  final participants = <String>{};
  for (final op in ordered) {
    if (op.kind != OpKind.set) {
      continue;
    }
    try {
      final p = op.payload;
      if (p['label'] is String) {
        if (label == null) {
          label = (p['label']! as String).trim();
          createdAt = op.stamp.wallMs;
          approved = true; // proposing counts as our approval
        }
      } else if (label == null) {
        continue; // everything else needs the proposal first
      } else if (p['side'] == 'local') {
        approved = true;
      } else if (p['add'] is String) {
        if (leftAt == null) {
          participants.add(p['add']! as String);
        }
      } else if (p['left'] == true) {
        leftAt ??= op.stamp.wallMs;
        participants.clear();
      }
    } on Object {
      continue;
    }
  }
  if (label == null || createdAt == null) {
    return null;
  }
  return BridgeLink(
    id: id,
    remoteFamilyLabel: label,
    createdAtMs: createdAt,
    localApproved: approved,
    leftAtMs: leftAt,
    participantIds: participants,
  );
}

final class BridgeProjector implements OpProjector {
  BridgeProjector({required this.bridges});

  final BridgeRepository bridges;

  final Map<String, List<Op>> _logs = <String, List<Op>>{};
  final Set<String> _seen = <String>{};

  @override
  Future<void> apply(Op op) async {
    if (op.entity != 'bridgeApproval' || !_seen.add(op.id)) {
      return;
    }
    final log = _logs.putIfAbsent(op.entityId, () => <Op>[])..add(op);
    await _publish(op.entityId, log);
  }

  /// Loads many ops (for example at startup), then rebuilds each link once.
  Future<void> restore(Iterable<Op> ops) async {
    for (final op in ops) {
      if (op.entity == 'bridgeApproval' && _seen.add(op.id)) {
        _logs.putIfAbsent(op.entityId, () => <Op>[]).add(op);
      }
    }
    for (final entry in _logs.entries) {
      await _publish(entry.key, entry.value);
    }
  }

  Future<void> _publish(String id, List<Op> log) async {
    final folded = reduceBridge(id, log);
    if (folded == null) {
      return;
    }
    final existing = await bridges.find(id);
    await bridges.save(
      folded.copyWith(remoteApproved: existing?.remoteApproved ?? false),
    );
  }
}
