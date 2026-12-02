/// Receive-side rules for `event` and `birthday` ops (see HouseholdRules for
/// the "wait or deny" principle).
library;

import '../core/sync/op.dart';
import '../domain/family/family.dart';
import '../domain/family/member.dart';
import '../domain/family/role.dart';
import '../domain/household/calendar_event.dart';
import '../domain/repositories.dart';
import '../domain/suvichar/suvichar.dart';
import 'event_service.dart';
import 'op_authorizer.dart';

final class CalendarRules {
  const CalendarRules({required this.events, required this.children});

  final EventRepository events;
  final ChildProfileRepository children;

  Future<OpAuth> authorize(Op op, Family? family) async {
    if (family == null) {
      return const OpAuth.defer('no_family');
    }
    final author = family.memberById(op.authorMemberId);
    if (author == null) {
      return const OpAuth.defer('unknown_author');
    }
    return op.entity == 'event'
        ? _event(op, family, author)
        : _birthday(op, family, author);
  }

  bool _repeatOk(Object? name) =>
      name is String && RepeatRule.values.any((r) => r.name == name);

  bool _timesOk(Map<String, Object?> p) {
    final start = p['start'];
    final end = p['end'];
    return start is int && end is int && end >= start;
  }

  Future<OpAuth> _event(Op op, Family family, Member author) async {
    final title = op.payload['title'];
    final titleOk = title is String &&
        title.trim().isNotEmpty &&
        title.length <= EventService.maxTitleLength;
    switch (op.kind) {
      case OpKind.add:
        final attendees = op.payload['attendees'];
        if (!titleOk ||
            !_timesOk(op.payload) ||
            !_repeatOk(op.payload['repeat']) ||
            attendees is! List<Object?> ||
            attendees.any((id) => id is! String)) {
          return const OpAuth.deny('bad_shape');
        }
        return attendees
                .cast<String>()
                .every((id) => family.memberById(id) != null)
            ? const OpAuth.allow()
            : const OpAuth.defer('member_unknown');
      case OpKind.set:
      case OpKind.remove:
        if (op.kind == OpKind.set &&
            (!titleOk ||
                !_timesOk(op.payload) ||
                !_repeatOk(op.payload['repeat']))) {
          return const OpAuth.deny('bad_shape');
        }
        final event = await events.find(op.entityId);
        if (event == null) {
          return const OpAuth.defer('event_unknown');
        }
        return event.createdBy == author.id || author.role.canManageFamily
            ? const OpAuth.allow()
            : const OpAuth.deny('not_allowed');
      default:
        return const OpAuth.deny('kind_not_supported');
    }
  }

  Future<OpAuth> _birthday(Op op, Family family, Member author) async {
    if (op.kind != OpKind.set) {
      return const OpAuth.deny('kind_not_supported');
    }
    final month = op.payload['month'];
    final day = op.payload['day'];
    final year = op.payload['year'];
    if (month is! int ||
        day is! int ||
        DateKey.tryCreate(2000, month, day) == null ||
        (year != null &&
            (year is! int ||
                year < 1900 ||
                DateKey.tryCreate(year, month, day) == null))) {
      return const OpAuth.deny('bad_shape');
    }
    final subject = family.memberById(op.entityId);
    if (subject == null) {
      return const OpAuth.defer('member_unknown');
    }
    // Own birthday, a manager, or a parent of this Little One.
    if (author.id == op.entityId || author.role.canManageFamily) {
      return const OpAuth.allow();
    }
    if (subject.role != FamilyRole.littleOne) {
      return const OpAuth.deny('not_allowed');
    }
    final profile = await children.find(subject.id);
    if (profile == null) {
      return const OpAuth.defer('child_profile_unknown');
    }
    return profile.parentIds.contains(author.id)
        ? const OpAuth.allow()
        : const OpAuth.deny('not_allowed');
  }
}
