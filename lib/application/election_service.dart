/// Head ("મોટું") election. Rules: docs/specs/01 §2.
library;

import '../core/sync/op.dart';
import '../domain/family/election.dart';
import '../domain/repositories.dart';
import '../engines/vote/head_engine.dart';
import '../engines/vote/vote_engine.dart';
import 'family_service.dart';
import 'op_emitter.dart';
import 'service_error.dart';

final class ElectionService {
  ElectionService({
    required this.families,
    required this.elections,
    required this.familyService,
    required this.emitter,
    required this.nowMs,
    this.engine = const HeadElectionEngine(),
  });

  /// A tie is voted again within 48 hours.
  static const int revoteDelayMs = 48 * 60 * 60 * 1000;

  final FamilyRepository families;
  final ElectionRepository elections;
  final FamilyService familyService;
  final OpEmitter emitter;
  final NowMs nowMs;
  final HeadElectionEngine engine;

  /// A majority election replaces a sitting head, so it needs a passed
  /// no-confidence proposal ([proposalId], spec 01 safeguard 4). Only
  /// NoConfidenceService starts one; other devices check the proposal
  /// themselves. A unanimous election (everyone agrees) needs none.
  Future<Election> startElection({
    required String starterId,
    required ElectionMode mode,
    required List<String> candidateIds,
    required int closesAtMs,
    String? proposalId,
  }) async {
    final family = await families.current();
    if (family == null) {
      throw const ServiceException(ServiceError.notFound, 'no family');
    }
    final starter = family.memberById(starterId);
    if (starter == null) {
      throw const ServiceException(ServiceError.notFound, 'unknown member');
    }
    if (!starter.role.isAdult) {
      throw const ServiceException(ServiceError.notAllowed, 'adults only');
    }
    if (mode == ElectionMode.majorityVote && proposalId == null) {
      throw const ServiceException(ServiceError.notAllowed, 'needs no-confidence');
    }
    if (await elections.active() != null) {
      throw const ServiceException(ServiceError.invalid, 'already running');
    }
    final adults = family.adultIds;
    if (candidateIds.isEmpty ||
        !candidateIds.every(adults.contains) ||
        (mode == ElectionMode.unanimousConsent && candidateIds.length != 1) ||
        closesAtMs <= nowMs()) {
      throw const ServiceException(ServiceError.invalid, 'bad election');
    }
    final election = Election(
      id: emitter.newId(),
      mode: mode,
      candidateIds: candidateIds,
      adultVoterIds: adults,
      closesAtMs: closesAtMs,
      currentHeadId: family.head?.id,
    );
    await elections.save(election);
    await emitter.emit(
      entity: 'election',
      entityId: election.id,
      kind: OpKind.add,
      authorMemberId: starterId,
      payload: election.toOpPayload(proposalId: proposalId),
    );
    return election;
  }

  Future<void> castVote({
    required String electionId,
    required String voterId,
    required String optionId,
  }) async {
    final election = await _require(electionId);
    if (election.finished) {
      throw const ServiceException(ServiceError.closed, 'finished');
    }
    if (!election.adultVoterIds.contains(voterId)) {
      throw const ServiceException(ServiceError.notAllowed, 'not eligible');
    }
    final now = nowMs();
    if (now >= election.closesAtMs) {
      throw const ServiceException(ServiceError.closed, 'closed');
    }
    final valid = election.mode == ElectionMode.majorityVote
        ? election.candidateIds
        : const [HeadElectionEngine.approveOption];
    if (!valid.contains(optionId)) {
      throw const ServiceException(ServiceError.invalid, 'bad option');
    }
    await elections.save(
      election.withBallot(
        Ballot(voterId: voterId, optionIds: [optionId], castAtMs: now),
      ),
    );
    await emitter.emit(
      entity: 'electionBallot',
      entityId: '$electionId/$voterId',
      kind: OpKind.set,
      authorMemberId: voterId,
      payload: {'option': optionId},
    );
  }

  /// Counts the votes. Applies the result (headship / re-vote / keep).
  ///
  /// [actorId] is the adult whose device writes the result ops. Any adult may
  /// do it: other devices recount the votes themselves, so they never have to
  /// trust the finalizer. Default: the winner, else the current head.
  Future<ElectionOutcome> finalize(String electionId, {String? actorId}) async {
    final election = await _require(electionId);
    if (election.finished) {
      throw const ServiceException(ServiceError.invalid, 'already finished');
    }
    final now = nowMs();
    final outcome = engine.evaluate(
      mode: election.mode,
      candidateIds: election.candidateIds,
      adultVoterIds: election.adultVoterIds,
      ballots: election.ballots,
      closesAtMs: election.closesAtMs,
      nowMs: now,
      round: election.round,
      currentHeadId: election.currentHeadId,
    );
    final actor = actorId ??
        outcome.electedMemberId ??
        election.currentHeadId ??
        (election.adultVoterIds.toList()..sort()).first;
    switch (outcome.status) {
      case ElectionStatus.open:
        throw const ServiceException(ServiceError.closed, 'still open');
      case ElectionStatus.elected:
        final winner = outcome.electedMemberId;
        if (winner != null && winner != election.currentHeadId) {
          await familyService.transferHeadship(
            newHeadId: winner,
            actorId: actor,
            electionId: election.id,
          );
        }
        await elections.save(election.finish());
        await _emitFinished(election, actor);
      case ElectionStatus.revote:
        await elections.save(election.finish());
        await _emitFinished(election, actor);
        final next = election.nextRound(emitter.newId(), now + revoteDelayMs);
        await elections.save(next);
        await emitter.emit(
          entity: 'election',
          entityId: next.id,
          kind: OpKind.add,
          authorMemberId: actor,
          payload: next.toOpPayload(previousId: election.id),
        );
      case ElectionStatus.keepCurrent:
      case ElectionStatus.rejected:
        await elections.save(election.finish());
        await _emitFinished(election, actor);
    }
    return outcome;
  }

  Future<void> _emitFinished(Election election, String actor) => emitter.emit(
        entity: 'election',
        entityId: election.id,
        kind: OpKind.set,
        authorMemberId: actor,
        payload: {'finished': true},
      );

  Future<Election> _require(String id) async {
    final election = await elections.find(id);
    if (election == null) {
      throw const ServiceException(ServiceError.notFound, 'unknown election');
    }
    return election;
  }
}
