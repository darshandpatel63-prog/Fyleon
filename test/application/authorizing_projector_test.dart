import 'package:flutter_test/flutter_test.dart';
import 'package:tuviboo/application/authorizing_projector.dart';
import 'package:tuviboo/application/chat_poll_projector.dart';
import 'package:tuviboo/application/op_authorizer.dart';
import 'package:tuviboo/application/suvichar_projector.dart';
import 'package:tuviboo/core/sync/op.dart';
import 'package:tuviboo/core/sync/op_projector.dart';
import 'package:tuviboo/core/time/hlc.dart';
import 'package:tuviboo/data/in_memory/in_memory_op_store.dart';
import 'package:tuviboo/domain/family/member.dart';
import 'package:tuviboo/domain/family/role.dart';
import 'package:tuviboo/domain/suvichar/suvichar.dart';

import '../support/fake_ads.dart';
import 'test_env.dart';

const int hour = 60 * 60 * 1000;

final class RecordingProjector implements OpProjector {
  final List<Op> seen = <Op>[];
  bool throws = false;

  @override
  Future<void> apply(Op op) async {
    if (throws) {
      throw StateError('boom');
    }
    seen.add(op);
  }
}

final class ThrowingAuthorizer implements OpAuthorizer {
  @override
  Future<OpAuth> authorize(Op op) async => throw StateError('rules crashed');
}

Op fake(String entity, String id, OpKind kind, String author,
        Map<String, Object?> payload, {int wall = 1000000}) =>
    Op(
      stamp: Hlc(wall, 0, 'devX'),
      entity: entity,
      entityId: id,
      kind: kind,
      authorMemberId: author,
      payload: payload,
    );

