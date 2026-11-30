import 'firestore_codec.dart';

/// The three keys to the ledger. Firestore rules enforce the same split, so
/// hiding a button in the UI is a convenience, not the security boundary.
enum MemberRole { owner, finance, stakeholder }

extension MemberRolePermissions on MemberRole {
  /// Record payments, add expenses, issue invoices, file reversals.
  bool get canWrite => this == MemberRole.owner || this == MemberRole.finance;

  /// Approve or reject expenses above the threshold.
  bool get canApprove => this == MemberRole.owner;

  /// Invite/remove members, change ownership and tax settings.
  bool get canManage => this == MemberRole.owner;

  String get label => switch (this) {
        MemberRole.owner => 'Owner',
        MemberRole.finance => 'Finance',
        MemberRole.stakeholder => 'Stakeholder',
      };
}

class Member {
  /// Firebase Auth uid; also the document id.
  final String uid;
  final String name;
  final String email;
  final MemberRole role;
  final String note;

  const Member({
    required this.uid,
    required this.name,
    required this.email,
    required this.role,
    this.note = '',
  });

  Map<String, Object?> toMap() => {
        'uid': uid,
        'name': name,
        'email': email,
        'role': role.name,
        'note': note,
      };

  factory Member.fromMap(String uid, Map<String, Object?> m) => Member(
        uid: uid,
        name: readString(m['name']),
        email: readString(m['email']),
        role: readEnum(MemberRole.values, m['role'], MemberRole.stakeholder),
        note: readString(m['note']),
      );
}
