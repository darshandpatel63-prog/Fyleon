import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:tuviboo/application/op_authorizer.dart';
import 'package:tuviboo/core/sync/op.dart';
import 'package:tuviboo/domain/family/member.dart';
import 'package:tuviboo/domain/family/role.dart';
import 'package:tuviboo/domain/household/calendar_event.dart';

import '../support/family_replication.dart';
import 'test_env.dart';

const int hour = 60 * 60 * 1000;
const int day = 24 * hour;

/// Everything the family does every day, replayed on a device that starts
/// with no family and sees the ops in any order.
Future<String> summary(Env env) async {
  final lines = <String>[
    for (final t in await env.tasks.all())
      'task ${t.id} ${t.title} by ${t.createdBy} for ${t.assigneeId} '
          'due ${t.dueAtMs} done ${t.doneAtMs}',
    for (final i in await env.shoppingItems.all())
      'shop ${i.id} ${i.title} x${i.quantity} by ${i.addedBy} '
          'done ${i.doneBy}@${i.doneAtMs} deleted ${i.deleted}',
    for (final p in await env.statuses.all())
      'status ${p.id} ${p.authorId} "${p.text}" ${p.mediaRef} '
          'exp ${p.expiresAtMs} to ${(p.audienceIds.toList()..sort())}',
    for (final e in await env.eventItems.all())
      'event ${e.id} ${e.title} ${e.startMs}-${e.endMs} by ${e.createdBy} '
          '${e.repeat.name} allDay ${e.allDay} deleted ${e.deleted} '
          'with ${(e.attendeeIds.toList()..sort())}',
    for (final b in await env.birthdayItems.all())
      'birthday ${b.memberId} ${b.day}/${b.month}/${b.year}',
  ]..sort();
  return lines.join('\n');
}

