import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/data/demo_repository.dart';
import 'package:mystic_ledger_estates/domain/tenant_import.dart';
import 'package:mystic_ledger_estates/models/money.dart';
import 'package:mystic_ledger_estates/state/estates_state.dart';

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  final today = DateTime(2026, 12, 30);

  group('splitCsvLine', () {
    test('quotes protect commas and escape quotes', () {
      expect(splitCsvLine('3-02,"Selam Trading, PLC","83,000"'), ['3-02', 'Selam Trading, PLC', '83,000']);
      expect(splitCsvLine('a,"say ""hi""",b'), ['a', 'say "hi"', 'b']);
    });

    test('tabs from a spreadsheet paste work too', () {
      expect(splitCsvLine('3-02\tSelam\t83000'), ['3-02', 'Selam', '83000']);
    });
  });

  group('parseTenantCsv', () {
    test('the template parses cleanly', () {
      final p = parseTenantCsv(tenantCsvTemplate, today: today);
      expect(p.errors, isEmpty);
      expect(p.rows, hasLength(2));
      expect(p.rows.first.rent, Money.birr(83000));
      expect(p.rows.first.openingBalance, Money.birr(95450));
      expect(p.rows.first.start, DateTime(2026, 1, 1));
    });

    test('columns can be in any order and optional ones can be missing', () {
      final p = parseTenantCsv('Tenant,Rent,Unit\nAbel,20000,5-02\n', today: today);
      expect(p.errors, isEmpty);
      expect(p.rows.single.unitLabel, '5-02');
      expect(p.rows.single.dueDay, 1);
      expect(p.rows.single.start, DateTime(2026, 12, 1));
    });

    test('bad lines are reported with their line number and skipped', () {
      final p = parseTenantCsv('unit,tenant,rent,start\n5-01,Abel,lots,2026-01-01\n5-02,Ruth,20000,soon\n5-03,Eden,21000,2026-02-01\n', today: today);
      expect(p.rows.map((r) => r.unitLabel), ['5-03']);
      expect(p.errors, hasLength(2));
      expect(p.errors.first, startsWith('Line 2:'));
    });

    test('a unit listed twice is refused the second time', () {
      final p = parseTenantCsv('unit,tenant,rent\n5-01,A,1000\n5-01,B,1000\n', today: today);
      expect(p.rows, hasLength(1));
      expect(p.errors.single, contains('already appears on line 2'));
    });

    test('missing required column', () {
      expect(parseTenantCsv('unit,tenant\n1-01,x\n', today: today).errors.single, contains('"rent"'));
    });
  });

  test('importing into the sample building skips occupied and unknown units', () async {
    final s = EstatesState(DemoEstatesRepository(today: today), clock: () => today);
    await _settle();
    await _settle();
    final vacant = s.units.firstWhere((u) => s.activeLeaseFor(u.id) == null).label;
    final occupied = s.units.firstWhere((u) => s.activeLeaseFor(u.id) != null).label;
    final parse = parseTenantCsv(
      'unit,tenant,rent,opening_balance\n$vacant,New Person,25000,10000\n$occupied,Someone,20000,0\n99-01,Nobody,1000,0\n',
      today: today,
    );
    final checks = s.checkImport(parse);
    expect(checks.where((c) => c.ok), hasLength(1));

    final n = await s.applyImport(checks);
    await _settle();
    expect(n, 1);
    final unit = s.units.firstWhere((u) => u.label == vacant);
    final lease = s.activeLeaseFor(unit.id)!;
    expect(lease.tenantName, 'New Person');
    expect(s.hasOpeningBalance(lease.id), isTrue);
  });

  group('end date and withholding columns', () {
    test('reads an end date and a yes/no withholding flag', () {
      final p = parseTenantCsv(
        'unit,tenant,rent,end,withholds\n'
        'G-01,Company A,83000,2027-12-31,yes\n'
        'G-02,Person B,22000,,no\n'
        'G-03,Company C,30000,2028-06-30,YES\n'
        'G-04,Person D,19000,,\n',
        today: DateTime(2026, 12, 1),
      );
      expect(p.errors, isEmpty);
      expect(p.rows, hasLength(4));
      expect(p.rows[0].end, DateTime(2027, 12, 31));
      expect(p.rows[0].tenantWithholds, isTrue);
      expect(p.rows[1].end, isNull);
      expect(p.rows[1].tenantWithholds, isFalse);
      expect(p.rows[2].tenantWithholds, isTrue, reason: 'case should not matter');
      // An empty withholds cell means no, not an error.
      expect(p.rows[3].tenantWithholds, isFalse);
    });

    test('a withholding cell that is neither yes nor no is reported, not guessed', () {
      final p = parseTenantCsv(
        'unit,tenant,rent,withholds\nG-01,Company A,83000,maybe\n',
        today: DateTime(2026, 12, 1),
      );
      expect(p.rows, isEmpty);
      expect(p.errors.single, contains('must be yes or no'));
    });

    test('a bad or backwards end date is reported with its line', () {
      final p = parseTenantCsv(
        'unit,tenant,rent,start,end\n'
        'G-01,Company A,83000,2026-01-01,not-a-date\n'
        'G-02,Person B,22000,2026-06-01,2026-01-01\n',
        today: DateTime(2026, 12, 1),
      );
      expect(p.rows, isEmpty);
      expect(p.errors, hasLength(2));
      expect(p.errors[0], contains('Line 2'));
      expect(p.errors[0], contains('not a date'));
      expect(p.errors[1], contains('end is before start'));
    });

    test('the template parses cleanly and carries both new columns', () {
      final p = parseTenantCsv(tenantCsvTemplate, today: DateTime(2026, 12, 1));
      expect(p.errors, isEmpty);
      expect(p.rows, hasLength(2));
      expect(p.rows.first.tenantWithholds, isTrue);
      expect(p.rows.first.end, isNotNull);
      expect(p.rows.last.tenantWithholds, isFalse);
      expect(p.rows.last.end, isNull);
    });
  });
}
