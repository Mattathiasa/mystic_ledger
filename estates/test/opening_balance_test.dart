import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/data/demo_repository.dart';
import 'package:mystic_ledger_estates/domain/invoice_generator.dart';
import 'package:mystic_ledger_estates/models/invoice.dart';
import 'package:mystic_ledger_estates/models/lease.dart';
import 'package:mystic_ledger_estates/models/money.dart';
import 'package:mystic_ledger_estates/models/unit.dart';
import 'package:mystic_ledger_estates/state/estates_state.dart';

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  final today = DateTime(2026, 12, 30);

  test('opening balance invoice: one per lease, no VAT, due today', () {
    final lease = Lease(
      id: 'L1',
      unitId: 'u',
      tenantName: 'Selam Trading PLC',
      monthlyRent: Money.birr(83000),
      dueDay: 1,
      start: DateTime(2025, 1, 1),
    );
    const unit = Unit(id: '3-02', floor: 3, label: '3-02', type: UnitType.office);
    final inv = openingBalanceInvoice(lease: lease, unit: unit, amount: Money.birr(190900), today: today);
    expect(inv.id, 'L1_opening');
    expect(inv.isOpening, isTrue);
    expect(inv.vat, 0);
    expect(inv.total, Money.birr(190900));
    expect(inv.dueDate, DateTime(2026, 12, 30));
    expect(() => openingBalanceInvoice(lease: lease, unit: unit, amount: 0, today: today), throwsArgumentError);
  });

  test('opening balances are owed but are not this month\'s rent or taxable income', () async {
    final s = EstatesState(DemoEstatesRepository(today: today), clock: () => today);
    await _settle();
    await _settle();
    final before = s.thisMonth;
    final rentBefore = s.fiscalYearRent;
    final lease = s.leases.firstWhere((l) => s.activeLeaseFor(l.unitId) != null);

    await s.addOpeningBalance(lease, Money.birr(50000));
    await _settle();

    expect(s.hasOpeningBalance(lease.id), isTrue);
    expect(s.owing.any((v) => v.invoice.kind == InvoiceKind.opening && v.balance == Money.birr(50000)), isTrue);
    expect(s.thisMonth.expected, before.expected);
    expect(s.fiscalYearRent, rentBefore);
    expect(() => s.addOpeningBalance(lease, Money.birr(1)), throwsStateError);
  });
}
