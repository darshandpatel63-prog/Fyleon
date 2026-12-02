/// Parent setup for a Little One: allow-list, daily limit. Nothing hidden:
/// the child can always see these settings (docs/specs/02).
library;

import '../core/sync/op.dart';
import '../domain/family/family.dart';
import '../domain/family/role.dart';
import '../domain/kids/child_profile.dart';
import '../domain/repositories.dart';
import 'op_emitter.dart';
import 'service_error.dart';

final class ChildProfileService {
  ChildProfileService({
    required this.families,
    required this.children,
    required this.emitter,
  });

  static const int maxDailyLimitMinutes = 720;

  final FamilyRepository families;
  final ChildProfileRepository children;
  final OpEmitter emitter;

  Future<ChildProfile> setup({
    required String parentId,
    required String childId,
    Set<String> extraParentIds = const <String>{},
    Set<String> allowList = const <String>{},
    int dailyLimitMinutes = 60,
  }) async {
    final family = await _requireFamily();
    final parent = family.memberById(parentId);
    final child = family.memberById(childId);
    if (parent == null || child == null) {
      throw const ServiceException(ServiceError.notFound, 'unknown member');
    }
    if (!parent.role.isAdult) {
      throw const ServiceException(ServiceError.notAllowed, 'parents are adults');
    }
    if (child.role != FamilyRole.littleOne) {
      throw const ServiceException(ServiceError.invalid, 'not a Little One');
    }
    final existing = await children.find(childId);
    if (existing != null && !existing.parentIds.contains(parentId)) {
      // Otherwise any adult could take a child over by setting it up again.
      throw const ServiceException(ServiceError.notAllowed, 'not a parent');
    }
    final parents = {parentId, ...extraParentIds};
    if (!parents.every((id) => family.memberById(id)?.role.isAdult ?? false)) {
      throw const ServiceException(ServiceError.invalid, 'bad parents');
    }
    _checkAllowList(family, childId, allowList);
    _checkLimit(dailyLimitMinutes);
    final profile = ChildProfile(
      memberId: childId,
      parentIds: parents,
      contactAllowList: allowList,
      dailyLimitMinutes: dailyLimitMinutes,
    );
    await children.save(profile);
    await _log(parentId, childId, {
      'parents': parents.toList()..sort(),
      'allow': allowList.toList()..sort(),
      'limit': dailyLimitMinutes,
    });
    return profile;
  }

  Future<ChildProfile> updateAllowList({
    required String parentId,
    required String childId,
    required Set<String> allowList,
  }) async {
    final family = await _requireFamily();
    final profile = await _requireParentOf(parentId, childId);
    _checkAllowList(family, childId, allowList);
    final updated = profile.copyWith(contactAllowList: allowList);
    await children.save(updated);
    await _log(parentId, childId, {'allow': allowList.toList()..sort()});
    return updated;
  }

  Future<ChildProfile> setDailyLimit({
    required String parentId,
    required String childId,
    required int minutes,
  }) async {
    final profile = await _requireParentOf(parentId, childId);
    _checkLimit(minutes);
    final updated = profile.copyWith(dailyLimitMinutes: minutes);
    await children.save(updated);
    await _log(parentId, childId, {'limit': minutes});
    return updated;
  }

  void _checkAllowList(Family family, String childId, Set<String> allowList) {
    for (final id in allowList) {
      if (id == childId || family.memberById(id) == null) {
        throw const ServiceException(ServiceError.invalid, 'bad allow-list');
      }
    }
  }

  void _checkLimit(int minutes) {
    if (minutes < 1 || minutes > maxDailyLimitMinutes) {
      throw const ServiceException(ServiceError.invalid, 'bad limit');
    }
  }

  Future<ChildProfile> _requireParentOf(String parentId, String childId) async {
    final profile = await children.find(childId);
    if (profile == null) {
      throw const ServiceException(ServiceError.notFound, 'no profile');
    }
    if (!profile.parentIds.contains(parentId)) {
      throw const ServiceException(ServiceError.notAllowed, 'not a parent');
    }
    return profile;
  }

  Future<void> _log(
    String parentId,
    String childId,
    Map<String, Object?> payload,
  ) {
    return emitter.emit(
      entity: 'child',
      entityId: childId,
      kind: OpKind.set,
      authorMemberId: parentId,
      payload: payload,
    );
  }

  Future<Family> _requireFamily() async {
    final family = await families.current();
    if (family == null) {
      throw const ServiceException(ServiceError.notFound, 'no family');
    }
    return family;
  }
}
