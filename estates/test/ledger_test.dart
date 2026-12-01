import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/domain/invoice_generator.dart';
import 'package:mystic_ledger_estates/domain/ledger_math.dart';
import 'package:mystic_ledger_estates/models/building.dart';
import 'package:mystic_ledger_estates/models/expense.dart';
import 'package:mystic_ledger_estates/models/invoice.dart';
import 'package:mystic_ledger_estates/models/lease.dart';
import 'package:mystic_ledger_estates/models/money.dart';
import 'package:mystic_ledger_estates/models/payment.dart';
import 'package:mystic_ledger_estates/models/unit.dart';

final _building = Building(
  id: 'b',
  name: 'Test Tower',
  city: 'Addis Ababa',
  floorCount: 10,
  ownership: OwnershipType.company,
  coOwners: const [],
  vatRegistered: true,
  approvalThreshold: Money.birr(30000),
  createdBy: 'u',
);

const _office = Unit(id: '3-02', floor: 3, label: '3-02', type: UnitType.office);
const _flat = Unit(id: '8-01', floor: 8, label: '8-01', type: UnitType.apartment);

final _officeLease = Lease(
  id: 'L1',
  unitId: '3-02',
  tenantName: 'Selam Trading PLC',
  monthlyRent: Money.birr(83000),
  dueDay: 1,
  start: DateTime(2026, 1, 1),
);

final _flatLease = Lease(
  id: 'L2',
  unitId: '8-01',
  tenantName: 'Hanna Tesfaye',
  monthlyRent: Money.birr(22000),
  dueDay: 31,
  start: DateTime(2026, 6, 15),
  end: DateTime(2026, 11, 30),
);

Payment _pay(String id, String invoiceId, Santim amt, {String? reverses}) => Payment(
      id: id,
      unitId: '3-02',
      accountId: 'current',
      allocations: {invoiceId: amt},
      amount: amt,
      method: PaymentMethod.bank,
      receivedOn: DateTime(2026, 12, 3),
      recordedBy: 'm',
      recordedByName: 'Meron',
      recordedAt: DateTime(2026, 12, 3),
      reversesPaymentId: reverses,
    );

