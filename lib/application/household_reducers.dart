/// Pure "rebuild one thing from its ops" functions for the everyday family
/// features: tasks, the shopping list, status posts, calendar events and
/// birthdays.
///
/// Each takes ALL ops seen for one entity (in any order, duplicates removed by
/// the caller) and sorts them by HLC, so every device ends with the same
/// result. A removal is final: a later or replayed add or change never
/// brings the thing back. A malformed op from a peer is skipped.
library;

import '../core/sync/op.dart';
import '../domain/household/birthday.dart';
import '../domain/household/calendar_event.dart';
import '../domain/household/shopping_item.dart';
import '../domain/status/status_post.dart';
import '../domain/suvichar/suvichar.dart';
import '../domain/tasks/task_item.dart';

List<Op> _ordered(List<Op> ops) =>
    List<Op>.of(ops)..sort((a, b) => a.stamp.compareTo(b.stamp));

Set<String> _idSet(Object? value) => <String>{
      for (final id in value! as List<Object?>) id! as String,
    };

TaskItem? reduceTask(List<Op> ops) {
  TaskItem? task;
  for (final op in _ordered(ops)) {
    try {
      if (op.kind == OpKind.add && task == null) {
        task = TaskItem(
          id: op.entityId,
          title: (op.payload['title']! as String).trim(),
          createdBy: op.authorMemberId,
          assigneeId: op.payload['assignee'] as String?,
          dueAtMs: op.payload['dueAt'] as int?,
        );
      } else if (op.kind == OpKind.set && task != null && !task.isDone) {
        final at = op.payload['doneAt'];
        task = task.complete(at is int ? at : op.stamp.wallMs);
      }
    } on Object {
      continue;
    }
  }
  return task;
}

ShoppingItem? reduceShopping(List<Op> ops) {
  ShoppingItem? item;
  for (final op in _ordered(ops)) {
    try {
      switch (op.kind) {
        case OpKind.add:
          item ??= ShoppingItem(
            id: op.entityId,
            title: (op.payload['title']! as String).trim(),
            quantity: ((op.payload['qty'] as String?) ?? '').trim(),
            addedBy: op.authorMemberId,
            addedAtMs: op.stamp.wallMs,
          );
        case OpKind.set:
          if (item != null && !item.deleted) {
            item = op.payload['done'] == true
                ? item.markDone(op.authorMemberId, op.stamp.wallMs)
                : item.markOpen();
          }
        case OpKind.remove:
          if (item != null) {
            item = item.markDeleted();
          }
        default:
          break;
      }
    } on Object {
      continue;
    }
  }
  return item;
}

/// Null when the post does not exist or was removed.
StatusPost? reduceStatus(List<Op> ops) {
  StatusPost? post;
  var removed = false;
  for (final op in _ordered(ops)) {
    try {
      if (op.kind == OpKind.add && post == null) {
        post = StatusPost(
          id: op.entityId,
          authorId: op.authorMemberId,
          createdAtMs: op.stamp.wallMs,
          expiresAtMs: op.payload['expiresAt']! as int,
          audienceIds: _idSet(op.payload['audience']),
          text: (op.payload['text'] as String?) ?? '',
          mediaRef: op.payload['media'] as String?,
        );
      } else if (op.kind == OpKind.remove) {
        removed = true;
      }
    } on Object {
      continue;
    }
  }
  return removed ? null : post;
}

RepeatRule _repeat(Object? name) =>
    RepeatRule.values.firstWhere((r) => r.name == name);

CalendarEvent? reduceEvent(List<Op> ops) {
  CalendarEvent? event;
  for (final op in _ordered(ops)) {
    try {
      switch (op.kind) {
        case OpKind.add:
          event ??= CalendarEvent(
            id: op.entityId,
            title: (op.payload['title']! as String).trim(),
            startMs: op.payload['start']! as int,
            endMs: op.payload['end']! as int,
            createdBy: op.authorMemberId,
            attendeeIds: _idSet(op.payload['attendees']),
            allDay: op.payload['allDay'] == true,
            repeat: _repeat(op.payload['repeat']),
          );
        case OpKind.set:
          if (event != null && !event.deleted) {
            event = event.copyWith(
              title: (op.payload['title']! as String).trim(),
              startMs: op.payload['start']! as int,
              endMs: op.payload['end']! as int,
              repeat: _repeat(op.payload['repeat']),
            );
          }
        case OpKind.remove:
          if (event != null) {
            event = event.copyWith(deleted: true);
          }
        default:
          break;
      }
    } on Object {
      continue;
    }
  }
  return event;
}

/// The latest valid `set` wins.
MemberBirthday? reduceBirthday(List<Op> ops) {
  MemberBirthday? birthday;
  for (final op in _ordered(ops)) {
    if (op.kind != OpKind.set) {
      continue;
    }
    try {
      final month = op.payload['month']! as int;
      final day = op.payload['day']! as int;
      final year = op.payload['year'] as int?;
      if (DateKey.tryCreate(2000, month, day) == null ||
          (year != null &&
              (year < 1900 || DateKey.tryCreate(year, month, day) == null))) {
        continue;
      }
      birthday = MemberBirthday(
        memberId: op.entityId,
        month: month,
        day: day,
        year: year,
      );
    } on Object {
      continue;
    }
  }
  return birthday;
}
