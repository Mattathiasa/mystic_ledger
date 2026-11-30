import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../domain/unit_plan.dart';
import '../models/building.dart';
import '../models/invite.dart';
import '../models/member.dart';
import '../models/money.dart';

/// Things a signed-in user does before they belong to a building.
class BuildingSetup {
  BuildingSetup({FirebaseFirestore? db}) : _db = db ?? FirebaseFirestore.instance;
  final FirebaseFirestore _db;

  static String displayName(User user) =>
      user.displayName?.isNotEmpty == true ? user.displayName! : (user.email ?? 'Owner');

  /// Creates the building with [user] as its first owner, then its units.
  ///
  /// Step 1 is one batch (building + owner + audit + pointer) because the
  /// rules only let the creator make themself owner while the building is
  /// being created. Step 2 adds units as that owner.
  Future<String> createBuilding({
    required User user,
    required String name,
    required String city,
    required List<FloorPlan> plans,
    required bool vatRegistered,
    required Santim approvalThreshold,
  }) async {
    final units = unitsFromPlans(plans); // validates first: nothing written on error
    final ref = _db.collection('buildings').doc();
    final topFloor = plans.map((p) => p.toFloor).reduce((a, b) => a > b ? a : b);

    final building = Building(
      id: ref.id,
      name: name.trim(),
      city: city.trim(),
      floorCount: topFloor < 1 ? 1 : topFloor,
      ownership: OwnershipType.unset,
      coOwners: const [],
      vatRegistered: vatRegistered,
      approvalThreshold: approvalThreshold,
      createdBy: user.uid,
    );
    final owner = Member(
      uid: user.uid,
      name: displayName(user),
      email: user.email ?? '',
      role: MemberRole.owner,
      note: 'Created the building',
    );

    final first = _db.batch()
      ..set(ref, building.toMap())
      ..set(ref.collection('members').doc(user.uid), owner.toMap())
      ..set(ref.collection('audit').doc('setup_${user.uid}'), {
        'at': FieldValue.serverTimestamp(),
        'actorUid': user.uid,
        'actorName': owner.name,
        'kind': 'setting',
        'summary': 'opened the ledger for ${building.name} (${units.length} units)',
        'ref': 'buildings/${ref.id}',
      })
      ..set(_db.collection('userBuildings').doc(user.uid), {'buildingId': ref.id});
    await first.commit();

    for (var i = 0; i < units.length; i += 400) {
      final batch = _db.batch();
      for (final u in units.skip(i).take(400)) {
        batch.set(ref.collection('units').doc(u.id), u.toMap());
      }
      await batch.commit();
    }
    return ref.id;
  }

  /// Joins the building behind [typedCode] with the invite's role.
  ///
  /// One batch: mark the invite used, create the membership, write the
  /// audit entry and the pointer. The rules check the invite inside the same
  /// write, so an invite can be used exactly once and only for its building
  /// and role.
  Future<String> acceptInvite({required User user, required String typedCode}) async {
    final code = Invite.normalize(typedCode);
    if (code.length < 8) throw const InviteProblem('That code is too short — check it and try again.');
    final ref = _db.collection('invites').doc(code);
    final snap = await ref.get();
    final data = snap.data();
    if (!snap.exists || data == null) throw const InviteProblem('No invite with that code.');
    final invite = Invite.fromMap(code, data);
    final problem = invite.problemAt(DateTime.now());
    if (problem != null) throw InviteProblem(problem);

    final b = _db.collection('buildings').doc(invite.buildingId);
    final member = Member(
      uid: user.uid,
      name: displayName(user),
      email: user.email ?? '',
      role: invite.role,
      note: invite.note,
    );
    final batch = _db.batch()
      ..update(ref, {'usedBy': user.uid, 'usedAt': FieldValue.serverTimestamp()})
      ..set(b.collection('members').doc(user.uid), {...member.toMap(), 'inviteCode': code})
      ..set(b.collection('audit').doc('join_${user.uid}'), {
        'at': FieldValue.serverTimestamp(),
        'actorUid': user.uid,
        'actorName': member.name,
        'kind': 'member',
        'summary': 'joined as ${invite.role.label} with an invite from ${invite.createdByName}',
        'ref': 'members/${user.uid}',
      })
      ..set(_db.collection('userBuildings').doc(user.uid), {'buildingId': invite.buildingId});
    await batch.commit();
    return invite.buildingId;
  }

  /// Clears the user's pointer, e.g. after they were removed from a building.
  Future<void> forgetBuilding(User user) => _db.collection('userBuildings').doc(user.uid).delete();
}

class InviteProblem implements Exception {
  const InviteProblem(this.message);
  final String message;
  @override
  String toString() => message;
}
