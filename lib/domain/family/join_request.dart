/// A request to join the family (approved by an adult). See docs/specs/01 §4.
library;

import 'role.dart';

enum JoinStatus { pending, approved, declined }

final class JoinRequest {
  const JoinRequest({
    required this.id,
    required this.familyId,
    required this.displayName,
    required this.requestedAtMs,
    this.requestedRole = FamilyRole.adult,
    this.status = JoinStatus.pending,
    this.decidedBy,
    this.decidedAtMs,
  });

  /// Throws [FormatException] / [TypeError] on a malformed payload (callers
  /// that read network data must catch both).
  factory JoinRequest.fromJson(Map<String, Object?> json) => JoinRequest(
        id: json['id'] as String,
        familyId: json['family'] as String,
        displayName: json['name'] as String,
        requestedAtMs: json['requestedAt'] as int,
        requestedRole: FamilyRole.fromName(json['role'] as String),
        status: JoinStatus.values.firstWhere(
          (s) => s.name == json['status'],
          orElse: () => throw FormatException('Unknown status: ${json['status']}'),
        ),
        decidedBy: json['decidedBy'] as String?,
        decidedAtMs: json['decidedAt'] as int?,
      );

  final String id;
  final String familyId;
  final String displayName;
  final int requestedAtMs;
  final FamilyRole requestedRole;
  final JoinStatus status;
  final String? decidedBy;
  final int? decidedAtMs;

  bool get isPending => status == JoinStatus.pending;

  JoinRequest decide(JoinStatus next, String by, int atMs) => JoinRequest(
        id: id,
        familyId: familyId,
        displayName: displayName,
        requestedAtMs: requestedAtMs,
        requestedRole: requestedRole,
        status: next,
        decidedBy: by,
        decidedAtMs: atMs,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'family': familyId,
        'name': displayName,
        'requestedAt': requestedAtMs,
        'role': requestedRole.name,
        'status': status.name,
        'decidedBy': decidedBy,
        'decidedAt': decidedAtMs,
      };
}
