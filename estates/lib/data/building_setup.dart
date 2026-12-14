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
      roles: {MemberRole.owner},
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

  /// Joins the building behind [typedCode] with the invite's roles.
  ///
  /// One batch: mark the invite used, create the membership, write the
  /// audit entry and the pointer. The rules check the invite inside the same
  /// write, so an invite can be used exactly once and only for its building
  /// and roles.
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
      roles: invite.roles,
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
        'summary': 'joined as ${invite.roleLabel} with an invite from ${invite.createdByName}',
        'ref': 'members/${user.uid}',
      })
      ..set(_db.collection('userBuildings').doc(user.uid), {'buildingId': invite.buildingId});
    await batch.commit();
    return invite.buildingId;
  }

  /// Every building this user is a member of, with their roles in each.
  ///
  /// Asks the authoritative question — a collection-group query over the
  /// `members` collections filtered to this uid — rather than trusting a list
  /// kept somewhere, which would go stale the moment an owner removed
  /// somebody. The rules only return documents whose own `uid` matches, so
  /// this cannot see anyone else's memberships.
  static Future<List<Membership>> membershipsFor(User user, {FirebaseFirestore? db}) async {
    final snap = await (db ?? FirebaseFirestore.instance)
        .collectionGroup('members')
        .where('uid', isEqualTo: user.uid)
        .get();
    final out = <Membership>[];
    for (final d in snap.docs) {
      final buildingId = d.reference.parent.parent?.id;
      if (buildingId == null) continue;
      out.add(Membership(
        buildingId: buildingId,
        roles: Member.fromMap(d.id, d.data()).roles,
      ));
    }
    out.sort((a, b) => a.buildingId.compareTo(b.buildingId));
    return out;
  }

  /// Remembers which building to open next time, so somebody in two
  /// buildings is not asked every visit.
  static Future<void> remember(User user, String buildingId, {FirebaseFirestore? db}) =>
      (db ?? FirebaseFirestore.instance)
          .collection('userBuildings')
          .doc(user.uid)
          .set({'buildingId': buildingId});

  /// Clears the user's pointer, e.g. after they were removed from a building.
  Future<void> forgetBuilding(User user) => _db.collection('userBuildings').doc(user.uid).delete();
}

class InviteProblem implements Exception {
  const InviteProblem(this.message);
  final String message;
  @override
  String toString() => message;
}

/// One building a user belongs to, and what they are in it. The name is not
/// here: it lives on the building document, which only a member may read.
class Membership {
  const Membership({required this.buildingId, required this.roles});

  final String buildingId;
  final Set<MemberRole> roles;

  /// Roles in enum order — Owner first — for the picker's label.
  List<MemberRole> get orderedRoles => rolesInOrder(roles);
}

/// Which building to open without asking, or null to show the picker.
///
/// A pure function so the four cases can be tested without Firebase. Getting
/// it wrong either strands somebody on a picker they do not need, or — worse
/// — opens the wrong building's money because a stale pointer was trusted.
String? buildingToOpen(List<Membership> memberships, String? remembered) {
  // The only one you are in wins, even over a stale pointer elsewhere.
  if (memberships.length == 1) return memberships.single.buildingId;
  // Otherwise the remembered one, but only if you are still a member.
  if (remembered != null && memberships.any((m) => m.buildingId == remembered)) {
    return remembered;
  }
  // None, or several with nothing valid remembered: ask rather than guess.
  return null;
}
