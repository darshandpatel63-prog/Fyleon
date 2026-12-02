/// Applies replicated no-confidence ops: the proposal (`noConfidence`) and
/// the approvals (`noConfidenceVote`). An approval is a set member, so the
/// same approval twice, or in any order, gives the same proposal.
library;

import '../core/sync/op.dart';
import '../core/sync/op_projector.dart';
import '../domain/family/no_confidence.dart';
import '../domain/repositories.dart';

final class NoConfidenceProjector implements OpProjector {
  NoConfidenceProjector({required this.proposals});

  final NoConfidenceRepository proposals;

  @override
  Future<void> apply(Op op) async {
    switch (op.entity) {
      case 'noConfidence':
        await _proposal(op);
      case 'noConfidenceVote':
        await _approval(op);
    }
  }

  Future<void> _proposal(Op op) async {
    final existing = await proposals.find(op.entityId);
    if (op.kind == OpKind.add) {
      if (existing == null) {
        await proposals.save(
          NoConfidenceProposal(
            id: op.entityId,
            targetHeadId: op.payload['target']! as String,
            proposedBy: op.authorMemberId,
            startedAtMs: op.stamp.wallMs,
            approverIds: <String>{op.authorMemberId},
          ),
        );
      }
      return;
    }
    if (op.kind == OpKind.set && existing != null && existing.status == ProposalStatus.active) {
      final status = ProposalStatus.values
          .where((s) => s.name == op.payload['status'] && s != ProposalStatus.active);
      if (status.isNotEmpty) {
        await proposals.save(existing.withStatus(status.first));
      }
    }
  }

  Future<void> _approval(Op op) async {
    final parts = op.entityId.split('/');
    if (parts.length != 2) {
      return;
    }
    final proposal = await proposals.find(parts[0]);
    if (proposal == null || proposal.approverIds.contains(parts[1])) {
      return;
    }
    await proposals.save(proposal.withApprover(parts[1]));
  }
}
