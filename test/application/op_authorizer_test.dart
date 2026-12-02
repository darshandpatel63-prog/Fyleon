import 'package:flutter_test/flutter_test.dart';
import 'package:tuviboo/application/op_authorizer.dart';
import 'package:tuviboo/application/poll_service.dart';
import 'package:tuviboo/core/sync/op.dart';
import 'package:tuviboo/core/time/hlc.dart';
import 'package:tuviboo/data/in_memory/in_memory_op_store.dart';
import 'package:tuviboo/domain/family/member.dart';
import 'package:tuviboo/domain/family/role.dart';
import 'package:tuviboo/domain/suvichar/suvichar.dart';

import 'test_env.dart';

const int hour = 60 * 60 * 1000;

FamilyOpAuthorizer authorizerFor(Env env) => FamilyOpAuthorizer(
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

Future<List<Op>> allOps(Env env) async =>
    env.ops.opsAfter(await InMemoryOpStore().versionVector());

Op fake({
  required String entity,
  required String entityId,
  required OpKind kind,
  required String author,
  Map<String, Object?> payload = const <String, Object?>{},
  int wallMs = 1000000,
}) =>
    Op(
      stamp: Hlc(wallMs, 0, 'devX'),
      entity: entity,
      entityId: entityId,
      kind: kind,
      authorMemberId: author,
      payload: payload,
    );

void main() {
  late Env env;
  late String headId;
  late Member dad;
  late Member teen;
  late FamilyOpAuthorizer authorizer;

  Future<String> reason(Op op, AuthDecision expected) async {
    final result = await authorizer.authorize(op);
    expect(result.decision, expected, reason: result.reason);
    return result.reason;
  }

  setUp(() async {
    env = Env();
    headId = await env.startFamily();
    dad = await env.addMember('Dad', FamilyRole.adult, headId);
    teen = await env.addMember('Teen', FamilyRole.teen, headId);
    await env.addMember('Little', FamilyRole.littleOne, headId);
    authorizer = authorizerFor(env);
  });

  group('ops written by the real services are all allowed', () {
    test('chat, message edit/delete, poll, vote, suvichar flows', () async {
      final chat = await env.chat
          .createChat(creatorId: dad.id, memberIds: {teen.id});
      final message = await env.chat
          .sendMessage(chatId: chat.id, senderId: dad.id, text: 'hi');
      await env.chat.editMessage(
        actorId: dad.id,
        messageId: message.id,
        newText: 'hello',
      );
      await env.chat.deleteMessage(actorId: dad.id, messageId: message.id);
      final poll = await env.poll.createPoll(
        creatorId: dad.id,
        title: 'Pizza?',
        optionLabels: <String>['Yes', 'No'],
        closesAtMs: env.now + hour,
      );
      await env.poll
          .castVote(pollId: poll.id, voterId: teen.id, optionIds: <String>['o1']);
      final quote = await env.suvichaar.add(
        actorId: dad.id,
        channel: SuvichaarChannel.family,
        text: 'Be kind',
      );
      await env.suvichaar.edit(actorId: teen.id, id: quote.id, text: 'Be very kind');
      await env.suvichaar.edit(actorId: dad.id, id: quote.id, text: 'Be kind!');
      await env.suvichaar.remove(actorId: dad.id, id: quote.id);
      final kidsQuote = await env.suvichaar.add(
        actorId: headId,
        channel: SuvichaarChannel.kids,
        text: 'Be brave',
      );

      // Family-structure ops are checked in family_projector_test.dart
      // against a device that has no family yet (the only honest setting).
      const structure = <String>{'family', 'member', 'join'};
      final ops = (await allOps(env))
          .where((op) =>
              FamilyOpAuthorizer.knownEntities.contains(op.entity) &&
              !structure.contains(op.entity))
          .toList();
      expect(ops.length, greaterThanOrEqualTo(10));
      for (final op in ops) {
        final result = await authorizer.authorize(op);
        expect(result.decision, AuthDecision.allow,
            reason: '${op.entity}/${op.kind.name}: ${result.reason}');
      }
      expect(kidsQuote.channel, SuvichaarChannel.kids);
    });

    test('entities without a rule yet are denied (fail closed)', () async {
      // Replicated by no projector yet: they must never be applied.
      for (final entity in <String>[
        'bridgeMessage', // cross-family messages: no rule until the mesh layer
      ]) {
        final op = fake(
          entity: entity,
          entityId: 'x1',
          kind: OpKind.set,
          author: dad.id,
        );
        expect(await reason(op, AuthDecision.deny), 'no_rule_for_entity',
            reason: entity);
      }
    });
  });

  group('votes', () {
    late String pollId;

    setUp(() async {
      final poll = await env.poll.createPoll(
        creatorId: dad.id,
        title: 'Trip?',
        optionLabels: <String>['Yes', 'No', 'Maybe'],
        closesAtMs: env.now + hour,
        audience: PollAudience.adultsOnly,
        maxChoices: 2,
      );
      pollId = poll.id;
    });

    Op ballot(String author, String voter, List<Object?> options,
            {int wall = 1000000}) =>
        fake(
          entity: 'ballot',
          entityId: '$pollId/$voter',
          kind: OpKind.set,
          author: author,
          payload: <String, Object?>{'options': options},
          wallMs: wall,
        );

    test('a member cannot vote in someone else\'s name', () async {
      expect(await reason(ballot(teen.id, dad.id, ['o1']), AuthDecision.deny),
          'voter_mismatch');
    });

    test('a minor is not eligible in an adults-only poll', () async {
      expect(await reason(ballot(teen.id, teen.id, ['o1']), AuthDecision.deny),
          'not_eligible');
    });

    test('an eligible adult may vote, also with 2 choices', () async {
      await reason(ballot(dad.id, dad.id, ['o1']), AuthDecision.allow);
      await reason(ballot(dad.id, dad.id, ['o1', 'o3']), AuthDecision.allow);
    });

    test('bad choices are refused', () async {
      expect(await reason(ballot(dad.id, dad.id, ['o9']), AuthDecision.deny),
          'bad_choice');
      expect(
          await reason(ballot(dad.id, dad.id, ['o1', 'o2', 'o3']), AuthDecision.deny),
          'bad_choice');
      expect(await reason(ballot(dad.id, dad.id, ['o1', 'o1']), AuthDecision.deny),
          'bad_choice');
      expect(await reason(ballot(dad.id, dad.id, []), AuthDecision.deny),
          'bad_shape');
      expect(await reason(ballot(dad.id, dad.id, [1]), AuthDecision.deny),
          'bad_shape');
    });

    test('a ballot stamped after the poll closed is refused', () async {
      expect(
        await reason(
            ballot(dad.id, dad.id, ['o1'], wall: env.now + hour), AuthDecision.deny),
        'poll_closed',
      );
    });

    test('a ballot for an unknown poll waits (defer)', () async {
      final op = fake(
        entity: 'ballot',
        entityId: 'nope/${dad.id}',
        kind: OpKind.set,
        author: dad.id,
        payload: <String, Object?>{'options': <Object?>['o1']},
      );
      expect(await reason(op, AuthDecision.defer), 'poll_unknown');
    });

    test('a forged poll cannot add outsiders or break the shape', () async {
      Op poll(Map<String, Object?> overrides) => fake(
            entity: 'poll',
            entityId: 'p-new',
            kind: OpKind.add,
            author: dad.id,
            payload: <String, Object?>{
              'title': 'x',
              'options': <Object?>['a', 'b'],
              'closesAt': 5000000,
              'rule': 'plurality',
              'voters': <Object?>[dad.id],
              ...overrides,
            },
          );
      await reason(poll(const <String, Object?>{}), AuthDecision.allow);
      expect(
        await reason(poll(<String, Object?>{'voters': <Object?>['stranger']}),
            AuthDecision.deny),
        'unknown_voter',
      );
      for (final bad in <Map<String, Object?>>[
        <String, Object?>{'options': <Object?>['only']},
        <String, Object?>{'options': <Object?>['a', 'a']},
        <String, Object?>{'closesAt': 'soon'},
        <String, Object?>{'rule': 'dictator'},
        <String, Object?>{'voters': <Object?>[]},
        <String, Object?>{'quorum': 500},
        <String, Object?>{'maxChoices': 5},
        <String, Object?>{'title': '  '},
      ]) {
        expect(await reason(poll(bad), AuthDecision.deny), 'bad_shape',
            reason: '$bad');
      }
    });
  });
}
