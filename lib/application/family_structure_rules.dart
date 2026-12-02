/// Receive-side rules for the family structure ops (`family`, `member`,
/// `join`). Split out of FamilyOpAuthorizer to keep files small; the outcome
/// type [OpAuth] is shared with it.
library;

import '../core/sync/op.dart';
import '../domain/family/family.dart';
import '../domain/family/join_request.dart';
import '../domain/family/member.dart';
import '../domain/family/role.dart';
import '../domain/repositories.dart';
import '../engines/vote/head_engine.dart';
import 'op_authorizer.dart';

final class FamilyStructureRules {
  const FamilyStructureRules({
    required this.elections,
    this.engine = const HeadElectionEngine(),
  });

  final ElectionRepository elections;
  final HeadElectionEngine engine;

  /// Rules for `family`, `member` and `join` ops (mirror FamilyService).
  ///
  /// Trust anchor: while this device has NO family, the first family ops are
  /// accepted from the paired device that signed them (the signature check
  /// already ran). That is how a new device learns its family. After the
  /// family exists, a second founder or a second family is denied.
  Future<OpAuth> authorize(Op op, Family? family) async {
    switch (op.entity) {
      case 'family':
        return _familyOp(op, family);
      case 'member':
        return _memberOp(op, family);
      default:
        return _joinOp(op, family);
    }
  }

  Future<OpAuth> _familyOp(Op op, Family? family) async {
    if (op.kind != OpKind.set) {
      return const OpAuth.deny('kind_not_supported');
    }
    final name = op.payload['name'];
    final createdAt = op.payload['createdAt'];
    if (name is! String ||
        name.trim().isEmpty ||
        name.length > 200 ||
        (createdAt != null && createdAt is! int)) {
      return const OpAuth.deny('bad_shape');
    }
    if (family == null) {
      return const OpAuth.allow();
    }
    if (op.entityId != family.id) {
      return const OpAuth.deny('other_family');
    }
    final author = family.memberById(op.authorMemberId);
    if (author == null) {
      return const OpAuth.defer('unknown_author');
    }
    return author.role.canManageFamily
        ? const OpAuth.allow()
        : const OpAuth.deny('managers_only');
  }

  Future<OpAuth> _memberOp(Op op, Family? family) async {
    if (family == null) {
      final founder = _memberOf(op.payload);
      final isFounder = op.kind == OpKind.add &&
          founder != null &&
          founder.id == op.entityId &&
          op.entityId == op.authorMemberId &&
          founder.role == FamilyRole.head;
      return isFounder
          ? const OpAuth.allow()
          : const OpAuth.defer('no_family');
    }
    // Shape and headship are judged first: they do not depend on who the
    // author is, and a final "deny" must not wait in the deferred queue.
    final Member? added = op.kind == OpKind.add ? _memberOf(op.payload) : null;
    if (op.kind == OpKind.add) {
      if (added == null ||
          added.id != op.entityId ||
          added.displayName.trim().isEmpty) {
        return const OpAuth.deny('bad_shape');
      }
      if (added.role == FamilyRole.head) {
        return const OpAuth.deny('head_by_election');
      }
    }
    final roleName = op.payload['role'];
    final FamilyRole? askedRole =
        op.kind == OpKind.set && roleName is String ? _roleOf(roleName) : null;
    if (op.kind == OpKind.set) {
      if (askedRole == null) {
        return const OpAuth.deny('bad_shape');
      }
      if (askedRole == FamilyRole.head && op.payload['election'] is! String) {
        return const OpAuth.deny('headship_needs_election');
      }
    }
    final author = family.memberById(op.authorMemberId);
    if (author == null) {
      return const OpAuth.defer('unknown_author');
    }
    switch (op.kind) {
      case OpKind.add:
        final member = added!;
        if (!author.role.isAdult) {
          return const OpAuth.deny('adults_only');
        }
        if (member.role == FamilyRole.coHead && !author.role.canManageFamily) {
          return const OpAuth.deny('managers_only');
        }
        return const OpAuth.allow();
      case OpKind.set:
        final newRole = askedRole!;
        final target = family.memberById(op.entityId);
        if (target == null) {
          return const OpAuth.defer('member_unknown');
        }
        if (askedRole == FamilyRole.head) {
          return _headship(op, author, target);
        }
        if (!author.role.canManageFamily) {
          return const OpAuth.deny('managers_only');
        }
        if (target.role == FamilyRole.head) {
          return const OpAuth.deny('use_election');
        }
        final touchesCoHead =
            newRole == FamilyRole.coHead || target.role == FamilyRole.coHead;
        if (touchesCoHead && !author.role.isHead) {
          return const OpAuth.deny('head_only');
        }
        return const OpAuth.allow();
      case OpKind.remove:
        final target = family.memberById(op.entityId);
        if (target == null) {
          return const OpAuth.defer('member_unknown');
        }
        if (author.id == target.id) {
          return target.role == FamilyRole.head
              ? const OpAuth.deny('hand_over_first')
              : const OpAuth.allow();
        }
        if (!author.role.canManageFamily) {
          return const OpAuth.deny('managers_only');
        }
        if (target.role == FamilyRole.head ||
            (target.role == FamilyRole.coHead && !author.role.isHead)) {
          return const OpAuth.deny('cannot_remove');
        }
        return const OpAuth.allow();
      default:
        return const OpAuth.deny('kind_not_supported');
    }
  }

