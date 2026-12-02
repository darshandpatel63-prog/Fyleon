/// Receive-side rules for `task`, `shopping` and `status` ops. They mirror
/// what the services check on the device that writes the op, so a modified
/// app cannot do more than the real one.
///
/// Rule of thumb used throughout: when the answer depends on something this
/// device may not have received yet (a task, an item, a member), the op waits
/// (`defer`); a "deny" is only given for things that are wrong whatever else
/// arrives. That keeps every device's decision the same in any arrival order.
library;

import '../core/sync/op.dart';
import '../domain/family/family.dart';
import '../domain/family/member.dart';
import '../domain/family/role.dart';
import '../domain/repositories.dart';
import '../domain/status/status_post.dart';
import 'op_authorizer.dart';
import 'shopping_service.dart';
import 'status_service.dart';
import 'task_service.dart';

final class HouseholdRules {
  const HouseholdRules({
    required this.tasks,
    required this.shopping,
    required this.statuses,
    required this.children,
  });

  final ChildProfileRepository children;
  final TaskRepository tasks;
  final ShoppingRepository shopping;
  final StatusRepository statuses;

  Future<OpAuth> authorize(Op op, Family? family) async {
    if (family == null) {
      return const OpAuth.defer('no_family');
    }
    final author = family.memberById(op.authorMemberId);
    if (author == null) {
      return const OpAuth.defer('unknown_author');
    }
    switch (op.entity) {
      case 'task':
        return _task(op, family, author);
      case 'shopping':
        return _shopping(op, author);
      default:
        return _status(op, family, author);
    }
  }

  bool _text(Object? value, int max) =>
      value is String && value.trim().isNotEmpty && value.length <= max;

  Future<OpAuth> _task(Op op, Family family, Member author) async {
    switch (op.kind) {
      case OpKind.add:
        final assignee = op.payload['assignee'];
        final due = op.payload['dueAt'];
        if (!_text(op.payload['title'], TaskService.maxTitleLength) ||
            (assignee != null && assignee is! String) ||
            (due != null && due is! int)) {
          return const OpAuth.deny('bad_shape');
        }
        if (assignee is String && family.memberById(assignee) == null) {
          return const OpAuth.defer('member_unknown');
        }
        return const OpAuth.allow();
      case OpKind.set:
        if (op.payload['doneAt'] is! int) {
          return const OpAuth.deny('bad_shape');
        }
        final task = await tasks.find(op.entityId);
        if (task == null) {
          return const OpAuth.defer('task_unknown');
        }
        final allowed = author.id == task.assigneeId ||
            author.id == task.createdBy ||
            author.role.canManageFamily;
        return allowed
            ? const OpAuth.allow()
            : const OpAuth.deny('not_allowed');
      default:
        return const OpAuth.deny('kind_not_supported');
    }
  }

  Future<OpAuth> _shopping(Op op, Member author) async {
    switch (op.kind) {
      case OpKind.add:
        final qty = op.payload['qty'];
        if (!_text(op.payload['title'], ShoppingService.maxTitleLength) ||
            (qty != null && (qty is! String || qty.length > 30))) {
          return const OpAuth.deny('bad_shape');
        }
        return const OpAuth.allow();
      case OpKind.set:
        if (op.payload['done'] is! bool) {
          return const OpAuth.deny('bad_shape');
        }
        return await shopping.find(op.entityId) == null
            ? const OpAuth.defer('item_unknown')
            : const OpAuth.allow();
      case OpKind.remove:
        final item = await shopping.find(op.entityId);
        if (item == null) {
          return const OpAuth.defer('item_unknown');
        }
        if (item.addedBy == author.id || author.role.canManageFamily) {
          return const OpAuth.allow();
        }
        if (!author.role.isAdult) {
          return const OpAuth.deny('not_allowed');
        }
        // "Clear what is done" is for adults; whether it IS done depends on
        // a tick this device may not have yet.
        return item.isDone
            ? const OpAuth.allow()
            : const OpAuth.defer('item_not_done_yet');
      default:
        return const OpAuth.deny('kind_not_supported');
    }
  }

  Future<OpAuth> _status(Op op, Family family, Member author) async {
    switch (op.kind) {
      case OpKind.add:
        final text = op.payload['text'];
        final media = op.payload['media'];
        final expires = op.payload['expiresAt'];
        final audience = op.payload['audience'];
        final hasText = text is String && text.trim().isNotEmpty;
        if ((text != null && text is! String) ||
            (text is String && text.length > StatusService.maxTextLength) ||
            (media != null && media is! String) ||
            (!hasText && media == null) ||
            expires is! int ||
            expires <= op.stamp.wallMs ||
            expires > op.stamp.wallMs + StatusPost.defaultLifetimeMs ||
            audience is! List<Object?> ||
            audience.any((id) => id is! String)) {
          return const OpAuth.deny('bad_shape');
        }
        for (final id in audience.cast<String>()) {
          if (id == author.id) {
            return const OpAuth.deny('bad_shape');
          }
          if (family.memberById(id) == null) {
            return const OpAuth.defer('member_unknown');
          }
        }
        if (author.role == FamilyRole.littleOne) {
          // A Little One's audience is limited to parents and the allow-list.
          final profile = await children.find(author.id);
          if (profile == null) {
            return const OpAuth.defer('child_profile_unknown');
          }
          if (!audience.cast<String>().every(profile.canContact)) {
            return const OpAuth.deny('child_audience_not_allowed');
          }
        }
        return const OpAuth.allow();
      case OpKind.remove:
        final post = await statuses.find(op.entityId);
        if (post == null) {
          return const OpAuth.defer('status_unknown');
        }
        return post.authorId == author.id
            ? const OpAuth.allow()
            : const OpAuth.deny('not_author');
      default:
        return const OpAuth.deny('kind_not_supported');
    }
  }
}
