import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/data/demo_repository.dart';
import 'package:mystic_ledger_estates/models/invite.dart';
import 'package:mystic_ledger_estates/state/estates_state.dart';

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  group('invite codes', () {
    test('10 characters, no look-alike letters or digits', () {
      final rng = Random(42);
      for (var i = 0; i < 200; i++) {
        final code = Invite.newCode(rng);
        expect(code, hasLength(10));
        expect(code, isNot(matches(RegExp('[01OI]'))));
      }
    });

    test('normalize accepts how people type codes', () {
      expect(Invite.normalize(' abcde-fghjk '), 'ABCDEFGHJK');
    });

    test('used or expired invites report a problem', () {
      final now = DateTime(2026, 12, 1);
      Invite make({String? usedBy, DateTime? expires}) => Invite(
            code: 'ABCDEFGHJK',
            buildingId: 'b',
            buildingName: 'x',
            roles: {MemberRole.finance},
            createdBy: 'o',
            createdByName: 'Owner',
            createdAt: now,
            expiresAt: expires ?? now.add(Invite.validity),
            usedBy: usedBy,
          );
      expect(make().problemAt(now), isNull);
      expect(make(usedBy: 'u').problemAt(now), contains('already been used'));
      expect(make(expires: now).problemAt(now), contains('expired'));
      expect(make().pretty, 'ABCDE-FGHJK');
    });
  });

  group('member management (sample building)', () {
    Future<EstatesState> load() async {
      final s = EstatesState(DemoEstatesRepository(today: DateTime(2026, 12, 30)), clock: () => DateTime(2026, 12, 30));
      await _settle();
      await _settle();
      return s;
    }

    test('only owners create invites', () async {
      final s = await load();
      final invite = await s.createInvite({MemberRole.finance}, note: 'Accountant');
      expect(invite.roles, {MemberRole.finance});
      s.actAs('netsanet');
      expect(() => s.createInvite({MemberRole.finance}), throwsStateError);
    });

    test('an invite can carry more than one hat', () async {
      final s = await load();
      final invite = await s.createInvite({MemberRole.finance, MemberRole.manager}, note: 'Both');
      expect(invite.roles, {MemberRole.manager, MemberRole.finance});
      expect(invite.roleLabel, 'Building Manager + Finance',
          reason: 'enum order: manager before finance');
    });

    test('owner changes roles but not their own', () async {
      final s = await load();
      final almaz = s.members.firstWhere((m) => m.uid == 'almaz');
      await s.changeRoles(almaz, {MemberRole.finance});
      await _settle();
      expect(s.members.firstWhere((m) => m.uid == 'almaz').roles, {MemberRole.finance});
      expect(() => s.changeRoles(s.me!, {MemberRole.finance}), throwsStateError);
    });

    test('the last owner cannot remove themself', () async {
      final s = await load();
      // Make Netsanet an owner and clear the four out, so the building really
      // is down to one owner — the state the guard exists for. (A building
      // with two owners can never reach it: whoever is being removed is not
      // the last one while the remover is also an owner.)
      final netsanet = s.members.firstWhere((m) => m.uid == 'netsanet');
      await s.changeRoles(netsanet, {MemberRole.owner});
      await _settle();
      s.actAs('netsanet');
      for (final uid in ['tizita', 'mekides', 'samuel', 'sintayehu', 'almaz']) {
        await s.removeMember(s.members.firstWhere((m) => m.uid == uid));
        await _settle();
      }
      expect(s.members.where((m) => m.roles.contains(MemberRole.owner)), hasLength(1));
      expect(s.members.any((m) => m.uid == 'tizita'), isFalse);

      // Refused on two counts: it is the last seal, and it is their own.
      expect(() => s.removeMember(s.me!), throwsStateError);
      // Anybody who is not the last owner still goes.
      await s.removeMember(s.members.firstWhere((m) => m.uid == 'accountant'));
      await _settle();
      expect(s.members.any((m) => m.uid == 'accountant'), isFalse);
    });
  });
}