  /// A head change is believed only after THIS device has recounted the
  /// election it names. The writer of the op can be any adult; what counts is
  /// that the replicated votes elect exactly this member.
  Future<OpAuth> _headship(Op op, Member author, Member target) async {
    if (!author.role.isAdult) {
      return const OpAuth.deny('adults_only');
    }
    if (target.role == FamilyRole.head || !target.role.isAdult) {
      return const OpAuth.deny('bad_target');
    }
    final fromHead = op.payload['fromHead'];
    if (fromHead is! String) {
      return const OpAuth.deny('bad_shape');
    }
    final election = await elections.find(op.payload['election']! as String);
    if (election == null) {
      return const OpAuth.defer('election_unknown');
    }
    if (election.currentHeadId != fromHead) {
      return const OpAuth.deny('election_head_mismatch');
    }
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
    if (outcome.status != ElectionStatus.elected) {
      // Not proven (yet): votes may still be on their way.
      return const OpAuth.defer('election_unproven');
    }
    // Votes this device has not seen yet could still change the result, so
    // a verdict counts only when NO possible missing vote can flip it. That
    // keeps every device's decision the same, whatever order ops arrive in.
    final cast = outcome.tally.values.fold<int>(0, (sum, v) => sum + v);
    final missing = election.adultVoterIds.length - cast;
    if (outcome.electedMemberId != target.id) {
      return missing == 0
          ? const OpAuth.deny('not_the_winner')
          : const OpAuth.defer('election_unproven');
    }
    if (election.mode == ElectionMode.majorityVote) {
      final mine = outcome.tally[target.id] ?? 0;
      var best = 0;
      outcome.tally.forEach((id, votes) {
        if (id != target.id && votes > best) {
          best = votes;
        }
      });
      if (mine <= best + missing) {
        return const OpAuth.defer('election_unsettled');
      }
    }
    return const OpAuth.allow();
  }

  Future<OpAuth> _joinOp(Op op, Family? family) async {
    if (family == null) {
      return const OpAuth.defer('no_family');
    }
    if (op.kind == OpKind.add) {
      // The author is the person asking: not a member yet.
      JoinRequest? request;
      try {
        request = JoinRequest.fromJson(op.payload);
      } on Object {
        return const OpAuth.deny('bad_shape');
      }
      if (request.id != op.entityId ||
          request.status != JoinStatus.pending ||
          request.decidedBy != null ||
          request.displayName.trim().isEmpty ||
          request.requestedRole == FamilyRole.head) {
        return const OpAuth.deny('bad_shape');
      }
      if (op.authorMemberId != op.entityId) {
        return const OpAuth.deny('author_mismatch');
      }
      if (request.familyId != family.id) {
        return const OpAuth.deny('other_family');
      }
      return const OpAuth.allow();
    }
    if (op.kind == OpKind.set) {
      final author = family.memberById(op.authorMemberId);
      if (author == null) {
        return const OpAuth.defer('unknown_author');
      }
      if (!author.role.isAdult) {
        return const OpAuth.deny('adults_only');
      }
      final status = op.payload['status'];
      if (status != JoinStatus.declined.name &&
          status != JoinStatus.approved.name) {
        return const OpAuth.deny('bad_shape');
      }
      return const OpAuth.allow();
    }
    return const OpAuth.deny('kind_not_supported');
  }

  Member? _memberOf(Map<String, Object?> payload) {
    try {
      return Member.fromJson(payload);
    } on Object {
      return null;
    }
  }

  FamilyRole? _roleOf(String name) {
    for (final role in FamilyRole.values) {
      if (role.name == name) {
        return role;
      }
    }
    return null;
  }
}
