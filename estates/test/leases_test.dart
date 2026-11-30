import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/data/demo_repository.dart';
import 'package:mystic_ledger_estates/models/lease.dart';
import 'package:mystic_ledger_estates/models/money.dart';
import 'package:mystic_ledger_estates/models/unit.dart';
import 'package:mystic_ledger_estates/state/estates_state.dart';

Future<void> _settle() => Future<void>.delayed(Duration.zero);

Lease _lease(String id, DateTime start, [DateTime? end]) => Lease(
      id: id,
      unitId: 'u',
      tenantName: 'T',
      monthlyRent: Money.birr(1000),
      dueDay: 1,
      start: start,
      end: end,
    );

void main() {
  group('Lease.overlaps', () {
    test('open-ended leases overlap anything after their start', () {
      expect(_lease('a', DateTime(2026, 1, 1)).overlaps(_lease('b', DateTime(2027, 1, 1))), isTrue);
    });

    test('back-to-back leases do not overlap', () {
      final a = _lease('a', DateTime(2026, 1, 1), DateTime(2026, 6, 30));
      final b = _lease('b', DateTime(2026, 7, 1));
      expect(a.overlaps(b), isFalse);
      expect(b.overlaps(a), isFalse);
    });

    test('sharing a single day counts as overlap', () {
      final a = _lease('a', DateTime(2026, 1, 1), DateTime(2026, 6, 30));
      expect(a.overlaps(_lease('b', DateTime(2026, 6, 30))), isTrue);
    });
  });

  group('managing the sample building', () {
    final today = DateTime(2026, 12, 30);
    Future<EstatesState> load() async {
      final s = EstatesState(DemoEstatesRepository(today: today), clock: () => today);
      await _settle();
      await _settle();
      return s;
    }

    test('a vacant unit can be leased, an occupied one cannot be double-booked', () async {
      final s = await load();
      final vacant = s.units.firstWhere((u) => s.activeLeaseFor(u.id) == null);
      final occupied = s.units.firstWhere((u) => s.activeLeaseFor(u.id) != null);

      final ok = Lease(
        id: s.newLeaseId(),
        unitId: vacant.id,
        tenantName: 'New Tenant',
        monthlyRent: Money.birr(25000),
        dueDay: 5,
        start: DateTime(2026, 12, 1),
      );
      await s.saveLease(ok, isNew: true);
      await _settle();
      expect(s.activeLeaseFor(vacant.id)?.tenantName, 'New Tenant');

      final clash = Lease(
        id: s.newLeaseId(),
        unitId: occupied.id,
        tenantName: 'Clash',
        monthlyRent: Money.birr(25000),
        dueDay: 5,
        start: DateTime(2026, 12, 1),
      );
      expect(s.leaseProblem(clash), contains('overlaps'));
      expect(() => s.saveLease(clash, isNew: true), throwsArgumentError);
    });

    test('move-out frees the unit after the last day', () async {
      final s = await load();
      final lease = s.leases.first;
      await s.endLease(lease, DateTime(2026, 12, 15));
      await _settle();
      expect(s.activeLeaseFor(lease.unitId), isNull); // today is the 30th
    });

    test('adding a unit picks the next free label on the floor', () async {
      final s = await load();
      await s.addUnit(floor: 3, use: UnitUse.commercial);
      await _settle();
      expect(s.units.where((u) => u.floor == 3).map((u) => u.label), contains('3-05'));
    });
  });
}
