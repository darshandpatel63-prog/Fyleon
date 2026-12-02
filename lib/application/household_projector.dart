/// Applies replicated everyday-family ops: `task`, `shopping`, `status`,
/// `event` and `birthday`.
///
/// It keeps the ops it has seen for each thing and rebuilds that thing with
/// the pure functions in household_reducers.dart, so any arrival order, and
/// the same op twice, gives the same result. Ops this device wrote itself
/// arrive through `OpEmitter.localProjector` (the services already saved their
/// own state, and without their own ops a rebuild would be missing the "add").
///
/// After a restart the bootstrap must replay stored ops through the guarded
/// projector first (the op-log also holds ops that were denied).
library;

import '../core/sync/op.dart';
import '../core/sync/op_projector.dart';
import '../domain/repositories.dart';
import 'household_reducers.dart';

final class HouseholdProjector implements OpProjector {
  HouseholdProjector({
    required this.tasks,
    required this.shopping,
    required this.statuses,
    required this.events,
    required this.birthdays,
  });

  final TaskRepository tasks;
  final ShoppingRepository shopping;
  final StatusRepository statuses;
  final EventRepository events;
  final BirthdayRepository birthdays;

  final Map<String, List<Op>> _logs = <String, List<Op>>{};
  final Set<String> _seen = <String>{};

  @override
  Future<void> apply(Op op) async {
    switch (op.entity) {
      case 'task':
      case 'shopping':
      case 'status':
      case 'event':
      case 'birthday':
        if (!_seen.add(op.id)) {
          return;
        }
        final log = _logs.putIfAbsent(_key(op), () => <Op>[])..add(op);
        await _publish(op.entity, op.entityId, log);
    }
  }

  /// Loads many ops (for example at startup), then rebuilds each thing once.
  Future<void> restore(Iterable<Op> ops) async {
    final touched = <String, Op>{};
    for (final op in ops) {
      if (<String>{'task', 'shopping', 'status', 'event', 'birthday'}
              .contains(op.entity) &&
          _seen.add(op.id)) {
        _logs.putIfAbsent(_key(op), () => <Op>[]).add(op);
        touched[_key(op)] = op;
      }
    }
    for (final op in touched.values) {
      await _publish(op.entity, op.entityId, _logs[_key(op)]!);
    }
  }

  String _key(Op op) => '${op.entity}/${op.entityId}';

  Future<void> _publish(String entity, String id, List<Op> log) async {
    switch (entity) {
      case 'task':
        final task = reduceTask(log);
        if (task != null) {
          await tasks.save(task);
        }
      case 'shopping':
        final item = reduceShopping(log);
        if (item != null) {
          await shopping.save(item);
        }
      case 'status':
        final post = reduceStatus(log);
        if (post != null) {
          await statuses.save(post);
        } else if (await statuses.find(id) != null) {
          await statuses.delete(id);
        }
      case 'event':
        final event = reduceEvent(log);
        if (event != null) {
          await events.save(event);
        }
      case 'birthday':
        final birthday = reduceBirthday(log);
        if (birthday != null) {
          await birthdays.save(birthday);
        }
    }
  }
}
