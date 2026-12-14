import 'dart:math';

import 'firestore_codec.dart';
import 'member.dart';

/// A one-time code an owner shares (by phone, Telegram…) so someone can join
/// the building with a given set of roles.
///
/// Stored at the top level (`invites/{code}`) because the person joining is
/// not a member yet and can't read anything inside the building.
class Invite {
  const Invite({
    required this.code,
    required this.buildingId,
    required this.buildingName,
    required this.roles,
    this.note = '',
    required this.createdBy,
    required this.createdByName,
    required this.createdAt,
    required this.expiresAt,
    this.usedBy,
    this.usedAt,
  });

  final String code;
  final String buildingId;
  final String buildingName;

  /// What the joiner becomes — at least one role, stored in enum order so
  /// the rules can compare it to the membership with a plain `==`.
  final Set<MemberRole> roles;

  /// Becomes the member's note, e.g. "30% share" or "External accountant".
  final String note;
  final String createdBy;
  final String createdByName;
  final DateTime createdAt;
  final DateTime expiresAt;
  final String? usedBy;
  final DateTime? usedAt;

  static const validity = Duration(days: 7);

  /// No 0/O or 1/I — codes get read out over the phone.
  static const _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  static String newCode([Random? random]) {
    final r = random ?? Random.secure();
    return List.generate(10, (_) => _alphabet[r.nextInt(_alphabet.length)]).join();
  }

  /// Accepts what people actually type: lower case, spaces, dashes.
  static String normalize(String typed) => typed.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

  /// "ABCDE-FGHJK" for display.
  String get pretty => code.length == 10 ? '${code.substring(0, 5)}-${code.substring(5)}' : code;

  /// "Owner + Finance" — what the joiner becomes, for the confirmation text.
  String get roleLabel => rolesLabel(roles);

  String? problemAt(DateTime now) {
    if (usedBy != null) return 'This invite has already been used.';
    if (!now.isBefore(expiresAt)) return 'This invite has expired. Ask the owner for a new one.';
    return null;
  }

  Map<String, Object?> toMap() => {
        'buildingId': buildingId,
        'buildingName': buildingName,
        'roles': [for (final r in rolesInOrder(roles)) r.name],
        'note': note,
        'createdBy': createdBy,
        'createdByName': createdByName,
        'createdAt': createdAt,
        'expiresAt': expiresAt,
        'usedBy': usedBy,
        'usedAt': usedAt,
      };

  factory Invite.fromMap(String code, Map<String, Object?> m) => Invite(
        code: code,
        buildingId: readString(m['buildingId']),
        buildingName: readString(m['buildingName']),
        roles: readRoles(m['roles'], m['role']),
        note: readString(m['note']),
        createdBy: readString(m['createdBy']),
        createdByName: readString(m['createdByName']),
        createdAt: readDate(m['createdAt']),
        expiresAt: readDate(m['expiresAt']),
        usedBy: m['usedBy'] as String?,
        usedAt: readDateOrNull(m['usedAt']),
      );
}
