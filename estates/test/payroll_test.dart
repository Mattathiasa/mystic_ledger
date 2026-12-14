import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/data/demo_repository.dart';
import 'package:mystic_ledger_estates/domain/payroll.dart';
import 'package:mystic_ledger_estates/domain/tax_rules.dart';
import 'package:mystic_ledger_estates/models/pay_run.dart';
import 'package:mystic_ledger_estates/models/staff.dart';
import 'package:mystic_ledger_estates/models/money.dart';
import 'package:mystic_ledger_estates/state/estates_state.dart';

void main() {
  const rules = TaxRules.ethiopia2025;

  group('employment income tax', () {
    // Every figure here is read off design/Payroll.dc.html. If the brackets
    // are ever edited by hand these are what prove the schedule still
    // produces the numbers the building was shown.
    test('matches the design worked figures, person by person', () {
      expect(rules.employmentTax(Money.birr(25000)), Money.birr(6700)); // manager
      expect(rules.employmentTax(Money.birr(6000)), Money.birr(700)); //   guard
      expect(rules.employmentTax(Money.birr(4500)), Money.birr(400)); //   cleaner
    });

    test('the whole payroll reconciles to the design totals', () {
      const gross = [25000, 6000, 6000, 6000, 4500, 4500];
      final total = gross.fold<int>(0, (t, g) => t + Money.birr(g));
      final tax = gross.fold<int>(0, (t, g) => t + rules.employmentTax(Money.birr(g)));
      final employee = gross.fold<int>(
          0, (t, g) => t + Money.percentOf(Money.birr(g), rules.pensionEmployeeRate));
      final employer = gross.fold<int>(
          0, (t, g) => t + Money.percentOf(Money.birr(g), rules.pensionEmployerRate));

      expect(total, Money.birr(52000));
      expect(tax, Money.birr(9600));
      expect(employee, Money.birr(3640));
      expect(employer, Money.birr(5720));
      // Take home, and what the building really spends.
      expect(total - tax - employee, Money.birr(38760));
      expect(total + employer, Money.birr(57720));
      // The pension agency gets both halves.
      expect(employee + employer, Money.birr(9360));
    });

    test('the first band is free, and the boundaries are inclusive', () {
      expect(rules.employmentTax(0), 0);
      expect(rules.employmentTax(Money.birr(2000)), 0, reason: 'top of the free band');
      // One birr into the next band is taxed only on that birr.
      expect(rules.employmentTax(Money.birr(2001)), Money.percentOf(Money.birr(1), 1500));
    });

    test('each band is taxed at its own rate, not the whole salary', () {
      // 10,000 is the top of the 25% band: 0 + 300 + 600 + 750.
      expect(rules.employmentTax(Money.birr(10000)), Money.birr(1650));
      // A flat 25% of 10,000 would be 2,500 — the mistake this guards.
      expect(rules.employmentTax(Money.birr(10000)), isNot(Money.birr(2500)));
    });

    test('a negative or zero gross pays nothing', () {
      expect(rules.employmentTax(-Money.birr(1000)), 0);
    });

    test('is a separate schedule from rental income tax', () {
      // The same amount is taxed differently as salary and as annual rent.
      final asSalary = rules.employmentTax(Money.birr(25000));
      final asRent = rules.individualRentalTax(Money.birr(25000));
      expect(asSalary, isNot(asRent));
      expect(rules.employmentBrackets, isNot(rules.individualRentalBrackets));
    });
  });

  group('editing the schedule', () {
    test('round-trips through toMap/fromMap', () {
      final custom = rules.copyWith(employmentBrackets: const [
        Bracket(300000, 0),
        Bracket(null, 2000),
      ]);
      final back = TaxRules.fromMap(custom.toMap());
      expect(back.employmentBrackets, hasLength(2));
      expect(back.employmentTax(Money.birr(5000)), Money.percentOf(Money.birr(2000), 2000));
    });

    test('a map written before payroll existed keeps the seeded schedule', () {
      final old = TaxRules.fromMap({
        'label': 'Old',
        'companyRentalRate': 3000,
        'vatRate': 1500,
        'brackets': [
          {'upTo': null, 'rate': 3500},
        ],
      });
      expect(old.employmentBrackets, TaxRules.defaultEmploymentBrackets);
      expect(old.employmentTax(Money.birr(6000)), Money.birr(700));
    });

    test('an incoherent schedule is refused with a reason', () {
      expect(rules.copyWith(employmentBrackets: const []).problem, contains('employment bracket'));
      expect(
        rules.copyWith(employmentBrackets: const [Bracket(200000, 0)]).problem,
        contains('open-ended'),
      );
      expect(
        rules.copyWith(employmentBrackets: const [Bracket(200000, 0), Bracket(100000, 1500), Bracket(null, 3500)])
            .problem,
        contains('must end above'),
      );
      expect(
        rules.copyWith(employmentBrackets: const [Bracket(200000, 20000), Bracket(null, 3500)]).problem,
        contains('between 0% and 100%'),
      );
    });
  });

  group('a pay run', () {
    // The design's six staff, exactly as Payroll.dc.html lists them.
    final crew = [
      ('Bekele A.', 'Building manager', 25000),
      ('Girma T.', 'Guard · day', 6000),
      ('Tesfaye M.', 'Guard · night', 6000),
      ('Abdi K.', 'Guard · parking', 6000),
      ('Hirut G.', 'Cleaner', 4500),
      ('Kidist B.', 'Cleaner', 4500),
    ];

    List<Staff> staff({DateTime? ended}) => [
          for (var i = 0; i < crew.length; i++)
            Staff(
              id: 's$i',
              name: crew[i].$1,
              role: crew[i].$2,
              monthlyGross: Money.birr(crew[i].$3),
              startedOn: DateTime(2025, 1, 1),
              endedOn: i == 0 ? ended : null,
            ),
        ];

    PayRun run(List<Staff> who) => PayRun(
          id: PayRun.idFor(2026, 11),
          year: 2026,
          month: 11,
          lines: payLinesFor(staff: who, year: 2026, month: 11, rules: rules),
          sealedBy: 'u',
          sealedByName: 'An owner',
          sealedAt: DateTime(2026, 12, 1),
        );

    test('every total matches the design, to the santim', () {
      final r = run(staff());
      expect(r.lines, hasLength(6));
      expect(r.gross, Money.birr(52000));
      expect(r.incomeTax, Money.birr(9600));
      expect(r.employeePension, Money.birr(3640));
      expect(r.employerPension, Money.birr(5720));
      expect(r.takeHome, Money.birr(38760));
      expect(r.pensionTotal, Money.birr(9360));
      expect(r.realCost, Money.birr(57720));
    });

    test('what leaves the bank adds up to the real cost', () {
      final r = run(staff());
      // The design's panel: salaries + income tax + pension = real cost.
      expect(r.takeHome + r.incomeTax + r.pensionTotal, r.realCost);
      // And the other way of saying it: gross plus the employer's share.
      expect(r.realCost, r.gross + r.employerPension);
    });

    test('one line reads exactly as the design row does', () {
      final manager = run(staff()).lines.first;
      expect(manager.name, 'Bekele A.');
      expect(manager.gross, Money.birr(25000));
      expect(manager.incomeTax, Money.birr(6700));
      expect(manager.employeePension, Money.birr(1750));
      expect(manager.takeHome, Money.birr(16550));
      expect(manager.employerPension, Money.birr(2750));
      expect(manager.cost, Money.birr(27750));
    });

    test('highest paid first, so the table reads as the design does', () {
      final names = run(staff()).lines.map((l) => l.name).toList();
      expect(names.first, 'Bekele A.');
      expect(names.last, isIn(['Hirut G.', 'Kidist B.']));
    });

    test('somebody who left before the month is left out', () {
      final gone = run(staff(ended: DateTime(2026, 10, 31)));
      expect(gone.lines, hasLength(5));
      expect(gone.gross, Money.birr(27000));
      // Still included if they left during the month, at full salary.
      final mid = run(staff(ended: DateTime(2026, 11, 15)));
      expect(mid.lines, hasLength(6));
      expect(mid.gross, Money.birr(52000));
    });

    test('the id is the month, so a month cannot be run twice', () {
      expect(PayRun.idFor(2026, 11), '202611');
      expect(PayRun.idFor(2026, 1), '202601');
    });

    test('the figures are frozen, not recalculated', () {
      final r = run(staff());
      final back = PayRun.fromMap(r.id, r.toMap());
      expect(back.incomeTax, Money.birr(9600));
      expect(back.lines.first.incomeTax, Money.birr(6700));
      expect(back.takeHome, r.takeHome);
      expect(back.allPaidOver, isFalse);
    });

    test('refuses an empty month, a repeat, and a month still running', () {
      final lines = payLinesFor(staff: staff(), year: 2026, month: 11, rules: rules);
      expect(payRunProblem(lines: lines, alreadyRun: false, monthIsOver: true), isNull);
      expect(payRunProblem(lines: lines, alreadyRun: true, monthIsOver: true), contains('already'));
      expect(payRunProblem(lines: const [], alreadyRun: false, monthIsOver: true), contains('Nobody'));
      expect(
        payRunProblem(lines: lines, alreadyRun: false, monthIsOver: false),
        contains('until the month has ended'),
      );
    });
  });

  group('staff records', () {
    Staff person({DateTime? ended, Santim gross = 600000}) => Staff(
          id: 's1',
          name: 'Girma T.',
          role: 'Guard · night',
          monthlyGross: gross,
          startedOn: DateTime(2026, 3, 1),
          endedOn: ended,
        );

    test('employedIn covers the month they joined and the month they left', () {
      expect(person().employedIn(2026, 2), isFalse);
      expect(person().employedIn(2026, 3), isTrue);
      expect(person().employedIn(2026, 12), isTrue);
      final left = person(ended: DateTime(2026, 6, 10));
      expect(left.employedIn(2026, 6), isTrue, reason: 'paid for the month they left');
      expect(left.employedIn(2026, 7), isFalse);
    });

    test('refuses no name, no role, no salary, and leaving before starting', () {
      expect(person().problem, isNull);
      expect(person().copyWith(name: '  ').problem, isNotNull);
      expect(person().copyWith(role: '').problem, isNotNull);
      expect(person(gross: 0).problem, contains('monthly salary'));
      expect(
        person(ended: DateTime(2026, 1, 1)).problem,
        contains('cannot have left before they started'),
      );
    });

    test('round-trips through toMap/fromMap', () {
      final back = Staff.fromMap('s1', person(ended: DateTime(2026, 6, 10)).toMap());
      expect(back.name, 'Girma T.');
      expect(back.monthlyGross, 600000);
      expect(back.endedOn, DateTime(2026, 6, 10));
    });
  });

  group('the payroll through the state', () {
    // Mid-December, so November is the latest month that can be run and
    // December still has days left in it.
    final today = DateTime(2026, 12, 15);

    Future<EstatesState> load() async {
      final state = EstatesState(DemoEstatesRepository(today: today), clock: () => today);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      return state;
    }

    test('the sample building arrives with staff and last month already sealed', () async {
      final s = await load();
      expect(s.staff, isNotEmpty);
      // One of the six left this month — gone from activeStaff, but the
      // already-sealed November run still names all six, since she was
      // employed the whole of that month.
      expect(s.activeStaff, hasLength(s.staff.length - 1));
      final sealed = s.payRunFor(2026, 11);
      expect(sealed, isNotNull);
      expect(sealed!.lines, hasLength(s.staff.length));
      expect(sealed.salariesPaid.done, isTrue, reason: 'the staff were paid on payday');
      expect(sealed.taxPaid.done, isFalse);
      expect(sealed.allPaidOver, isFalse);
    });

    test('a month already sealed cannot be run again', () async {
      final s = await load();
      expect(s.payRunProblemFor(2026, 11), contains('already'));
      expect(() => s.sealPayRun(2026, 11), throwsArgumentError);
    });

    test('a month still running cannot be sealed, but its last day can be', () async {
      final s = await load();
      expect(s.payRunProblemFor(2026, 12), contains('until the month has ended'));
      final onPayday = EstatesState(
        DemoEstatesRepository(today: DateTime(2026, 12, 31)),
        clock: () => DateTime(2026, 12, 31),
      );
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(onPayday.payRunProblemFor(2026, 12), isNull, reason: 'payday is the last day');
    });

    test('a configured payday replaces the month\'s last day', () async {
      final s = EstatesState(
        DemoEstatesRepository(today: DateTime(2026, 12, 20)),
        clock: () => DateTime(2026, 12, 20),
      );
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      await s.updatePolicy(payday: 20, summary: 'set payday to the 20th');
      await Future<void>.delayed(Duration.zero);
      expect(s.payRunProblemFor(2026, 12), isNull, reason: 'the 20th has arrived, same as the configured payday');

      final beforePayday = EstatesState(
        DemoEstatesRepository(today: DateTime(2026, 12, 19)),
        clock: () => DateTime(2026, 12, 19),
      );
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      await beforePayday.updatePolicy(payday: 20, summary: 'set payday to the 20th');
      await Future<void>.delayed(Duration.zero);
      expect(beforePayday.payRunProblemFor(2026, 12), contains('until the month has ended'));
    });

    test('sealing a month freezes its figures and writes to the audit scroll', () async {
      final s = await load();
      final draft = s.draftPayRun(2026, 10);
      final auditBefore = s.audit.length;
      await s.sealPayRun(2026, 10);
      await Future<void>.delayed(Duration.zero);

      final sealed = s.payRunFor(2026, 10);
      expect(sealed, isNotNull);
      expect(sealed!.id, '202610');
      expect(sealed.gross, draft.fold<int>(0, (t, l) => t + l.gross));
      expect(sealed.realCost, sealed.gross + sealed.employerPension);
      expect(s.audit.length, auditBefore + 1);
      final entry = s.audit.firstWhere((e) => e.kind.name == 'payroll' && e.summary.contains('sealed'));
      expect(entry.summary, contains('pay run'));
      expect(entry.ref, 'payruns/202610');

      // A later salary change does not move a sealed month.
      final raised = s.staff.first.copyWith(monthlyGross: s.staff.first.monthlyGross + 100000);
      await s.saveStaff(raised, isNew: false);
      await Future<void>.delayed(Duration.zero);
      expect(s.payRunFor(2026, 10)!.gross, sealed.gross);
      expect(s.draftPayRun(2026, 12).fold<int>(0, (t, l) => t + l.gross), greaterThan(sealed.gross));
    });

    test('a payment is recorded once, and needs its receipt number', () async {
      final s = await load();
      final run = s.payRunFor(2026, 11)!;
      expect(
        () => s.recordPayOver(run, PayOverKind.tax, receiptNo: '   '),
        throwsArgumentError,
      );
      await s.recordPayOver(run, PayOverKind.tax, receiptNo: 'TAX-2026-11');
      await Future<void>.delayed(Duration.zero);
      final after = s.payRunFor(2026, 11)!;
      expect(after.taxPaid.done, isTrue);
      expect(after.taxPaid.receiptNo, 'TAX-2026-11');
      expect(after.salariesPaid.done, isTrue, reason: 'the other records are untouched');
      expect(after.pensionPaid.done, isFalse);
      expect(
        s.audit.where((e) => e.kind.name == 'payroll' && e.summary.contains('TAX-2026-11')),
        hasLength(1),
      );
    });

    test('somebody who has left drops out of later months but stays on the list', () async {
      final s = await load();
      final leaving = s.staff.first;
      await s.saveStaff(leaving.copyWith(endedOn: DateTime(2026, 11, 30)), isNew: false);
      await Future<void>.delayed(Duration.zero);

      expect(s.staff.map((p) => p.id), contains(leaving.id), reason: 'never deleted');
      expect(s.activeStaff.map((p) => p.id), isNot(contains(leaving.id)));
      expect(s.draftPayRun(2026, 11).map((l) => l.staffId), contains(leaving.id));
      expect(s.draftPayRun(2026, 12).map((l) => l.staffId), isNot(contains(leaving.id)));
    });

    test('a staff record with a problem is refused before it reaches the repository', () async {
      final s = await load();
      expect(
        () => s.saveStaff(s.staff.first.copyWith(name: '  '), isNew: false),
        throwsArgumentError,
      );
      expect(
        () => s.saveStaff(s.staff.first.copyWith(monthlyGross: 0), isNew: false),
        throwsArgumentError,
      );
    });

    test('only an owner may change the payroll', () async {
      final repo = DemoEstatesRepository(today: today)..currentUid = 'netsanet';
      final s = EstatesState(repo, clock: () => today);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(s.myRoles, {MemberRole.finance});
      expect(() => s.sealPayRun(2026, 10), throwsA(isA<StateError>()));
      expect(
        () => s.saveStaff(s.staff.first.copyWith(role: 'Supervisor'), isNew: false),
        throwsA(isA<StateError>()),
      );
    });
  });
}
