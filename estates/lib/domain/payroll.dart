import '../models/money.dart';
import '../models/pay_run.dart';
import '../models/staff.dart';
import 'tax_rules.dart';

/// Works out one person's pay for a month at the building's own rates.
///
/// Income tax is progressive over [TaxRules.employmentBrackets]; both pension
/// shares are a flat percentage of the basic salary. Everything is derived
/// here and then stored on the [PayLine], so a sealed run keeps saying what
/// was actually paid even after a salary or a bracket changes.
PayLine payLineFor(Staff person, TaxRules rules) => PayLine(
      staffId: person.id,
      name: person.name,
      role: person.role,
      gross: person.monthlyGross,
      incomeTax: rules.employmentTax(person.monthlyGross),
      employeePension: Money.percentOf(person.monthlyGross, rules.pensionEmployeeRate),
      employerPension: Money.percentOf(person.monthlyGross, rules.pensionEmployerRate),
    );

/// Builds the month's pay run from whoever was employed during it.
///
/// Somebody who started mid-month or left mid-month is included at their full
/// salary: the ledger does not pro-rate, because part-month pay is a decision
/// between the building and that person, not something to infer. Adjust their
/// salary for the month if it differs.
///
/// Returns a run that has not been sealed by anybody yet — the caller fills
/// that in, because sealing is a person doing something.
List<PayLine> payLinesFor({
  required List<Staff> staff,
  required int year,
  required int month,
  required TaxRules rules,
}) {
  final who = staff.where((p) => p.employedIn(year, month)).toList()
    ..sort((a, b) {
      // Highest paid first, as the design's table reads.
      final byPay = b.monthlyGross.compareTo(a.monthlyGross);
      return byPay != 0 ? byPay : a.name.compareTo(b.name);
    });
  return [for (final p in who) payLineFor(p, rules)];
}

/// Why this month cannot be run, or null when it can.
///
/// [monthIsOver] means the month's last day has arrived — payday itself, not
/// the day after — because that is when a building pays its staff.
String? payRunProblem({
  required List<PayLine> lines,
  required bool alreadyRun,
  required bool monthIsOver,
}) {
  if (alreadyRun) return 'This month has already been run.';
  if (lines.isEmpty) return 'Nobody was on the payroll that month.';
  if (!monthIsOver) return 'Wait until the month has ended before running it.';
  return null;
}
