import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/models/building_policy.dart';
import 'package:mystic_ledger_estates/models/member.dart';

void main() {
  group('BuildingPolicy', () {
    test('defaults match today\'s hard-coded behavior', () {
      const policy = BuildingPolicy();
      expect(policy.requiredApprovers, 2);
      expect(policy.payday, isNull, reason: 'null means the month\'s last day');
      expect(policy.defaultDueDay, 5);
    });

    test('the default matrix is exactly what canWrite/canManage used to be', () {
      const policy = BuildingPolicy();
      for (final c in kCapabilities) {
        expect(policy.grants(MemberRole.owner, c), isTrue, reason: 'an owner always has $c');
        expect(policy.grants(MemberRole.stakeholder, c), isFalse,
            reason: 'a stakeholder reads, by default — never $c');
      }
      // Finance had today's blanket canWrite for these...
      for (final c in ['invoices', 'payments', 'expenses-enter', 'transfers-enter', 'leases']) {
        expect(policy.grants(MemberRole.finance, c), isTrue, reason: 'finance already wrote $c');
      }
      // ...but never touched these, which were canManage (owner-only).
      for (final c in ['settings', 'payroll']) {
        expect(policy.grants(MemberRole.finance, c), isFalse, reason: 'finance never had $c');
      }
    });

    test('an owner cannot be narrowed by the matrix', () {
      const policy = BuildingPolicy(financeCapabilities: {}, stakeholderCapabilities: {});
      for (final c in kCapabilities) {
        expect(policy.grants(MemberRole.owner, c), isTrue);
      }
    });

    test('the matrix can widen a role past its default', () {
      const policy = BuildingPolicy(stakeholderCapabilities: {'invoices'});
      expect(policy.grants(MemberRole.stakeholder, 'invoices'), isTrue);
      expect(policy.grants(MemberRole.stakeholder, 'payments'), isFalse);
    });

    test('the matrix can narrow finance below its default', () {
      const policy = BuildingPolicy(financeCapabilities: {'invoices'});
      expect(policy.grants(MemberRole.finance, 'invoices'), isTrue);
      expect(policy.grants(MemberRole.finance, 'payments'), isFalse);
    });

    test('round-trips through toMap/fromMap, including a set payday and the matrix', () {
      const policy = BuildingPolicy(
        requiredApprovers: 3,
        payday: 28,
        defaultDueDay: 10,
        financeCapabilities: {'invoices', 'payroll'},
        stakeholderCapabilities: {'invoices'},
      );
      final back = BuildingPolicy.fromMap(policy.toMap());
      expect(back.requiredApprovers, 3);
      expect(back.payday, 28);
      expect(back.defaultDueDay, 10);
      expect(back.financeCapabilities, {'invoices', 'payroll'});
      expect(back.stakeholderCapabilities, {'invoices'});
    });

    test('round-trips with payday left null', () {
      const policy = BuildingPolicy(requiredApprovers: 1);
      final back = BuildingPolicy.fromMap(policy.toMap());
      expect(back.payday, isNull);
    });

    test('a document missing fields falls back to defaults, matrix included', () {
      final back = BuildingPolicy.fromMap(const {});
      expect(back.requiredApprovers, 2);
      expect(back.payday, isNull);
      expect(back.defaultDueDay, 5);
      expect(back.financeCapabilities, const BuildingPolicy().financeCapabilities);
      expect(back.stakeholderCapabilities, isEmpty);
    });

    test('copyWith changes only the given fields', () {
      const policy = BuildingPolicy(requiredApprovers: 2, payday: 25, defaultDueDay: 5);
      final changed = policy.copyWith(requiredApprovers: 1);
      expect(changed.requiredApprovers, 1);
      expect(changed.payday, 25, reason: 'untouched fields carry over');
      expect(changed.defaultDueDay, 5);
      expect(changed.financeCapabilities, policy.financeCapabilities, reason: 'the matrix carries over too');
    });

    test('copyWith changes only the matrix side given', () {
      const policy = BuildingPolicy();
      final changed = policy.copyWith(stakeholderCapabilities: {'invoices'});
      expect(changed.stakeholderCapabilities, {'invoices'});
      expect(changed.financeCapabilities, policy.financeCapabilities, reason: 'finance untouched');
      expect(changed.requiredApprovers, policy.requiredApprovers);
    });

    test('copyWith(clearPayday: true) goes back to "last day"', () {
      const policy = BuildingPolicy(payday: 25);
      final cleared = policy.copyWith(clearPayday: true);
      expect(cleared.payday, isNull);
    });
  });
}
