/// Applies replicated location CONSENT ops (`locationConsent`): who may see
/// whose location. The location points themselves are never in the op-log
/// (minimal retention); they travel on a separate short-lived channel.
///
/// Consent is rebuilt per (owner, viewer) pair from the ops seen, in HLC
/// order, so any arrival order gives the same answer. The latest op wins: a
/// `remove` after a `set` revokes, and a later `set` grants again. Most
/// important for privacy: a late-arriving OLD grant can never undo a newer
/// revoke, because it sorts before it.
library;

import '../core/sync/op.dart';
import '../core/sync/op_projector.dart';
import '../domain/location/location_share.dart';
import '../domain/repositories.dart';

/// [entityId] is `owner>viewer`. Null when there is no grant.
LocationConsent? reduceLocationConsent(String entityId, List<Op> ops) {
  final parts = entityId.split('>');
  if (parts.length != 2) {
    return null;
  }
  final ordered = List<Op>.of(ops)
    ..sort((a, b) => a.stamp.compareTo(b.stamp));
  LocationConsent? consent;
  for (final op in ordered) {
    try {
      if (op.kind == OpKind.set) {
        final mode = ShareMode.values
            .firstWhere((m) => m.name == op.payload['mode']);
        consent = LocationConsent(
          ownerId: parts[0],
          viewerId: parts[1],
          mode: mode,
          grantedAtMs: op.stamp.wallMs,
          expiresAtMs: op.payload['expiresAt'] as int?,
        );
      } else if (op.kind == OpKind.remove && consent != null) {
        consent = consent.revoke(op.stamp.wallMs);
      }
    } on Object {
      continue;
    }
  }
  return consent;
}

final class LocationProjector implements OpProjector {
  LocationProjector({required this.locations});

  final LocationRepository locations;

  final Map<String, List<Op>> _logs = <String, List<Op>>{};
  final Set<String> _seen = <String>{};

  @override
  Future<void> apply(Op op) async {
    if (op.entity != 'locationConsent' || !_seen.add(op.id)) {
      return;
    }
    final log = _logs.putIfAbsent(op.entityId, () => <Op>[])..add(op);
    await _publish(op.entityId, log);
  }

  /// Loads many ops (for example at startup), then rebuilds each pair once.
  Future<void> restore(Iterable<Op> ops) async {
    for (final op in ops) {
      if (op.entity == 'locationConsent' && _seen.add(op.id)) {
        _logs.putIfAbsent(op.entityId, () => <Op>[]).add(op);
      }
    }
    for (final entry in _logs.entries) {
      await _publish(entry.key, entry.value);
    }
  }

  Future<void> _publish(String entityId, List<Op> log) async {
    final consent = reduceLocationConsent(entityId, log);
    if (consent != null) {
      await locations.saveConsent(consent);
    }
  }
}
