import 'firestore_codec.dart';

/// The three keys to the ledger. Firestore rules enforce the same split, so
/// hiding a button in the UI is a convenience, not the security boundary.
enum MemberRole { owner, manager, finance }

extension MemberRolePermissions on MemberRole {
  /// Approve or reject expenses above the threshold.
  bool get canApprove => this == MemberRole.owner;

  /// Invite/remove members, change ownership and tax settings.
  bool get canManage => this == MemberRole.owner;

  String get label => switch (this) {
        MemberRole.owner => 'Owner',
        MemberRole.manager => 'Building Manager',
        MemberRole.finance => 'Finance',
      };
}

/// Roles in enum order — Owner first — for labels, stamps and lists, so a
/// person holding two hats always reads the same way on every screen and the
/// invite's stored list compares equal to the membership's in the rules.
List<MemberRole> rolesInOrder(Set<MemberRole> roles) =>
    roles.toList()..sort((a, b) => a.index.compareTo(b.index));

/// "Owner + Finance": the display form of a role set, in enum order.
String rolesLabel(Set<MemberRole> roles) =>
    rolesInOrder(roles).map((r) => r.label).join(' + ');

/// Reads a member's (or an invite's) roles from storage.
///
/// The stored `roles` list is the source of truth; a single legacy `role`
/// string is still honoured so a document written before this conversion
/// reads back exactly as it did — including `stakeholder`, which now reads
/// as finance, the least-privileged real role. A document with neither — or
/// with names nobody recognises — comes back the same way: corrupt data
/// must never grant Owner.
Set<MemberRole> readRoles(Object? stored, Object? legacy) {
  final out = <MemberRole>{};
  if (stored is List) {
    for (final v in stored) {
      for (final r in MemberRole.values) {
        if (r.name == v) {
          out.add(r);
          break;
        }
      }
    }
    if (out.isNotEmpty) return out;
  }
  if (legacy != null) {
    for (final r in MemberRole.values) {
      if (r.name == legacy) return {r};
    }
  }
  return {MemberRole.finance};
}

class Member {
  /// Firebase Auth uid; also the document id.
  final String uid;
  final String name;
  final String email;

  /// Every hat this person wears in this building — at least one, ordered
  /// for display by [rolesInOrder]. The rules refuse an empty or unknown
  /// list the same way this model refuses to read one.
  final Set<MemberRole> roles;
  final String note;

  const Member({
    required this.uid,
    required this.name,
    required this.email,
    required this.roles,
    this.note = '',
  });

  /// The roles in enum order; the one stamp/label reads first is [primary].
  List<MemberRole> get orderedRoles => rolesInOrder(roles);

  /// Owner always wins the label on a multi-hat member, because Owner is
  /// the first enum value and the only one that never needs a caveat.
  MemberRole get primary => orderedRoles.first;

  /// "Owner + Finance" — for audit lines and anything not translated.
  String get roleLabel => rolesLabel(roles);

  Map<String, Object?> toMap() => {
        'uid': uid,
        'name': name,
        'email': email,
        'roles': [for (final r in orderedRoles) r.name],
        'note': note,
      };

  factory Member.fromMap(String uid, Map<String, Object?> m) => Member(
        uid: uid,
        name: readString(m['name']),
        email: readString(m['email']),
        roles: readRoles(m['roles'], m['role']),
        note: readString(m['note']),
      );
}
