import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/domain/alerts.dart';
import 'package:mystic_ledger_estates/domain/lease_alerts.dart';
import 'package:mystic_ledger_estates/models/deadline.dart';
import 'package:mystic_ledger_estates/models/firestore_codec.dart';
import 'package:mystic_ledger_estates/models/lease.dart';
import 'package:mystic_ledger_estates/models/money.dart';
import 'package:mystic_ledger_estates/models/unit.dart';

void main() {
  final today = DateTime(2026, 12, 7);

  Lease lease({
    required String id,
    required String unitId,
    String tenant = 'A tenant',
    int rent = 20000,
    int dueDay = 5,
    DateTime? end,
  }) =>
      Lease(
        id: id,
        unitId: unitId,
        tenantName: tenant,
        rent: Money.birr(rent),
        dueDay: dueDay,
        start: DateTime(2026, 1, 1),
        end: end,
      );

  Unit unit(String id) => Unit(
        id: id,
        floor: 2,
        label: id,
        type: UnitType.apartment,
        description: '',
      );

  List<ScheduledAlert> alerts({
    List<Lease> leases = const [],
    List<Deadline> deadlines = const [],
    List<LeaseAlert> leaseAlerts = const [],
    int leaseNotifyDays = 30,
    int deadlineNotifyDays = 3,
    int alertHour = 8,
    int horizonDays = 60,
  }) =>
      alertsFor(
        today: today,
        leases: leases,
        unitLabels: {for (final l in leases) l.unitId: l.unitId},
        deadlines: deadlines,
        leaseAlerts: leaseAlerts,
        leaseNotifyDays: leaseNotifyDays,
        deadlineNotifyDays: deadlineNotifyDays,
        alertHour: alertHour,
        horizonDays: horizonDays,
      );

  group('ids', () {
    test('are stable for a key, and differ between keys', () {
      expect(stableAlertId('deadline:abc:day'), stableAlertId('deadline:abc:day'));
      expect(stableAlertId('deadline:abc:day'), isNot(stableAlertId('deadline:abc:soon')));
      // A hard-coded value: if this ever changes, every alert already on a
      // phone becomes unreachable, which is the whole reason it is not
      // String.hashCode.
      expect(stableAlertId('deadline:abc:day'), 1065613527);
    });

    test('fit an Android notification id', () {
      for (final key in ['rent:2026-12-05', 'lease:L1:last', 'invoices:2027-1', 'x' * 400]) {
        final id = stableAlertId(key);
        expect(id, greaterThanOrEqualTo(0));
        expect(id, lessThanOrEqualTo(0x7fffffff));
      }
    });

    test('an alert takes its id and payload from its key', () {
      final one = alerts(deadlines: [
        Deadline(id: 'd1', title: 'VAT return', dueDate: DateTime(2026, 12, 30), createdByName: 'A'),
      ]).first;
      expect(one.id, stableAlertId(one.key));
      expect(one.payload, one.key);
    });
  });

  group('rent due days', () {
    test('one alert per date, not one per lease', () {
      final out = alerts(leases: [
        lease(id: 'L1', unitId: '2-01'),
        lease(id: 'L2', unitId: '2-02'),
        lease(id: 'L3', unitId: '2-03'),
      ]).where((a) => a.kind == AlertKind.rentDue).toList();

      // Jan 5 and Feb 5 fall inside 60 days; Dec 5 has already passed.
      expect(out, hasLength(2));
      expect(out.first.title, '3 rents due today');
      expect(out.first.body, contains('across 3 units'));
      expect(out.first.when, DateTime(2027, 1, 5, 8));
    });

    test('a single lease names the unit and the tenant', () {
      final out = alerts(leases: [lease(id: 'L1', unitId: 'G-01', tenant: 'Nile Insurance')])
          .where((a) => a.kind == AlertKind.rentDue);
      expect(out.first.title, 'Rent due today');
      expect(out.first.body, contains('Nile Insurance'));
      expect(out.first.body, contains('G-01'));
    });

    test('a lease that has ended raises nothing', () {
      final out = alerts(leases: [
        lease(id: 'L1', unitId: '2-01', end: DateTime(2026, 12, 31)),
      ]).where((a) => a.kind == AlertKind.rentDue);
      // Jan 5 is past its end, Feb 5 likewise.
      expect(out, isEmpty);
    });

    test('a rent-free lease raises nothing', () {
      expect(
        alerts(leases: [lease(id: 'L1', unitId: '2-01', rent: 0)])
            .where((a) => a.kind == AlertKind.rentDue),
        isEmpty,
      );
    });

    test('the due day is clamped to the month, as invoices clamp it', () {
      final out = alerts(leases: [lease(id: 'L1', unitId: '2-01', dueDay: 31)])
          .where((a) => a.kind == AlertKind.rentDue)
          .toList();
      expect(out.map((a) => a.when), contains(DateTime(2026, 12, 31, 8)));
      expect(out.map((a) => a.when), contains(DateTime(2027, 1, 31, 8)));
    });
  });

  group("the accountant's dates", () {
    Deadline due(DateTime when, {bool done = false, int? amount}) => Deadline(
          id: 'd1',
          title: 'VAT return',
          dueDate: when,
          amount: amount,
          done: done,
          createdByName: 'Accountant',
        );

    List<ScheduledAlert> deadlineAlerts(Deadline d) =>
        alerts(deadlines: [d]).where((a) => a.kind == AlertKind.deadline).toList();

    test('three days out and again on the day', () {
      final out = deadlineAlerts(due(DateTime(2026, 12, 30)));
      expect(out.map((a) => a.key), ['deadline:d1:soon', 'deadline:d1:day']);
      expect(out.first.when, DateTime(2026, 12, 27, 8));
      expect(out.last.when, DateTime(2026, 12, 30, 8));
      expect(out.last.title, 'Due today');
    });

    test('the notice comes from the setting', () {
      final out = alerts(deadlines: [due(DateTime(2026, 12, 30))], deadlineNotifyDays: 10);
      expect(out.first.when, DateTime(2026, 12, 20, 8));
      expect(out.first.title, 'Deadline coming up');
      expect(out.first.body, contains('December 30'));
    });

    test('a deadline inside three days only gets the day itself', () {
      final out = deadlineAlerts(due(DateTime(2026, 12, 8)));
      expect(out.map((a) => a.key), ['deadline:d1:day']);
    });

    test('nothing for one already done, or already past', () {
      expect(deadlineAlerts(due(DateTime(2026, 12, 30), done: true)), isEmpty);
      expect(deadlineAlerts(due(DateTime(2026, 12, 1))), isEmpty);
    });

    test('the amount rides along when there is one', () {
      final out = deadlineAlerts(due(DateTime(2026, 12, 30), amount: Money.birr(97500)));
      expect(out.last.body, contains('97,500'));
    });

    test('nothing is invented when the accountant gave no dates', () {
      expect(alerts().where((a) => a.kind == AlertKind.deadline), isEmpty);
    });
  });

  group('leases ending', () {
    LeaseAlert ending(DateTime end, {int window = 30}) {
      final l = lease(id: 'L1', unitId: '9-PH', tenant: 'Almaz', end: end);
      return LeaseAlert(
        lease: l,
        unit: unit('9-PH'),
        daysLeft: dateOnly(end).difference(dateOnly(today)).inDays,
        window: window,
      );
    }

    test('a month out and on the last day', () {
      final out = alerts(leaseAlerts: [ending(DateTime(2027, 1, 20))])
          .where((a) => a.kind == AlertKind.leaseEnding)
          .toList();
      expect(out.map((a) => a.key), ['lease:L1:ahead', 'lease:L1:last']);
      expect(out.first.when, DateTime(2026, 12, 21, 8));
      expect(out.last.body, contains('Almaz'));
      expect(out.last.body, contains('9-PH'));
    });

    test('a lease ending within the month only gets the last day', () {
      final out = alerts(leaseAlerts: [ending(DateTime(2026, 12, 20))])
          .where((a) => a.kind == AlertKind.leaseEnding);
      expect(out.map((a) => a.key), ['lease:L1:last']);
    });

    test('one already expired raises nothing', () {
      final out = alerts(leaseAlerts: [ending(DateTime(2026, 12, 1))]);
      expect(out.where((a) => a.kind == AlertKind.leaseEnding), isEmpty);
    });
  });

  group('the month-start nudge', () {
    test('is scheduled for the first of next month, when anything is let', () {
      final out = alerts(leases: [lease(id: 'L1', unitId: '2-01')])
          .where((a) => a.kind == AlertKind.issueInvoices)
          .toList();
      expect(out, hasLength(1));
      expect(out.single.when, DateTime(2027, 1, 1, 8));
      expect(out.single.body, contains('January'));
    });
  });

  group('the shape of the whole list', () {
    test('is in time order, and never in the past', () {
      final out = alerts(
        leases: [lease(id: 'L1', unitId: '2-01'), lease(id: 'L2', unitId: 'G-01', dueDay: 1)],
        deadlines: [
          Deadline(id: 'd1', title: 'VAT', dueDate: DateTime(2026, 12, 30), createdByName: 'A'),
        ],
        leaseAlerts: const [],
      );
      expect(out, isNotEmpty);
      for (var i = 1; i < out.length; i++) {
        expect(out[i].when.isBefore(out[i - 1].when), isFalse, reason: 'sorted');
      }
      for (final a in out) {
        expect(a.when.isAfter(today), isTrue, reason: '${a.key} is in the past');
      }
    });

    test('nothing at all for a building with nothing let and nothing dated', () {
      expect(alerts(), isEmpty, reason: 'no leases, no deadlines, nothing to say');
      expect(alerts(horizonDays: 0), isEmpty, reason: 'and nothing inside a zero horizon');
    });

    test('the horizon bounds it, so a phone holds a sane number', () {
      final many = [for (var i = 0; i < 40; i++) lease(id: 'L$i', unitId: 'u$i', dueDay: (i % 28) + 1)];
      final near = alerts(leases: many, horizonDays: 30);
      final far = alerts(leases: many, horizonDays: 60);
      expect(near.length, lessThan(far.length));
      expect(far.where((a) => a.when.isAfter(today.add(const Duration(days: 61)))), isEmpty);
    });
  });

  group('the settings behind the reminders', () {
    LeaseAlert ending(DateTime end) {
      final l = lease(id: 'L1', unitId: '9-PH', end: end);
      return LeaseAlert(
        lease: l,
        unit: unit('9-PH'),
        daysLeft: dateOnly(end).difference(dateOnly(today)).inDays,
        window: 30,
      );
    }

    test('the lease lead time comes from the setting, not from the code', () {
      final short = alerts(leaseAlerts: [ending(DateTime(2027, 1, 20))], leaseNotifyDays: 7);
      final long = alerts(leaseAlerts: [ending(DateTime(2027, 1, 20))], leaseNotifyDays: 40);
      expect(
        short.firstWhere((a) => a.key.endsWith(':ahead')).when,
        DateTime(2027, 1, 13, 8),
      );
      expect(
        long.firstWhere((a) => a.key.endsWith(':ahead')).when,
        DateTime(2026, 12, 11, 8),
        reason: '40 days before Jan 20',
      );
      // A lead time that lands before today is simply not scheduled.
      final past = alerts(leaseAlerts: [ending(DateTime(2027, 1, 20))], leaseNotifyDays: 45);
      expect(past.where((a) => a.key.endsWith(':ahead')), isEmpty);
    });

    test('a lead time longer than the notice left only leaves the last day', () {
      final out = alerts(leaseAlerts: [ending(DateTime(2027, 1, 20))], leaseNotifyDays: 365);
      expect(out.map((a) => a.key), ['lease:L1:last']);
    });

    test('the hour comes from the setting too', () {
      final out = alerts(
        deadlines: [
          Deadline(id: 'd1', title: 'VAT', dueDate: DateTime(2026, 12, 30), createdByName: 'A'),
        ],
        alertHour: 17,
      );
      expect(out.every((a) => a.when.hour == 17), isTrue);
    });
  });
}
