/// Replacing the head: 2/3 of adults (the head cannot vote) + 7 days cooling,
/// then a new election without the old head as candidate.
library;

import '../core/sync/op.dart';
import '../domain/family/election.dart';
import '../domain/family/no_confidence.dart';
import '../domain/repositories.dart';
import '../engines/vote/head_engine.dart';
import 'election_service.dart';
import 'op_emitter.dart';
import 'service_error.dart';

final class NoConfidenceService {
  NoConfidenceService({
    required this.families,
    required this.proposals,
    required this.electionService,
    required this.emitter,
    required this.nowMs,
    this.engine = const NoConfidenceEngine(),
  });

  /// A proposal that never reaches 2/3 expires after 30 days.
  static const int maxLifetimeMs = 30 * 24 * 60 * 60 * 1000;

  final FamilyRepository families;
  final NoConfidenceRepository proposals;
  final ElectionService electionService;
  final OpEmitter emitter;
  final NowMs nowMs;
  final NoConfidenceEngine engine;

  Future<NoConfidenceProposal> propose(String proposerId) async {
    final family = await families.current();
    final head = family?.head;
    final proposer = family?.memberById(proposerId);
    if (family == null || head == null || proposer == null) {
      throw const ServiceException(ServiceError.notFound, 'unknown');
    }
    if (!proposer.role.isAdult || proposer.id == head.id) {
      throw const ServiceException(ServiceError.notAllowed, 'not allowed');
    }
    if (await proposals.active() != null) {
      throw const ServiceException(ServiceError.invalid, 'already running');
    }
    final proposal = NoConfidenceProposal(
      id: emitter.newId(),
      targetHeadId: head.id,
      proposedBy: proposerId,
      startedAtMs: nowMs(),
      approverIds: {proposerId},
    );
    await proposals.save(proposal);
    await emitter.emit(
      entity: 'noConfidence',
      entityId: proposal.id,
      kind: OpKind.add,
      authorMemberId: proposerId,
      payload: {'target': head.id},
    );
    return proposal;
  }

  Future<NoConfidenceProposal> approve({
    required String proposalId,
    required String voterId,
  }) async {
    final proposal = await _requireActive(proposalId);
    final family = await families.current();
    final voter = family?.memberById(voterId);
    if (voter == null) {
      throw const ServiceException(ServiceError.notFound, 'unknown member');
    }
    if (!voter.role.isAdult || voterId == proposal.targetHeadId) {
      throw const ServiceException(ServiceError.notAllowed, 'not allowed');
    }
    final updated = proposal.withApprover(voterId);
    await proposals.save(updated);
    await emitter.emit(
      entity: 'noConfidenceVote',
      entityId: '$proposalId/$voterId',
      kind: OpKind.set,
      authorMemberId: voterId,
    );
    return updated;
  }

  Future<NoConfidenceStatus> statusOf(String proposalId) async {
    final proposal = await _require(proposalId);
    final family = await families.current();
    if (family == null) {
      throw const ServiceException(ServiceError.notFound, 'no family');
    }
    final adults = family.adultIds;
    final approvals = proposal.approverIds
        .where((id) => adults.contains(id) && id != proposal.targetHeadId)
        .length;
    return engine.evaluate(
      adultCount: adults.length,
      approvals: approvals,
      startedAtMs: proposal.startedAtMs,
      nowMs: nowMs(),
    );
  }

  /// When passed, starts a majority election (old head is not a candidate)
  /// and returns it. Returns null if the proposal expired.
  /// [actorId] is the adult whose phone writes the result (default: the
  /// proposer); other devices re-check everything themselves.
  Future<Election?> finalize(String proposalId, {String? actorId}) async {
    final proposal = await _requireActive(proposalId);
    final status = await statusOf(proposalId);
    final now = nowMs();
    final actor = actorId ?? proposal.proposedBy;
    if (status != NoConfidenceStatus.passed) {
      if (now - proposal.startedAtMs > maxLifetimeMs) {
        await proposals.save(proposal.withStatus(ProposalStatus.expired));
        await _emitStatus(proposal, actor, ProposalStatus.expired);
        return null;
      }
      throw const ServiceException(ServiceError.closed, 'not ready');
    }
    final family = await families.current();
    final candidates = [
      for (final id in family!.adultIds)
        if (id != proposal.targetHeadId) id,
    ]..sort();
    if (candidates.isEmpty) {
      throw const ServiceException(ServiceError.invalid, 'no candidates');
    }
    await proposals.save(proposal.withStatus(ProposalStatus.passed));
    await _emitStatus(proposal, actor, ProposalStatus.passed);
    return electionService.startElection(
      starterId: actor,
      mode: ElectionMode.majorityVote,
      candidateIds: candidates,
      closesAtMs: now + ElectionService.revoteDelayMs,
      proposalId: proposal.id,
    );
  }

  Future<void> _emitStatus(
    NoConfidenceProposal proposal,
    String actor,
    ProposalStatus status,
  ) =>
      emitter.emit(
        entity: 'noConfidence',
        entityId: proposal.id,
        kind: OpKind.set,
        authorMemberId: actor,
        payload: {'status': status.name},
      );

  Future<NoConfidenceProposal> _require(String id) async {
    final proposal = await proposals.find(id);
    if (proposal == null) {
      throw const ServiceException(ServiceError.notFound, 'unknown proposal');
    }
    return proposal;
  }

  Future<NoConfidenceProposal> _requireActive(String id) async {
    final proposal = await _require(id);
    if (proposal.status != ProposalStatus.active) {
      throw const ServiceException(ServiceError.closed, 'not active');
    }
    return proposal;
  }
}