void main() {
  late Env a; // the device that writes genuine ops
  late Env b; // a second device that receives them
  late String headId;
  late Member dad;
  late Member teen;
  late AuthorizingProjector projectorB;
  late RecordingAdLogger logger;

  Future<List<Op>> knownOpsOfA() async {
    final all = await a.ops.opsAfter(await InMemoryOpStore().versionVector());
    // Device B's family is pre-seeded in setUp, so A's family-structure ops
    // (family/member/join) are left out here; they are covered by
    // family_projector_test.dart, where B starts with no family at all.
    const structure = <String>{'family', 'member', 'join'};
    return all
        .where((op) =>
            FamilyOpAuthorizer.knownEntities.contains(op.entity) &&
            !structure.contains(op.entity))
        .toList();
  }

  setUp(() async {
    a = Env(nodeId: 'A');
    b = Env(nodeId: 'B');
    headId = await a.startFamily();
    dad = await a.addMember('Dad', FamilyRole.adult, headId);
    teen = await a.addMember('Teen', FamilyRole.teen, headId);
    await b.families.save((await a.families.current())!);
    logger = RecordingAdLogger();
    projectorB = AuthorizingProjector(
      inner: CompositeProjector(<OpProjector>[
        ChatPollProjector(chats: b.chats, polls: b.polls),
        SuvichaarProjector(quotes: b.suvichaars),
      ]),
      authorizer: FamilyOpAuthorizer(
        families: b.families,
        chats: b.chats,
        polls: b.polls,
        quotes: b.suvichaars,
        elections: b.elections,
        proposals: b.proposals,
        tasks: b.tasks,
        shopping: b.shoppingItems,
        statuses: b.statuses,
        events: b.eventItems,
        children: b.children,
        bridges: b.bridges,
      ),
      logger: logger,
    );
  });

  group('replication through the authorizing projector', () {
    test('genuine ops arriving in REVERSE order still converge', () async {
      final chat = await a.chat.createChat(
        creatorId: dad.id,
        memberIds: <String>{teen.id},
      );
      final message = await a.chat.sendMessage(
        chatId: chat.id,
        senderId: dad.id,
        text: 'hi',
      );
      await a.chat.editMessage(
        actorId: dad.id,
        messageId: message.id,
        newText: 'hello',
      );
      final poll = await a.poll.createPoll(
        creatorId: dad.id,
        title: 'Pizza?',
        optionLabels: <String>['Yes', 'No'],
        closesAtMs: a.now + hour,
      );
      await a.poll.castVote(
        pollId: poll.id,
        voterId: teen.id,
        optionIds: <String>['o1'],
      );
      final quote = await a.suvichaar.add(
        actorId: dad.id,
        channel: SuvichaarChannel.family,
        text: 'Be kind',
      );

      final ops = await knownOpsOfA();
      for (final op in ops.reversed) {
        await projectorB.apply(op);
      }

      expect(projectorB.denied, 0);
      expect(projectorB.pendingDeferred, 0);
      expect(projectorB.projectorErrors, 0);
      expect(await b.chats.findChat(chat.id), isNotNull);
      final messages = await b.chats.messages(chat.id);
      expect(messages, hasLength(1));
      expect(messages.single.text, 'hello');
      expect(await b.polls.findPoll(poll.id), isNotNull);
      expect(await b.polls.ballots(poll.id), hasLength(1));
      expect(await b.suvichaars.find(quote.id), isNotNull);
    });
  });

  group('forged ops change nothing', () {
    test('vote in another member\'s name and impersonated message', () async {
      final chat = await a.chat.createChat(
        creatorId: dad.id,
        memberIds: <String>{teen.id},
      );
      final poll = await a.poll.createPoll(
        creatorId: dad.id,
        title: 'Pizza?',
        optionLabels: <String>['Yes', 'No'],
        closesAtMs: a.now + hour,
      );
      for (final op in await knownOpsOfA()) {
        await projectorB.apply(op);
      }
      final before = await b.polls.ballots(poll.id);

      final stuffedBallot = fake(
        'ballot',
        '${poll.id}/${dad.id}',
        OpKind.set,
        teen.id, // teen writes, dad's name on the vote
        <String, Object?>{'options': <Object?>['o2']},
      );
      final spoofedMessage = fake(
        'message',
        'm-fake',
        OpKind.append,
        teen.id,
        <String, Object?>{
          'id': 'm-fake',
          'chat': chat.id,
          'sender': dad.id,
          'kind': 'text',
          'text': 'send me money',
        },
      );
      await projectorB.apply(stuffedBallot);
      await projectorB.apply(spoofedMessage);

      expect(projectorB.denied, 2);
      expect(await b.polls.ballots(poll.id), before);
      expect(await b.chats.findMessage('m-fake'), isNull);
      final text = logger.lines.join('\n');
      expect(text, contains('voter_mismatch'));
      expect(text, contains('sender_mismatch'));
      expect(text.contains('send me money'), isFalse);
    });

    test('a denied op never reaches the inner projector', () async {
      final inner = RecordingProjector();
      final guarded = AuthorizingProjector(
        inner: inner,
        authorizer: FamilyOpAuthorizer(
          families: b.families,
          chats: b.chats,
          polls: b.polls,
          quotes: b.suvichaars,
          elections: b.elections,
          proposals: b.proposals,
          tasks: b.tasks,
          shopping: b.shoppingItems,
          statuses: b.statuses,
          events: b.eventItems,
          children: b.children,
          bridges: b.bridges,
        ),
      );
      await guarded.apply(fake('member', 'x', OpKind.add, dad.id, {}));
      expect(inner.seen, isEmpty);
      expect(guarded.denied, 1);
    });
  });

  group('safety nets', () {
    test('an authorizer that crashes = deny (fail closed)', () async {
      final inner = RecordingProjector();
      final guarded = AuthorizingProjector(
        inner: inner,
        authorizer: ThrowingAuthorizer(),
      );
      await guarded.apply(fake('chat', 'c', OpKind.add, 'x', {}));
      expect(inner.seen, isEmpty);
      expect(guarded.denied, 1);
    });

    test('a malformed payload that crashes the projector is contained',
        () async {
      final inner = RecordingProjector()..throws = true;
      final guarded = AuthorizingProjector(
        inner: inner,
        authorizer: FamilyOpAuthorizer(
          families: b.families,
          chats: b.chats,
          polls: b.polls,
          quotes: b.suvichaars,
          elections: b.elections,
          proposals: b.proposals,
          tasks: b.tasks,
          shopping: b.shoppingItems,
          statuses: b.statuses,
          events: b.eventItems,
          children: b.children,
          bridges: b.bridges,
        ),
        logger: logger,
      );
      final chat = fake('chat', 'c1', OpKind.add, dad.id, {
        'members': <Object?>[dad.id],
      });
      await guarded.apply(chat); // must not throw
      expect(guarded.projectorErrors, 1);
      expect(guarded.applied, 0);
    });

    test('the deferred queue is bounded', () async {
      final inner = RecordingProjector();
      final guarded = AuthorizingProjector(
        inner: inner,
        authorizer: FamilyOpAuthorizer(
          families: b.families,
          chats: b.chats,
          polls: b.polls,
          quotes: b.suvichaars,
          elections: b.elections,
          proposals: b.proposals,
          tasks: b.tasks,
          shopping: b.shoppingItems,
          statuses: b.statuses,
          events: b.eventItems,
          children: b.children,
          bridges: b.bridges,
        ),
        maxDeferred: 3,
      );
      for (var i = 0; i < 5; i++) {
        await guarded.apply(fake('ballot', 'nopoll$i/${dad.id}', OpKind.set,
            dad.id, {'options': <Object?>['o1']}, wall: 1000 + i));
      }
      expect(guarded.pendingDeferred, 3);
      expect(guarded.deferredDropped, 2);
    });

    test('the same deferred op is queued only once', () async {
      final guarded = AuthorizingProjector(
        inner: RecordingProjector(),
        authorizer: FamilyOpAuthorizer(
          families: b.families,
          chats: b.chats,
          polls: b.polls,
          quotes: b.suvichaars,
          elections: b.elections,
          proposals: b.proposals,
          tasks: b.tasks,
          shopping: b.shoppingItems,
          statuses: b.statuses,
          events: b.eventItems,
          children: b.children,
          bridges: b.bridges,
        ),
      );
      final op = fake('ballot', 'nopoll/${dad.id}', OpKind.set, dad.id,
          {'options': <Object?>['o1']});
      await guarded.apply(op);
      await guarded.apply(op);
      expect(guarded.pendingDeferred, 1);
    });
  });
}
