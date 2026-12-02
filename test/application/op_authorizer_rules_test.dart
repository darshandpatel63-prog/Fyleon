import 'package:flutter_test/flutter_test.dart';
import 'package:tuviboo/application/op_authorizer.dart';
import 'package:tuviboo/core/sync/op.dart';
import 'package:tuviboo/core/time/hlc.dart';
import 'package:tuviboo/data/in_memory/in_memory_op_store.dart';
import 'package:tuviboo/domain/chat/message.dart';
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
  late Member little;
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
    little = await env.addMember('Little', FamilyRole.littleOne, headId);
    authorizer = authorizerFor(env);
  });

  group('chat and messages', () {
    late String chatId;
    late String messageId;

    setUp(() async {
      final chat = await env.chat
          .createChat(creatorId: dad.id, memberIds: {teen.id});
      chatId = chat.id;
      messageId = (await env.chat
              .sendMessage(chatId: chatId, senderId: dad.id, text: 'hi'))
          .id;
    });

    Op send(String author, String sender, {String? chat, String id = 'm-new'}) =>
        fake(
          entity: 'message',
          entityId: id,
          kind: OpKind.append,
          author: author,
          payload: <String, Object?>{
            'id': id,
            'chat': chat ?? chatId,
            'sender': sender,
            'kind': MessageKind.text.name,
            'text': 'yo',
          },
        );

    test('impersonating another sender is refused', () async {
      expect(await reason(send(teen.id, dad.id), AuthDecision.deny),
          'sender_mismatch');
    });

    test('a non-member cannot post in the chat', () async {
      expect(await reason(send(little.id, little.id), AuthDecision.deny),
          'not_in_chat');
    });

    test('members may post; unknown chat waits; id must match', () async {
      await reason(send(teen.id, teen.id), AuthDecision.allow);
      expect(await reason(send(teen.id, teen.id, chat: 'zzz'), AuthDecision.defer),
          'chat_unknown');
      final mismatch = fake(
        entity: 'message',
        entityId: 'm-a',
        kind: OpKind.append,
        author: teen.id,
        payload: <String, Object?>{
          'id': 'm-b',
          'chat': chatId,
          'sender': teen.id,
        },
      );
      expect(await reason(mismatch, AuthDecision.deny), 'bad_shape');
    });

    test('only the sender may edit or delete a message', () async {
      Op change(String author, OpKind kind) => fake(
            entity: 'message',
            entityId: messageId,
            kind: kind,
            author: author,
            payload: <String, Object?>{'text': 'changed'},
          );
      expect(await reason(change(teen.id, OpKind.set), AuthDecision.deny),
          'not_sender');
      expect(await reason(change(teen.id, OpKind.remove), AuthDecision.deny),
          'not_sender');
      await reason(change(dad.id, OpKind.set), AuthDecision.allow);
      final unknown = fake(
        entity: 'message',
        entityId: 'missing',
        kind: OpKind.set,
        author: dad.id,
      );
      expect(await reason(unknown, AuthDecision.defer), 'message_unknown');
    });

    test('a chat must include its creator and only family members', () async {
      Op chat(String author, List<Object?> members) => fake(
            entity: 'chat',
            entityId: 'c-new',
            kind: OpKind.add,
            author: author,
            payload: <String, Object?>{'members': members},
          );
      await reason(chat(dad.id, [dad.id, teen.id]), AuthDecision.allow);
      expect(await reason(chat(dad.id, [teen.id]), AuthDecision.deny),
          'creator_not_in_chat');
      // A member this device has not heard of yet: wait, do not refuse.
      expect(await reason(chat(dad.id, [dad.id, 'stranger']), AuthDecision.defer),
          'member_unknown');
      expect(await reason(chat(dad.id, ['x', 5]), AuthDecision.deny),
          'bad_shape');
    });
  });

  group('suvichar', () {
    Op add(String author, String giver, SuvichaarChannel channel) => fake(
          entity: 'suvichar',
          entityId: 'q-new',
          kind: OpKind.add,
          author: author,
          payload: <String, Object?>{
            'id': 'q-new',
            'channel': channel.name,
            'text': 'Be kind',
            'givenBy': giver,
            'createdAt': 1,
            'version': '000000000001:0000:devX',
          },
        );

    test('little ones cannot add; only adults write to the kids channel',
        () async {
      await reason(add(teen.id, teen.id, SuvichaarChannel.family), AuthDecision.allow);
      expect(
          await reason(
              add(little.id, little.id, SuvichaarChannel.family), AuthDecision.deny),
          'not_allowed');
      expect(
          await reason(
              add(teen.id, teen.id, SuvichaarChannel.kids), AuthDecision.deny),
          'not_allowed');
      await reason(add(dad.id, dad.id, SuvichaarChannel.kids), AuthDecision.allow);
    });

    test('the giver must be the author', () async {
      expect(
          await reason(
              add(teen.id, dad.id, SuvichaarChannel.family), AuthDecision.deny),
          'giver_mismatch');
    });

    test('editing: honest attribution only, unknown quote waits', () async {
      final quote = await env.suvichaar.add(
        actorId: dad.id,
        channel: SuvichaarChannel.family,
        text: 'Be kind',
      );
      Op edit(String author, Object? editedBy) => fake(
            entity: 'suvichar',
            entityId: quote.id,
            kind: OpKind.set,
            author: author,
            payload: <String, Object?>{'text': 'x', 'editedBy': editedBy},
          );
      await reason(edit(dad.id, null), AuthDecision.allow);
      await reason(edit(teen.id, teen.id), AuthDecision.allow);
      expect(await reason(edit(teen.id, null), AuthDecision.deny),
          'edit_attribution');
      expect(await reason(edit(teen.id, dad.id), AuthDecision.deny),
          'edit_attribution');
      final missing = fake(
        entity: 'suvichar',
        entityId: 'gone',
        kind: OpKind.remove,
        author: dad.id,
      );
      expect(await reason(missing, AuthDecision.defer), 'quote_unknown');
    });

    test('a little one cannot remove a quote', () async {
      final quote = await env.suvichaar.add(
        actorId: dad.id,
        channel: SuvichaarChannel.family,
        text: 'Be kind',
      );
      final op = fake(
        entity: 'suvichar',
        entityId: quote.id,
        kind: OpKind.remove,
        author: little.id,
      );
      expect(await reason(op, AuthDecision.deny), 'not_allowed');
    });
  });

  group('who may write at all', () {
    test('author who is not (yet) a family member waits', () async {
      final op = fake(
        entity: 'message',
        entityId: 'm',
        kind: OpKind.append,
        author: 'stranger',
      );
      expect(await reason(op, AuthDecision.defer), 'unknown_author');
    });

    test('no family on this device yet waits', () async {
      final empty = Env();
      final op = fake(
        entity: 'message',
        entityId: 'm',
        kind: OpKind.append,
        author: 'someone',
      );
      final result = await authorizerFor(empty).authorize(op);
      expect(result.decision, AuthDecision.defer);
      expect(result.reason, 'no_family');
    });
  });
}
