import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/data/demo_repository.dart';
import 'package:mystic_ledger_estates/domain/ledger_math.dart';
import 'package:mystic_ledger_estates/models/audit_entry.dart';
import 'package:mystic_ledger_estates/models/invoice.dart';
import 'package:mystic_ledger_estates/models/lease.dart';
import 'package:mystic_ledger_estates/models/money.dart';
import 'package:mystic_ledger_estates/state/estates_state.dart';

Future<void> _settle() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  final today = DateTime(2026, 12, 10);

  Future<EstatesState> load() async {
    final s = EstatesState(DemoEstatesRepository(today: today), clock: () => today);
    await _settle();
    return s;
  }

  InvoiceView unpaid(EstatesState s) =>
      s.invoiceViews.firstWhere((v) => v.paid == 0 && v.balance > 0 && v.invoice.isFor(2026, 12));

  test('a void invoice is owed by nobody, counts nowhere, and stays in the ledger', () async {
    final s = await load();
    final v = unpaid(s);
    final owed = s.balanceForUnit(v.invoice.unitId);
    final expected = s.thisMonth.expected;

    await s.voidInvoice(v.invoice, reason: 'Issued by mistake');
    await _settle();

    final after = s.invoiceViews.firstWhere((x) => x.invoice.id == v.invoice.id);
    expect(after.status, InvoiceStatus.voided);
    expect(s.balanceForUnit(v.invoice.unitId), owed - v.invoice.total);
    expect(s.thisMonth.expected, expected - v.invoice.total);
    expect(s.canVoid(after.invoice), isFalse);
    final line = s.audit.firstWhere((a) => a.kind == AuditKind.invoice);
    expect(line.summary, contains('Issued by mistake'));
    expect(line.summary, contains(v.invoice.number));
    // The same month does not come back to be issued.
    expect(s.invoicesToIssue(2026, 12).where((i) => i.id == v.invoice.id), isEmpty);
    expect(() => s.voidInvoice(v.invoice, reason: 'again'), throwsArgumentError);
  });

  test('needs a reason, and somebody allowed to issue invoices', () async {
    final s = await load();
    final inv = unpaid(s).invoice;
    expect(() => s.voidInvoice(inv, reason: '  '), throwsArgumentError);
    await s.updatePolicy(financeCapabilities: {'payments'}, summary: 'x');
    await _settle();
    s.actAs('accountant');
    expect(s.canVoid(inv), isFalse);
    expect(() => s.voidInvoice(inv, reason: 'x'), throwsStateError);
  });

  test('one with money on it waits until the payment is reversed', () async {
    final s = await load();
    final paid = s.invoiceViews.firstWhere((v) =>
        v.invoice.isFor(2026, 12) &&
        v.paid > 0 &&
        s.payments.where((p) => p.allocations.containsKey(v.invoice.id)).length == 1);
    expect(() => s.voidInvoice(paid.invoice, reason: 'x'), throwsArgumentError);
    await s.reversePayment(s.payments.firstWhere((p) => p.allocations.containsKey(paid.invoice.id)), 'x');
    await _settle();
    await s.voidInvoice(paid.invoice, reason: 'x');
    await _settle();
    expect(s.invoices.firstWhere((i) => i.id == paid.invoice.id).voided, isTrue);
  });

  test('a closed month stays closed', () async {
    final s = await load();
    final old = s.invoiceViews.firstWhere((v) => v.paid == 0 && v.invoice.isFor(2026, 11)).invoice;
    for (final e in s.expenses.where((e) => e.status.name == 'pending').toList()) {
      if (e.spentOn.isBefore(DateTime(2026, 12, 1))) await s.decideExpense(e, approve: false);
    }
    await s.closeMonth(2026, 11);
    await _settle();
    expect(s.canVoid(old), isFalse);
    expect(() => s.voidInvoice(old, reason: 'x'), throwsArgumentError);
  });

  test('a guest who leaves early is invoiced for the days they stayed', () async {
    final s = await load();
    final stay = Lease(
      id: 'S1',
      unitId: '5-03',
      tenantName: 'A Guest',
      rent: Money.birr(1500),
      period: RentPeriod.daily,
      dueDay: 10,
      start: today,
      end: DateTime(2026, 12, 14),
    );
    await s.saveLease(stay, isNew: true);
    await _settle();
    await s.issueInvoices(2026, 12, 'December 2026');
    await _settle();
    expect(s.balanceForUnit('5-03'), Money.birr(7500));

    await s.voidInvoice(s.invoices.firstWhere((i) => i.leaseId == 'S1'), reason: 'Left early');
    await _settle();
    expect(s.balanceForUnit('5-03'), 0);
    await s.endLease(stay, DateTime(2026, 12, 11));
    await _settle();
    await s.issueInvoices(2026, 12, 'December 2026');
    await _settle();
    expect(s.balanceForUnit('5-03'), Money.birr(3000));
  });
}