void main() {
  late Env a;
  late String headId;
  late Member dad;
  late Member teen;

  setUp(() async {
    a = Env(nodeId: 'A');
    headId = await a.startFamily();
    dad = await a.addMember('Dad', FamilyRole.adult, headId);
    teen = await a.addMember('Teen', FamilyRole.teen, headId);
  });

  group('a normal day replicates', () {
    test('tasks, shopping, status, events and birthdays: any order', () async {
      final homework = await a.task.create(
        creatorId: dad.id,
        title: 'Homework',
        assigneeId: teen.id,
        dueAtMs: a.now + day,
      );
      await a.task.create(creatorId: headId, title: 'Pay bill');
      await a.task.complete(actorId: teen.id, taskId: homework.id);

      final milk = await a.shopping.add(actorId: dad.id, title: 'Milk', quantity: '2 L');
      final bread = await a.shopping.add(actorId: teen.id, title: 'Bread');
      await a.shopping.add(actorId: headId, title: 'Rice');
      await a.shopping.toggleDone(actorId: dad.id, id: milk.id);
      await a.shopping.toggleDone(actorId: headId, id: milk.id); // un-tick
      await a.shopping.toggleDone(actorId: headId, id: milk.id); // tick again
      await a.shopping.toggleDone(actorId: dad.id, id: bread.id);
      await a.shopping.remove(actorId: teen.id, id: bread.id);

      await a.status.post(authorId: dad.id, text: 'Reached home');
      final old = await a.status.post(
        authorId: teen.id,
        text: 'Oops',
        audienceIds: {dad.id},
      );
      await a.status.delete(actorId: teen.id, id: old.id);

      final trip = await a.calendar.create(
        creatorId: dad.id,
        title: 'Trip',
        startMs: a.now + 3 * day,
        repeat: RepeatRule.weekly,
      );
      await a.calendar.update(actorId: dad.id, id: trip.id, title: 'Family trip');
      final gone = await a.calendar.create(
        creatorId: headId,
        title: 'Cancelled',
        startMs: a.now + day,
        attendeeIds: {teen.id},
      );
      await a.calendar.delete(actorId: headId, id: gone.id);

      await a.birthdays.set(actorId: teen.id, memberId: teen.id, month: 3, day: 9, year: 2010);
      await a.birthdays.set(actorId: headId, memberId: teen.id, month: 3, day: 10, year: 2010);
      await a.birthdays.set(actorId: dad.id, memberId: dad.id, month: 11, day: 2);

      final expected = await summary(a);
      expect(expected, contains('task'));
      final ops = await replicatedOps(a);
      final orders = <List<Op>>[
        ops,
        ops.reversed.toList(),
        for (var seed = 1; seed <= 12; seed++) ops.toList()..shuffle(Random(seed)),
      ];
      for (final order in orders) {
        final device = Receiver();
        await device.receive(order);
        expect(await summary(device.env), expected);
        expect(device.guarded.denied, 0);
        expect(device.guarded.pendingDeferred, 0);
        expect(device.guarded.projectorErrors, 0);
      }
    });

    test('two ticks on the same item: the later one wins everywhere', () async {
      final milk = await a.shopping.add(actorId: dad.id, title: 'Milk');
      final b = Receiver();
      await b.receive(await replicatedOps(a));
      Op tick(String who, bool done, int wall) => fake('shopping', milk.id,
          OpKind.set, who, {'done': done}, wallMs: wall);
      final first = tick(dad.id, true, 5 * day);
      final second = tick(headId, false, 5 * day + 1);
      for (final order in <List<Op>>[
        [first, second],
        [second, first],
      ]) {
        final device = Receiver();
        await device.receive(await replicatedOps(a));
        await device.receive(order);
        expect((await device.env.shoppingItems.find(milk.id))!.isDone, isFalse);
      }
      expect(b.guarded.denied, 0);
    });

    test('a removal is final: a later add of the same thing changes nothing',
        () async {
      final item = await a.shopping.add(actorId: dad.id, title: 'Milk');
      await a.shopping.remove(actorId: dad.id, id: item.id);
      final post = await a.status.post(authorId: dad.id, text: 'Hi');
      await a.status.delete(actorId: dad.id, id: post.id);
      final b = Receiver();
      await b.receive(await replicatedOps(a));
      await b.household.apply(fake('shopping', item.id, OpKind.add, dad.id,
          {'title': 'Milk'}, wallMs: 9 * day));
      await b.household.apply(fake('status', post.id, OpKind.add, dad.id,
          {'text': 'Hi', 'expiresAt': 9 * day + hour, 'audience': <String>[]},
          wallMs: 9 * day));
      expect((await b.env.shoppingItems.find(item.id))!.deleted, isTrue);
      expect(await b.env.statuses.find(post.id), isNull);
    });
  });

  group('what a modified app cannot do', () {
    late Receiver b;
    late String taskId;
    late String itemId;
    late String postId;
    late String eventId;

    setUp(() async {
      final task = await a.task.create(
        creatorId: dad.id,
        title: 'Garden',
        assigneeId: headId,
      );
      taskId = task.id;
      itemId = (await a.shopping.add(actorId: dad.id, title: 'Milk')).id;
      postId = (await a.status.post(authorId: dad.id, text: 'Hello')).id;
      eventId = (await a.calendar.create(
        creatorId: dad.id,
        title: 'Dinner',
        startMs: a.now + day,
      ))
          .id;
      b = Receiver();
      await b.receive(await replicatedOps(a));
    });

    Future<void> expectReason(Op op, String reason, {bool denied = true}) async {
      final result = await b.authorizer.authorize(op);
      expect(result.reason, reason);
      expect(result.decision,
          denied ? AuthDecision.deny : AuthDecision.defer);
    }

    Op f(String entity, String id, OpKind kind, String author,
            Map<String, Object?> payload) =>
        fake(entity, id, kind, author, payload, wallMs: 3 * day);

    test('tasks', () async {
      await expectReason(
          f('task', taskId, OpKind.set, teen.id, {'doneAt': 1}), 'not_allowed');
      await expectReason(
          f('task', 'zzz', OpKind.set, teen.id, {'doneAt': 1}), 'task_unknown',
          denied: false);
      await expectReason(
          f('task', 't2', OpKind.add, dad.id, {'title': 'x' * 121}), 'bad_shape');
      await expectReason(
          f('task', 't3', OpKind.add, dad.id, {'title': 'Ok', 'assignee': 'ghost'}),
          'member_unknown',
          denied: false);
      expect((await b.authorizer.authorize(
              f('task', taskId, OpKind.set, headId, {'doneAt': 1})))
          .decision, AuthDecision.allow);
    });

    test('shopping', () async {
      await expectReason(f('shopping', itemId, OpKind.remove, teen.id, {}),
          'not_allowed');
      await expectReason(f('shopping', 'zzz', OpKind.set, dad.id, {'done': true}),
          'item_unknown',
          denied: false);
      await expectReason(f('shopping', itemId, OpKind.set, dad.id, {'done': 'yes'}),
          'bad_shape');
      // An adult may clear what is DONE; until the tick is known, wait.
      final other = f('shopping', itemId, OpKind.remove, headId, {});
      expect((await b.authorizer.authorize(other)).decision, AuthDecision.allow);
    });

    test('status', () async {
      await expectReason(f('status', postId, OpKind.remove, teen.id, {}),
          'not_author');
      Map<String, Object?> post({int? expires, List<String>? to, String text = 'x'}) =>
          <String, Object?>{
            'text': text,
            'expiresAt': expires ?? 3 * day + hour,
            'audience': to ?? <String>[],
          };
      await expectReason(
          f('status', 's2', OpKind.add, dad.id, post(expires: 3 * day + 2 * day)),
          'bad_shape');
      await expectReason(
          f('status', 's3', OpKind.add, dad.id, post(to: [dad.id])), 'bad_shape');
      await expectReason(
          f('status', 's4', OpKind.add, dad.id, post(text: ' ')), 'bad_shape');
      await expectReason(
          f('status', 's5', OpKind.add, dad.id, post(to: ['ghost'])),
          'member_unknown',
          denied: false);
    });

    test('events and birthdays', () async {
      await expectReason(
          f('event', eventId, OpKind.remove, teen.id, {}), 'not_allowed');
      await expectReason(
          f('event', eventId, OpKind.set, teen.id,
              {'title': 'Mine', 'start': 1, 'end': 2, 'repeat': 'none'}),
          'not_allowed');
      await expectReason(
          f('event', eventId, OpKind.set, headId,
              {'title': 'Late', 'start': 5, 'end': 2, 'repeat': 'none'}),
          'bad_shape');
      expect((await b.authorizer.authorize(
              f('event', eventId, OpKind.remove, headId, {})))
          .decision, AuthDecision.allow);
      Map<String, Object?> date(int m, int d) =>
          <String, Object?>{'month': m, 'day': d, 'year': null};
      await expectReason(
          f('birthday', teen.id, OpKind.set, dad.id, date(3, 9)), 'not_allowed');
      await expectReason(
          f('birthday', teen.id, OpKind.set, teen.id, date(2, 31)), 'bad_shape');
      await expectReason(
          f('birthday', 'ghost', OpKind.set, headId, date(3, 9)), 'member_unknown',
          denied: false);
      expect((await b.authorizer.authorize(
              f('birthday', teen.id, OpKind.set, headId, date(3, 9))))
          .decision, AuthDecision.allow);
    });
  });
}
