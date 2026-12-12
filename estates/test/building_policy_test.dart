import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/models/building_policy.dart';

void main() {
  group('BuildingPolicy', () {
    test('defaults match today\'s hard-coded behavior', () {
      const policy = BuildingPolicy();
      expect(policy.requiredApprovers, 2);
      expect(policy.payday, isNull, reason: 'null means the month\'s last day');
      expect(policy.defaultDueDay, 5);
    });

    test('round-trips through toMap/fromMap, including a set payday', () {
      const policy = BuildingPolicy(requiredApprovers: 3, payday: 28, defaultDueDay: 10);
      final back = BuildingPolicy.fromMap(policy.toMap());
      expect(back.requiredApprovers, 3);
      expect(back.payday, 28);
      expect(back.defaultDueDay, 10);
    });

    test('round-trips with payday left null', () {
      const policy = BuildingPolicy(requiredApprovers: 1);
      final back = BuildingPolicy.fromMap(policy.toMap());
      expect(back.payday, isNull);
    });

    test('a document missing fields falls back to defaults', () {
      final back = BuildingPolicy.fromMap(const {});
      expect(back.requiredApprovers, 2);
      expect(back.payday, isNull);
      expect(back.defaultDueDay, 5);
    });

    test('copyWith changes only the given fields', () {
      const policy = BuildingPolicy(requiredApprovers: 2, payday: 25, defaultDueDay: 5);
      final changed = policy.copyWith(requiredApprovers: 1);
      expect(changed.requiredApprovers, 1);
      expect(changed.payday, 25, reason: 'untouched fields carry over');
      expect(changed.defaultDueDay, 5);
    });

    test('copyWith(clearPayday: true) goes back to "last day"', () {
      const policy = BuildingPolicy(payday: 25);
      final cleared = policy.copyWith(clearPayday: true);
      expect(cleared.payday, isNull);
    });
  });
}
