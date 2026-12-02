import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/domain/lease_alerts.dart';
import 'package:mystic_ledger_estates/domain/messages.dart';
import 'package:mystic_ledger_estates/models/lease.dart';
import 'package:mystic_ledger_estates/models/money.dart';
import 'package:mystic_ledger_estates/models/unit.dart';

void main() {
  final today = DateTime(2026, 12, 2);

  const units = {
    'G-01': Unit(id: 'G-01', floor: 0, label: 'G-01', type: UnitType.office),
    'G-02': Unit(id: 'G-02', floor: 0, label: 'G-02', type: UnitType.office),
    '2-01': Unit(id: '2-01', floor: 2, label: '2-01', type: UnitType.apartment),
  };

  Lease lease(String id, String unitId, {DateTime? end, DateTime? start, String tenant = 'A Tenant'}) => Lease(
        id: id,
        unitId: unitId,
        tenantName: tenant,
        monthlyRent: Money.birr(83000),
        dueDay: 1,
        start: start ?? DateTime(2025, 1, 1),
        end: end,
      );

  /// A lease ending [days] from today.
  Lease ending(String id, String unitId, int days, {String tenant = 'A Tenant'}) =>
      lease(id, unitId, end: today.add(Duration(days: days)), tenant: tenant);

  List<LeaseAlert> alerts(List<Lease> leases, {int firstAlertDays = 90}) => leaseAlerts(
        leases: leases,
        unitsById: units,
        today: today,
        firstAlertDays: firstAlertDays,
      );

  group('windows', () {
    test('90 days gives the three the design shows', () {
      expect(alertWindows(90), [90, 60, 30]);
    });

    test('a shorter first window drops the ones it never reaches', () {
      expect(alertWindows(45), [45, 30]);
      expect(alertWindows(30), [30]);
      expect(alertWindows(20), [20]);
    });

    test('60 is not repeated when it is the first window', () {
      expect(alertWindows(60), [60, 30]);
    });
  });

  group('which leases alert', () {
    test('a lease with no end date never alerts', () {
      expect(alerts([lease('l1', 'G-01')]), isEmpty);
    });

    test('one outside the window does not alert; inside it does', () {
      expect(alerts([ending('l1', 'G-01', 120)]), isEmpty);
      expect(alerts([ending('l1', 'G-01', 91)]), isEmpty);
      expect(alerts([ending('l1', 'G-01', 90)]), hasLength(1));
    });

    test('each lease reports the tightest window it has entered', () {
      final out = alerts([
        ending('a', 'G-01', 90),
        ending('b', 'G-02', 45),
        ending('c', '2-01', 10),
      ]);
      expect(out.map((a) => a.window), [30, 60, 90], reason: 'most urgent first');
      expect(out.map((a) => a.lease.id), ['c', 'b', 'a']);
    });

    test('an expired lease alerts with window 0 and a negative daysLeft', () {
      final out = alerts([ending('l1', 'G-01', -4)]);
      expect(out.single.expired, isTrue);
      expect(out.single.window, 0);
      expect(out.single.daysLeft, -4);
      expect(out.single.whenText, 'expired 4 days ago');
    });

    test('the last day reads as today and is not yet expired', () {
      final out = alerts([ending('l1', 'G-01', 0)]);
      expect(out.single.lastDay, isTrue);
      expect(out.single.expired, isFalse);
      expect(out.single.whenText, 'today');
      expect(alerts([ending('l2', 'G-01', 1)]).single.whenText, 'tomorrow');
    });

    test('a lease already replaced on its unit is left out', () {
      // The old lease expired, but a new one is running on the same unit —
      // somebody has already dealt with it.
      final out = alerts([
        ending('old', 'G-01', -10),
        lease('new', 'G-01', start: today.subtract(const Duration(days: 5))),
      ]);
      expect(out, isEmpty);
    });

    test('an expired lease with nothing to replace it still alerts', () {
      final out = alerts([
        ending('old', 'G-01', -10),
        // A replacement that has not started yet does not count as running.
        lease('later', 'G-01', start: today.add(const Duration(days: 20))),
      ]);
      expect(out.map((a) => a.lease.id), ['old']);
    });

    test('the unit label comes from the unit, falling back to the id', () {
      expect(alerts([ending('l1', 'G-01', 10)]).single.unitLabel, 'G-01');
      final orphan = leaseAlerts(
        leases: [ending('l2', 'ghost', 10)],
        unitsById: const {},
        today: today,
        firstAlertDays: 90,
      );
      expect(orphan.single.unitLabel, 'ghost');
      expect(orphan.single.unit, isNull);
    });
  });

  group('the stakeholder message', () {
    test('lists each lease with its unit, tenant, timing and rent', () {
      final text = leaseAlertsMessage(
        buildingName: 'The Building',
        alerts: alerts([ending('a', 'G-01', 30, tenant: 'Company A')]),
      );
      expect(text, contains('The Building'));
      expect(text, contains('G-01'));
      expect(text, contains('Company A'));
      expect(text, contains('in 30 days'));
      expect(text, contains('83,000'));
      expect(text, contains('Please decide on renewals.'));
    });

    test('says how many have already expired, and asks for a decision now', () {
      final text = leaseAlertsMessage(
        buildingName: 'B',
        alerts: alerts([ending('a', 'G-01', -3), ending('b', 'G-02', 20)]),
      );
      expect(text, contains('leases ending (2)'));
      expect(text, contains('1 already expired'));
    });

    test('an empty list says so rather than sending a bare heading', () {
      expect(
        leaseAlertsMessage(buildingName: 'B', alerts: const []),
        'B: no leases are ending soon.',
      );
    });

    test('Amharic keeps the names and figures as data', () {
      final text = leaseAlertsMessage(
        buildingName: 'B',
        alerts: alerts([ending('a', 'G-01', 30, tenant: 'Company A')]),
        language: MessageLanguage.amharic,
      );
      expect(text, contains('Company A'));
      expect(text, contains('G-01'));
      expect(text, contains('83,000'));
      expect(text, contains('ብር/ወር'));
      expect(text, isNot(contains('in 30 days')));
    });
  });
}
