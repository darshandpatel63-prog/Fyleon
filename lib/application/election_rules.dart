/// Receive-side rules for `election` and `electionBallot` ops.
///
/// The aim is that a modified app cannot start an election that excludes
/// people, vote for someone else, or make itself head: every device checks
/// the frozen voter list against its own family and later recounts the votes
/// itself (see FamilyStructureRules for the head change).
library;

import '../core/sync/op.dart';
import '../domain/family/election.dart';
import '../domain/family/family.dart';
import '../domain/family/member.dart';
import '../domain/repositories.dart';
import '../engines/vote/head_engine.dart';
import 'no_confidence_rules.dart';
import 'op_authorizer.dart';

final class ElectionRules {
  const ElectionRules({
    required this.elections,
    required this.proposals,
    this.engine = const HeadElectionEngine(),
  });

  final ElectionRepository elections;
  final NoConfidenceRepository proposals;
  final HeadElectionEngine engine;

  Future<OpAuth> authorize(Op op, Family? family) async {
    if (family == null) {
      return const OpAuth.defer('no_family');
    }
    final author = family.memberById(op.authorMemberId);
    if (author == null) {
      return const OpAuth.defer('unknown_author');
    }
    if (op.entity == 'electionBallot') {
      return _ballot(op, author);
    }
    switch (op.kind) {
      case OpKind.add:
        return _start(op, family, author);
      case OpKind.set:
        return _finish(op, author);
      default:
        return const OpAuth.deny('kind_not_supported');
    }
  }

  Future<OpAuth> _start(Op op, Family family, Member author) async {
    if (!author.role.isAdult) {
      return const OpAuth.deny('adults_only');
    }
    final Election election;
    try {
      election = Election.fromOp(op.entityId, op.payload);
    } on Object {
      return const OpAuth.deny('bad_shape');
    }
    final candidates = election.candidateIds;
    if (candidates.isEmpty ||
        candidates.toSet().length != candidates.length ||
        !candidates.every(election.adultVoterIds.contains) ||
        (election.mode == ElectionMode.unanimousConsent &&
            candidates.length != 1) ||
        election.round < 1 ||
        election.round > 2) {
      return const OpAuth.deny('bad_shape');
    }
    if (election.closesAtMs <= op.stamp.wallMs) {
      return const OpAuth.deny('already_closed');
    }
    // The voter list is frozen by the starter, so a device must not accept
    // someone else's version of it: it has to be exactly the adults.
    for (final id in election.adultVoterIds) {
      final member = family.memberById(id);
      if (member == null) {
        return const OpAuth.defer('voters_unknown');
      }
      if (!member.role.isAdult) {
        return const OpAuth.deny('voters_not_adults');
      }
    }
    if (family.adultIds.any((id) => !election.adultVoterIds.contains(id))) {
      return const OpAuth.deny('voters_exclude_adults');
    }
    if (election.currentHeadId != family.head?.id) {
      return const OpAuth.defer('head_mismatch');
    }
    final previousId = op.payload['prev'];
    if (election.round == 1) {
      if (previousId != null) {
        return const OpAuth.deny('bad_shape');
      }
      return election.mode == ElectionMode.majorityVote
          ? _replacesHead(op, election, family)
          : const OpAuth.allow();
    }
    return _revote(op, election, previousId);
  }

  /// A majority election replaces a sitting head, so it needs a no-confidence
  /// proposal that really passed (2/3 of adults and the cooling time), against
  /// this head, with the old head not standing (spec 01, safeguard 4).
  Future<OpAuth> _replacesHead(Op op, Election election, Family family) async {
    final proposalId = op.payload['proposal'];
    if (proposalId is! String) {
      return const OpAuth.deny('needs_no_confidence');
    }
    final proposal = await proposals.find(proposalId);
    if (proposal == null) {
      return const OpAuth.defer('proposal_unknown');
    }
    if (proposal.targetHeadId != election.currentHeadId ||
        election.candidateIds.contains(proposal.targetHeadId)) {
      return const OpAuth.deny('proposal_mismatch');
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

  /// Round two exists only after a tie in round one.
  Future<OpAuth> _revote(Op op, Election election, Object? previousId) async {
    if (previousId is! String) {
      return const OpAuth.deny('bad_shape');
    }
    final previous = await elections.find(previousId);
    if (previous == null) {
      return const OpAuth.defer('previous_unknown');
    }
    final sameSetup = previous.round == 1 &&
        previous.mode == election.mode &&
        previous.candidateIds.join(',') == election.candidateIds.join(',') &&
        previous.adultVoterIds.length == election.adultVoterIds.length &&
        previous.adultVoterIds.containsAll(election.adultVoterIds);
    if (!sameSetup) {
      return const OpAuth.deny('not_a_revote');
    }
    // Whether it really was a tie depends on votes this device may not have
    // seen yet, and a second round gives nobody power they lack: any adult
    // can start a fresh election anyway. So only the setup and the time are
    // checked here; the head change itself is always recounted.
    return op.stamp.wallMs >= previous.closesAtMs
        ? const OpAuth.allow()
        : const OpAuth.deny('revote_too_early');
  }

  Future<OpAuth> _finish(Op op, Member author) async {
    if (op.payload['finished'] != true) {
      return const OpAuth.deny('bad_shape');
    }
    if (!author.role.isAdult) {
      return const OpAuth.deny('adults_only');
    }
    final election = await elections.find(op.entityId);
    if (election == null) {
      return const OpAuth.defer('election_unknown');
    }
    if (op.stamp.wallMs >= election.closesAtMs) {
      return const OpAuth.allow();
    }
    // Before the closing time it is only valid if everyone has voted.
    final outcome = engine.evaluate(
      mode: election.mode,
      candidateIds: election.candidateIds,
      adultVoterIds: election.adultVoterIds,
      ballots: election.ballots,
      closesAtMs: election.closesAtMs,
      nowMs: op.stamp.wallMs,
      round: election.round,
      currentHeadId: election.currentHeadId,
    );
    return outcome.status == ElectionStatus.open
        ? const OpAuth.defer('election_open')
        : const OpAuth.allow();
  }

  Future<OpAuth> _ballot(Op op, Member author) async {
    if (op.kind != OpKind.set) {
      return const OpAuth.deny('kind_not_supported');
    }
    final parts = op.entityId.split('/');
    final option = op.payload['option'];
    if (parts.length != 2 || option is! String) {
      return const OpAuth.deny('bad_shape');
    }
    if (parts[1] != author.id) {
      return const OpAuth.deny('voter_mismatch');
    }
    final election = await elections.find(parts[0]);
    if (election == null) {
      return const OpAuth.defer('election_unknown');
    }
    if (!election.adultVoterIds.contains(author.id)) {
      return const OpAuth.deny('not_eligible');
    }
    if (op.stamp.wallMs >= election.closesAtMs) {
      return const OpAuth.deny('election_closed');
    }
    final valid = election.mode == ElectionMode.majorityVote
        ? election.candidateIds
        : const <String>[HeadElectionEngine.approveOption];
    return valid.contains(option)
        ? const OpAuth.allow()
        : const OpAuth.deny('bad_choice');
  }
}
