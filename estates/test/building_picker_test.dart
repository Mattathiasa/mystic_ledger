import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/data/building_setup.dart';
import 'package:mystic_ledger_estates/models/member.dart';

void main() {
  Membership m(String id, [MemberRole role = MemberRole.owner]) =>
      Membership(buildingId: id, role: role);

  group('which building the gate opens', () {
    test('no memberships goes to onboarding, not a picker', () {
      expect(buildingToOpen(const [], null), isNull);
      // Even a stale pointer to a building you are no longer in.
      expect(buildingToOpen(const [], 'gone'), isNull);
    });

    test('one membership opens it, remembered or not', () {
      expect(buildingToOpen([m('a')], null), 'a');
      expect(buildingToOpen([m('a')], 'a'), 'a');
      // A stale pointer does not override the only building you are in.
      expect(buildingToOpen([m('a')], 'somewhere-else'), 'a');
    });

    test('several with one remembered opens the remembered one', () {
      expect(buildingToOpen([m('a'), m('b')], 'b'), 'b');
      expect(buildingToOpen([m('a'), m('b')], 'a'), 'a');
    });

    test('several with nothing remembered shows the picker', () {
      expect(buildingToOpen([m('a'), m('b')], null), isNull);
    });

    test('several with a stale pointer shows the picker, never a wrong ledger', () {
      // Removed from the building they last opened: ask, do not guess.
      expect(buildingToOpen([m('a'), m('b')], 'removed-from-this-one'), isNull);
    });
  });

  group('Membership', () {
    test('carries the role, which differs per building', () {
      final mine = m('a');
      final theirs = m('b', MemberRole.finance);
      expect(mine.role, MemberRole.owner);
      expect(theirs.role, MemberRole.finance);
      expect(theirs.role.canManage, isFalse);
      expect(mine.role.canManage, isTrue);
    });
  });
}
