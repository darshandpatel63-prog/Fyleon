/// Shared helpers for the family replication tests: a receiving device that
/// has no family yet, and fake peer ops with unique stamps.
library;

import 'dart:convert';

import 'package:tuviboo/application/authorizing_projector.dart';
import 'package:tuviboo/application/bridge_projector.dart';
import 'package:tuviboo/application/chat_poll_projector.dart';
import 'package:tuviboo/application/child_profile_projector.dart';
import 'package:tuviboo/application/election_projector.dart';
import 'package:tuviboo/application/file_projector.dart';
import 'package:tuviboo/application/family_projector.dart';
import 'package:tuviboo/application/household_projector.dart';
import 'package:tuviboo/application/location_projector.dart';
import 'package:tuviboo/application/no_confidence_projector.dart';
import 'package:tuviboo/application/op_authorizer.dart';
import 'package:tuviboo/core/sync/op.dart';
import 'package:tuviboo/core/sync/op_projector.dart';
import 'package:tuviboo/core/time/hlc.dart';
import 'package:tuviboo/data/in_memory/in_memory_op_store.dart';
import 'package:tuviboo/domain/family/family.dart';
import 'package:tuviboo/domain/family/join_request.dart';

import '../application/test_env.dart';

const Set<String> kStructureEntities = <String>{'family', 'member', 'join'};

/// Everything that replicates family life: structure plus elections.
const Set<String> kReplicatedEntities = <String>{
  'family',
  'member',
  'join',
  'election',
  'electionBallot',
  'noConfidence',
  'noConfidenceVote',
  'task',
  'shopping',
  'status',
  'event',
  'birthday',
  'child',
  'locationConsent',
  'file',
  'bridgeApproval',
  'chat',
  'message',
  'poll',
  'ballot',
};

Future<List<Op>> structureOps(Env env) async {
  final all = await env.ops.opsAfter(await InMemoryOpStore().versionVector());
  return all.where((op) => kStructureEntities.contains(op.entity)).toList()
    ..sort((a, b) => a.stamp.compareTo(b.stamp));
}

/// All replicated ops of a device, oldest first.
Future<List<Op>> replicatedOps(Env env) async {
  final all = await env.ops.opsAfter(await InMemoryOpStore().versionVector());
  return all.where((op) => kReplicatedEntities.contains(op.entity)).toList()
    ..sort((a, b) => a.stamp.compareTo(b.stamp));
}

String snap(Family? family) =>
    family == null ? 'none' : jsonEncode(family.toJson());

String snapJoin(JoinRequest? request) =>
    request == null ? 'none' : jsonEncode(request.toJson());

int _fakeCounter = 0;

Op fake(
  String entity,
  String entityId,
  OpKind kind,
  String author,
  Map<String, Object?> payload, {
  int wallMs = 2000000,
}) =>
    Op(
      stamp: Hlc(wallMs, _fakeCounter++, 'devX'),
      entity: entity,
      entityId: entityId,
      kind: kind,
      authorMemberId: author,
      payload: payload,
    );

/// A device that has no family yet and learns it from ops.
final class Receiver {
  Receiver() : env = Env(nodeId: 'B') {
    raw = FamilyProjector(families: env.families, joinRequests: env.joins);
    household = HouseholdProjector(
      tasks: env.tasks,
      shopping: env.shoppingItems,
      statuses: env.statuses,
      events: env.eventItems,
      birthdays: env.birthdayItems,
    );
    authorizer = FamilyOpAuthorizer(
      families: env.families,
      chats: env.chats,
      polls: env.polls,
      quotes: env.suvichaars,
      elections: env.elections,
      proposals: env.proposals,
      tasks: env.tasks,
      shopping: env.shoppingItems,
      statuses: env.statuses,
      events: env.eventItems,
      children: env.children,
      bridges: env.bridges,
    );
    guarded = AuthorizingProjector(
      inner: CompositeProjector(<OpProjector>[
        raw,
        ElectionProjector(elections: env.elections),
        NoConfidenceProjector(proposals: env.proposals),
        household,
        ChildProfileProjector(children: env.children),
        LocationProjector(locations: env.locations),
        FileProjector(files: env.files),
        BridgeProjector(bridges: env.bridges),
        ChatPollProjector(chats: env.chats, polls: env.polls),
      ]),
      authorizer: authorizer,
    );
  }

  final Env env;
  late final FamilyProjector raw;
  late final HouseholdProjector household;
  late final FamilyOpAuthorizer authorizer;
  late final AuthorizingProjector guarded;

  Future<void> receive(Iterable<Op> ops) async {
    for (final op in ops) {
      await guarded.apply(op);
    }
  }
}

