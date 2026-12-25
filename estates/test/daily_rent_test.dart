import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/data/demo_repository.dart';
import 'package:mystic_ledger_estates/domain/alerts.dart';
import 'package:mystic_ledger_estates/domain/invoice_generator.dart';
import 'package:mystic_ledger_estates/domain/lease_alerts.dart';
import 'package:mystic_ledger_estates/models/building.dart';
import 'package:mystic_ledger_estates/models/invoice.dart';
import 'package:mystic_ledger_estates/models/lease.dart';
import 'package:mystic_ledger_estates/models/money.dart';
import 'package:mystic_ledger_estates/models/unit.dart';
import 'package:mystic_ledger_estates/state/estates_state.dart';

Future<void> _settle() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  const building = Building(id: 'b', name: 'B', city: 'A', floorCount: 10, ownership: OwnershipType.company,
      coOwners: [], vatRegistered: true, approvalThreshold: 0, createdBy: 'x');
  const units = {
    '5-03': Unit(id: '5-03', floor: 5, label: '5-03', type: UnitType.apartment),
    'G-03': Unit(id: 'G-03', floor: 0, label: 'G-03', type: UnitType.office),
  };

  Lease stay(DateTime start, DateTime? end, {String unitId = '5-03', String id = 'S1', int rate = 1500}) => Lease(
        id: id,
        unitId: unitId,
        tenantName: 'A Guest',
        rent: Money.birr(rate),
        period: RentPeriod.daily,
        dueDay: 1,
        start: start,
        end: end,
      );

  List<Invoice> issue(Lease l, int year, int month, {List<Invoice> issued = const [], Building b = building}) =>
      invoicesForMonth(
        year: year,
        month: month,
        building: b,
        leases: [l],
        unitsById: units,
        existingInvoiceIds: {for (final i in issued) i.id},
        issued: issued,
        issuedAt: DateTime(year, month, 1),
      );

  Invoice voided(Invoice i) => Invoice.fromMap(i.id, {...i.toMap(), 'voided': true});

  group('invoices for a stay', () {
    test('charges each day, both ends included', () {
      final inv = issue(stay(DateTime(2026, 12, 25), DateTime(2026, 12, 27)), 2026, 12).single;
      expect(inv.days, 3);
      expect(inv.rent, Money.birr(4500));
      expect(inv.vat, 0, reason: 'a home');
      expect(inv.dueDate, DateTime(2026, 12, 25));
      expect(inv.id, 'S1_d20261225-20261227');
      expect(inv.number, 'INV-20261225-3D-5-03');
    });

    test('one day is one day, and a commercial unit still charges VAT', () {
      final d = DateTime(2026, 12, 25);
      final inv = issue(stay(d, d, unitId: 'G-03', rate: 1000), 2026, 12).single;
      expect(inv.rent, Money.birr(1000));
      expect(inv.vat, Money.birr(150));
    });

    test('a stay over the month end is charged once per day across two invoices', () {
      final s = stay(DateTime(2026, 12, 30), DateTime(2027, 1, 2));
      final dec = issue(s, 2026, 12);
      expect(dec.single.days, 2);
      final jan = issue(s, 2027, 1, issued: dec);
      expect(jan.single.days, 2);
      expect(jan.single.dueDate, DateTime(2027, 1, 1));
      expect(issue(s, 2027, 1, issued: [...dec, ...jan]), isEmpty);
    });

    test('typed in after the month turned, the whole stay is still charged', () {
      final inv = issue(stay(DateTime(2026, 12, 30), DateTime(2027, 1, 2)), 2027, 1).single;
      expect(inv.days, 4);
      expect(inv.isFor(2027, 1), isTrue);
    });

    test('a longer stay is invoiced for the extra days only', () {
      final first = issue(stay(DateTime(2026, 12, 10), DateTime(2026, 12, 12)), 2026, 12);
      final more = issue(stay(DateTime(2026, 12, 10), DateTime(2026, 12, 15)), 2026, 12, issued: first).single;
      expect(more.from, DateTime(2026, 12, 13));
      expect(more.days, 3);
    });

    test('a voided run of days is not raised again unless the stay changed', () {
      final s = stay(DateTime(2026, 12, 10), DateTime(2026, 12, 14));
      final gone = [voided(issue(s, 2026, 12).single)];
      expect(issue(s, 2026, 12, issued: gone), isEmpty);
      final shorter = stay(DateTime(2026, 12, 10), DateTime(2026, 12, 11));
      expect(issue(shorter, 2026, 12, issued: gone).single.days, 2);
    });

    test('never reaches back before the go-live date', () {
      final b = building.copyWith(goLiveDate: DateTime(2026, 12, 11));
      expect(issue(stay(DateTime(2026, 12, 9), DateTime(2026, 12, 12)), 2026, 12, b: b).single.days, 2);
    });
  });

  test('the period and the days survive storage; an older rental reads as monthly', () {
    final s = stay(DateTime(2026, 12, 25), DateTime(2026, 12, 27));
    expect(Lease.fromMap('S1', s.toMap()).isDaily, isTrue);
    expect(Lease.fromMap('S1', s.toMap()..remove('rentPeriod')).period, RentPeriod.monthly);
    final inv = issue(s, 2026, 12).single;
    expect(Invoice.fromMap(inv.id, inv.toMap()).days, 3);
  });

  test('the phone reminds on the first day, for the whole stay', () {
    final out = alertsFor(
      today: DateTime(2026, 12, 20),
      leases: [stay(DateTime(2026, 12, 25), DateTime(2026, 12, 27))],
      unitLabels: const {'5-03': '5-03'},
      deadlines: const [],
      leaseAlerts: const [],
      leaseNotifyDays: 3,
      deadlineNotifyDays: 3,
      alertHour: 8,
    ).where((a) => a.kind == AlertKind.rentDue);
    expect(out.single.when, DateTime(2026, 12, 25, 8));
    expect(out.single.body, contains('4,500'));
  });

  test('a finished stay is not an expired rental waiting for a decision', () {
    List<LeaseAlert> on(DateTime day) => leaseAlerts(
          leases: [stay(DateTime(2026, 12, 25), DateTime(2026, 12, 27))],
          unitsById: units,
          today: day,
          firstAlertDays: 3,
        );
    expect(on(DateTime(2026, 12, 26)), hasLength(1));
    expect(on(DateTime(2026, 12, 28)), isEmpty);
  });

  test('in the ledger: needs a last day, invoices once, and keeps its period', () async {
    final today = DateTime(2026, 12, 10);
    final s = EstatesState(DemoEstatesRepository(today: today), clock: () => today);
    await _settle();
    expect(() => s.saveLease(stay(today, null), isNew: true), throwsArgumentError);

    final pending = s.invoicesToIssue(2026, 12).length;
    final l = stay(today, DateTime(2026, 12, 12));
    await s.saveLease(l, isNew: true);
    await _settle();
    expect(s.invoicesToIssue(2026, 12), hasLength(pending + 1));
    await s.issueInvoices(2026, 12, 'December 2026');
    await _settle();
    expect(s.invoicesToIssue(2026, 12), isEmpty);
    expect(s.balanceForUnit('5-03'), Money.birr(4500));
    expect(s.leaseProblem(l.copyWith(period: RentPeriod.monthly)), contains('invoices already'));
  });
}
