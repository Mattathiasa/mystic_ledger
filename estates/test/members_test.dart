import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/data/demo_repository.dart';
import 'package:mystic_ledger_estates/models/invite.dart';
import 'package:mystic_ledger_estates/models/member.dart';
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
            role: MemberRole.finance,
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
      final invite = await s.createInvite(MemberRole.finance, note: 'Accountant');
      expect(invite.role, MemberRole.finance);
      s.actAs('meron');
      expect(() => s.createInvite(MemberRole.stakeholder), throwsStateError);
    });

    test('owner changes roles but not their own', () async {
      final s = await load();
      final tigist = s.members.firstWhere((m) => m.uid == 'tigist');
      await s.changeRole(tigist, MemberRole.finance);
      await _settle();
      expect(s.members.firstWhere((m) => m.uid == 'tigist').role, MemberRole.finance);
      expect(() => s.changeRole(s.me!, MemberRole.stakeholder), throwsStateError);
    });

    test('cannot remove the last owner', () async {
      final s = await load();
      // yonas is the only owner; make meron owner, then yonas may be removed by meron.
      final meron = s.members.firstWhere((m) => m.uid == 'meron');
      await s.changeRole(meron, MemberRole.owner);
      await _settle();
      s.actAs('meron');
      final yonas = s.members.firstWhere((m) => m.uid == 'yonas');
      await s.removeMember(yonas);
      await _settle();
      expect(s.members.any((m) => m.uid == 'yonas'), isFalse);
      // meron is now the only owner and cannot remove themself.
      expect(() => s.removeMember(s.me!), throwsStateError);
    });
  });
}
