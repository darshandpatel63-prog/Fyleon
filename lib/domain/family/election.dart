/// State of a head election (see HeadElectionEngine).
library;

import '../../engines/vote/head_engine.dart';
import '../../engines/vote/vote_engine.dart';

final class Election {
  Election({
    required this.id,
    required this.mode,
    required List<String> candidateIds,
    required Set<String> adultVoterIds,
    required this.closesAtMs,
    this.round = 1,
    this.currentHeadId,
    this.finished = false,
    List<Ballot> ballots = const <Ballot>[],
  })  : candidateIds = List<String>.unmodifiable(candidateIds),
        adultVoterIds = Set<String>.unmodifiable(adultVoterIds),
        ballots = List<Ballot>.unmodifiable(ballots);

  /// Builds an election from a replicated op. Throws [FormatException] or
  /// [TypeError] on a malformed payload (callers reading network data catch).
  factory Election.fromOp(String id, Map<String, Object?> payload) {
    final modeName = payload['mode'] as String;
    List<String> strings(Object? value) => <String>[
          for (final item in value! as List<Object?>) item! as String,
        ];
    return Election(
      id: id,
      mode: ElectionMode.values.firstWhere(
        (m) => m.name == modeName,
        orElse: () => throw FormatException('Unknown mode: $modeName'),
      ),
      candidateIds: strings(payload['candidates']),
      adultVoterIds: strings(payload['voters']).toSet(),
      closesAtMs: payload['closesAt']! as int,
      round: (payload['round'] as int?) ?? 1,
      currentHeadId: payload['currentHead'] as String?,
    );
  }

  final String id;
  final ElectionMode mode;
  final List<String> candidateIds;

  /// Frozen at the start: only these adults may vote.
  final Set<String> adultVoterIds;
  final int closesAtMs;
  final int round;
  final String? currentHeadId;
  final bool finished;
  final List<Ballot> ballots;

  /// Everything other devices need to rebuild this election (the frozen
  /// voter list and the head at the start are part of it on purpose: a device
  /// must never guess who was allowed to vote).
  Map<String, Object?> toOpPayload({String? previousId, String? proposalId}) =>
      <String, Object?>{
        'mode': mode.name,
        'candidates': candidateIds,
        'voters': (adultVoterIds.toList()..sort()),
        'closesAt': closesAtMs,
        'round': round,
        'currentHead': currentHeadId,
        if (previousId != null) 'prev': previousId,
        if (proposalId != null) 'proposal': proposalId,
      };

  Election withBallot(Ballot ballot) => _copy(ballots: [...ballots, ballot]);

  Election finish() => _copy(finished: true);

  /// Second round after a tie, with a fresh closing time.
  Election nextRound(String newId, int newClosesAtMs) => Election(
        id: newId,
        mode: mode,
        candidateIds: candidateIds,
        adultVoterIds: adultVoterIds,
        closesAtMs: newClosesAtMs,
        round: round + 1,
        currentHeadId: currentHeadId,
      );

  Election _copy({bool? finished, List<Ballot>? ballots}) => Election(
        id: id,
        mode: mode,
        candidateIds: candidateIds,
        adultVoterIds: adultVoterIds,
        closesAtMs: closesAtMs,
        round: round,
        currentHeadId: currentHeadId,
        finished: finished ?? this.finished,
        ballots: ballots ?? this.ballots,
      );
}
