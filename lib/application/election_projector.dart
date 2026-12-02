/// Applies replicated head-election ops: the election itself (`election`) and
/// the votes (`electionBallot`). State based, like the poll projector: the
/// election carries its ballots, and the vote engine counts only the latest
/// valid ballot of each voter, so a ballot applied twice or in any order gives
/// the same result.
///
/// The head change that follows an election is NOT applied here: it is a
/// `member` op, checked against the recount in FamilyStructureRules.
library;

import '../core/sync/op.dart';
import '../core/sync/op_projector.dart';
import '../domain/family/election.dart';
import '../domain/repositories.dart';
import '../engines/vote/vote_engine.dart';

final class ElectionProjector implements OpProjector {
  ElectionProjector({required this.elections});

  final ElectionRepository elections;

  @override
  Future<void> apply(Op op) async {
    switch (op.entity) {
      case 'election':
        await _election(op);
      case 'electionBallot':
        await _ballot(op);
    }
  }

  Future<void> _election(Op op) async {
    final existing = await elections.find(op.entityId);
    if (op.kind == OpKind.add) {
      if (existing == null) {
        await elections.save(Election.fromOp(op.entityId, op.payload));
      }
      return;
    }
    if (op.kind == OpKind.set &&
        op.payload['finished'] == true &&
        existing != null &&
        !existing.finished) {
      await elections.save(existing.finish());
    }
  }

  Future<void> _ballot(Op op) async {
    final parts = op.entityId.split('/');
    final option = op.payload['option'];
    if (parts.length != 2 || option is! String) {
      return;
    }
    final election = await elections.find(parts[0]);
    if (election == null) {
      return;
    }
    final ballot = Ballot(
      voterId: parts[1],
      optionIds: <String>[option],
      castAtMs: op.stamp.wallMs,
    );
    final already = election.ballots.any(
      (b) =>
          b.voterId == ballot.voterId &&
          b.castAtMs == ballot.castAtMs &&
          b.optionIds.join(',') == option,
    );
    if (!already) {
      await elections.save(election.withBallot(ballot));
    }
  }
}