void main() {
  final units = {_office.id: _office, _flat.id: _flat};

  group('invoicesForMonth', () {
    test('commercial rent carries 15% VAT, residential does not', () {
      final out = invoicesForMonth(
        year: 2026,
        month: 11,
        building: _building,
        leases: [_officeLease, _flatLease],
        unitsById: units,
        existingInvoiceIds: const {},
        issuedAt: DateTime(2026, 11, 1),
      );
      expect(out, hasLength(2));
      final office = out.firstWhere((i) => i.unitId == '3-02');
      final flat = out.firstWhere((i) => i.unitId == '8-01');
      expect(office.vat, Money.birr(12450));
      expect(office.total, Money.birr(95450));
      expect(flat.vat, 0);
    });

    test('due day 31 becomes the last day of a 30-day month', () {
      final out = invoicesForMonth(
        year: 2026,
        month: 11,
        building: _building,
        leases: [_flatLease],
        unitsById: units,
        existingInvoiceIds: const {},
        issuedAt: DateTime(2026, 11, 1),
      );
      expect(out.single.dueDate, DateTime(2026, 11, 30));
    });

    test('skips leases outside the month and invoices that already exist', () {
      final out = invoicesForMonth(
        year: 2026,
        month: 12,
        building: _building,
        leases: [_officeLease, _flatLease],
        unitsById: units,
        existingInvoiceIds: {Invoice.idFor('L1', 2026, 12)},
        issuedAt: DateTime(2026, 12, 1),
      );
      expect(out, isEmpty); // L1 already invoiced, L2 ended in November
    });

    test('no VAT when the owner is not VAT-registered', () {
      const b = Building(
        id: 'b',
        name: 'x',
        city: 'x',
        floorCount: 1,
        ownership: OwnershipType.unset,
        coOwners: [],
        vatRegistered: false,
        approvalThreshold: 0,
        createdBy: 'u',
      );
      final out = invoicesForMonth(
        year: 2026,
        month: 12,
        building: b,
        leases: [_officeLease],
        unitsById: units,
        existingInvoiceIds: const {},
        issuedAt: DateTime(2026, 12, 1),
      );
      expect(out.single.vat, 0);
    });
  });

  group('status and balances', () {
    final inv = invoicesForMonth(
      year: 2026,
      month: 12,
      building: _building,
      leases: [_officeLease],
      unitsById: units,
      existingInvoiceIds: const {},
      issuedAt: DateTime(2026, 12, 1),
    ).single;

    test('due on the due date, overdue the day after', () {
      expect(statusOf(inv, 0, DateTime(2026, 12, 1, 23, 59)), InvoiceStatus.due);
      expect(statusOf(inv, 0, DateTime(2026, 12, 2)), InvoiceStatus.overdue);
      expect(daysLate(inv, DateTime(2026, 12, 9)), 8);
    });

    test('a reversal puts the balance back', () {
      final payments = [
        _pay('p1', inv.id, inv.total),
        _pay('p2', inv.id, -inv.total, reverses: 'p1'),
      ];
      final views = viewInvoices([inv], payments, DateTime(2026, 12, 1));
      expect(views.single.paid, 0);
      expect(views.single.balance, inv.total);
      expect(reversedPaymentIds(payments), {'p1'});
    });

    test('month summary', () {
      final views = viewInvoices([inv], [_pay('p1', inv.id, Money.birr(50000))], DateTime(2026, 12, 3));
      final s = summarizeMonth(year: 2026, month: 12, invoices: views, expenses: [
        Expense(
          id: 'e1',
          title: 'Diesel',
          category: ExpenseCategory.fuel,
          accountId: 'current',
          amount: Money.birr(18500),
          spentOn: DateTime(2026, 12, 2),
          status: ExpenseStatus.approved,
          createdBy: 'm',
          createdByName: 'Meron',
          createdAt: DateTime(2026, 12, 2),
        ),
        Expense(
          id: 'e2',
          title: 'Pump',
          category: ExpenseCategory.repairs,
          accountId: 'current',
          amount: Money.birr(46000),
          spentOn: DateTime(2026, 12, 2),
          status: ExpenseStatus.pending,
          createdBy: 'm',
          createdByName: 'Meron',
          createdAt: DateTime(2026, 12, 2),
        ),
      ]);
      expect(s.expected, Money.birr(95450));
      expect(s.collected, Money.birr(50000));
      expect(s.outstanding, Money.birr(45450));
      expect(s.expenses, Money.birr(18500)); // pending does not count
      expect(s.pendingExpenseCount, 1);
      expect(s.overdueCount, 1);
      expect(s.net, Money.birr(31500));
    });
  });

  group('allocateOldestFirst', () {
    final nov = invoicesForMonth(
      year: 2026, month: 11, building: _building, leases: [_officeLease],
      unitsById: units, existingInvoiceIds: const {}, issuedAt: DateTime(2026, 11, 1),
    ).single;
    final dec = invoicesForMonth(
      year: 2026, month: 12, building: _building, leases: [_officeLease],
      unitsById: units, existingInvoiceIds: const {}, issuedAt: DateTime(2026, 12, 1),
    ).single;
    final views = viewInvoices([dec, nov], const [], DateTime(2026, 12, 10));

    test('covers the oldest month first, then part of the next', () {
      final a = allocateOldestFirst(views, Money.birr(120000));
      expect(a[nov.id], Money.birr(95450));
      expect(a[dec.id], Money.birr(24550));
      expect(a.values.reduce((x, y) => x + y), Money.birr(120000));
    });

    test('refuses more than is owed', () {
      expect(() => allocateOldestFirst(views, Money.birr(200000)), throwsArgumentError);
    });
  });
}
