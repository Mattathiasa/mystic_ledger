import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../domain/unit_plan.dart';
import '../models/building.dart';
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
}
