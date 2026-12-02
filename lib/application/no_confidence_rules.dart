/// Receive-side rules for `noConfidence` and `noConfidenceVote` ops, and the
/// check other rules use to see that a proposal has really passed.
///
/// Approvals only ever grow, so "2/3 approved and the cooling time is over"
/// cannot flip back to "not reached": a device that has seen enough approvals
/// can believe it. A device that has not (yet) waits.
library;

import '../core/sync/op.dart';
import '../domain/family/family.dart';
import '../domain/family/member.dart';
import '../domain/family/no_confidence.dart';
import '../domain/repositories.dart';
import '../engines/vote/head_engine.dart';
import 'no_confidence_service.dart';
import 'op_authorizer.dart';

/// The same count NoConfidenceService.statusOf makes, at a given time.
NoConfidenceStatus noConfidenceStatusAt(
  NoConfidenceProposal proposal,
  Family family,
  int nowMs, {
  NoConfidenceEngine engine = const NoConfidenceEngine(),
}) {
  final adults = family.adultIds;
  final approvals = proposal.approverIds
      .where((id) => adults.contains(id) && id != proposal.targetHeadId)
      .length;
  return engine.evaluate(
    adultCount: adults.length,
    approvals: approvals,
    startedAtMs: proposal.startedAtMs,
    nowMs: nowMs,
  );
}

final class NoConfidenceRules {
  const NoConfidenceRules({required this.proposals});

  final NoConfidenceRepository proposals;

  Future<OpAuth> authorize(Op op, Family? family) async {
    if (family == null) {
      return const OpAuth.defer('no_family');
    }
    final author = family.memberById(op.authorMemberId);
    if (author == null) {
      return const OpAuth.defer('unknown_author');
    }
    if (op.entity == 'noConfidenceVote') {
      return _approve(op, author);
    }
    switch (op.kind) {
      case OpKind.add:
        return _propose(op, family, author);
      case OpKind.set:
        return _decide(op, family, author);
      default:
        return const OpAuth.deny('kind_not_supported');
    }
  }

  Future<OpAuth> _propose(Op op, Family family, Member author) async {
    final target = op.payload['target'];
    if (target is! String) {
      return const OpAuth.deny('bad_shape');
    }
    if (!author.role.isAdult || author.role.isHead) {
      return const OpAuth.deny('not_allowed');
    }
    // The proposal must be against the head this device knows.
    return target == family.head?.id
        ? const OpAuth.allow()
        : const OpAuth.defer('head_mismatch');
  }

  Future<OpAuth> _approve(Op op, Member author) async {
    if (op.kind != OpKind.set) {
      return const OpAuth.deny('kind_not_supported');
    }
    final parts = op.entityId.split('/');
    if (parts.length != 2) {
      return const OpAuth.deny('bad_shape');
    }
    if (parts[1] != author.id) {
      return const OpAuth.deny('voter_mismatch');
    }
    final proposal = await proposals.find(parts[0]);
    if (proposal == null) {
      return const OpAuth.defer('proposal_unknown');
    }
    if (!author.role.isAdult || author.id == proposal.targetHeadId) {
      return const OpAuth.deny('not_allowed');
    }
    if (op.stamp.wallMs - proposal.startedAtMs > NoConfidenceService.maxLifetimeMs) {
      return const OpAuth.deny('proposal_expired');
    }
    return const OpAuth.allow();
  }

  /// `noConfidence` set: the proposal passed or expired.
  Future<OpAuth> _decide(Op op, Family family, Member author) async {
    final status = op.payload['status'];
    if (status != ProposalStatus.passed.name &&
        status != ProposalStatus.expired.name) {
      return const OpAuth.deny('bad_shape');
    }
    if (!author.role.isAdult) {
      return const OpAuth.deny('adults_only');
    }
    final proposal = await proposals.find(op.entityId);
    if (proposal == null) {
      return const OpAuth.defer('proposal_unknown');
    }
    if (status == ProposalStatus.expired.name) {
      return op.stamp.wallMs - proposal.startedAtMs >
              NoConfidenceService.maxLifetimeMs
          ? const OpAuth.allow()
          : const OpAuth.deny('not_expired_yet');
    }
    switch (noConfidenceStatusAt(proposal, family, op.stamp.wallMs)) {
      case NoConfidenceStatus.passed:
        return const OpAuth.allow();
      case NoConfidenceStatus.cooling:
        return const OpAuth.deny('cooling_period');
      case NoConfidenceStatus.notReached:
        return const OpAuth.defer('approvals_unproven');
    }
  }
}
