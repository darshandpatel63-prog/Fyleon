/// Creates ids and appends operations to the op-log with one device clock.
///
/// With a [signer], every op is signed before it is stored. Production MUST
/// pass one: peers verify signatures and reject unsigned ops (T-26), so an
/// emitter without a signer only works in tests.
library;

import '../core/contracts/contracts.dart';
import '../core/crypto/op_signing.dart';
import '../core/sync/op.dart';
import '../core/sync/op_projector.dart';
import '../core/time/hlc.dart';

final class OpEmitter {
  OpEmitter({
    required this.clock,
    required this.ops,
    this.signer,
    this.localProjector,
  });

  final HlcClock clock;
  final OpStore ops;
  final OpSigner? signer;

  /// Told about every op this device writes, right after it is stored (and
  /// signed). Only for state that cannot be rebuilt from one op alone (see
  /// FamilyProjector): the services already updated their own repositories,
  /// so this must be idempotent. Ops from other devices never come here.
  final OpProjector? localProjector;

  /// A unique id (an HLC string; sorts in creation order).
  String newId() => clock.send().encode();

  Future<void> emit({
    required String entity,
    required String entityId,
    required OpKind kind,
    required String authorMemberId,
    Map<String, Object?> payload = const <String, Object?>{},
    Hlc? stamp,
  }) async {
    final op = Op(
      stamp: stamp ?? clock.send(),
      entity: entity,
      entityId: entityId,
      kind: kind,
      authorMemberId: authorMemberId,
      payload: payload,
    );
    final activeSigner = signer;
    // If signing fails the exception propagates and nothing is stored.
    final stored = activeSigner == null ? op : await activeSigner.sign(op);
    await ops.append(stored);
    await localProjector?.apply(stored);
  }
}
