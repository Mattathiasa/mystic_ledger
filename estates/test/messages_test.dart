import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/domain/ledger_math.dart';
import 'package:mystic_ledger_estates/domain/messages.dart';
import 'package:mystic_ledger_estates/models/invoice.dart';
import 'package:mystic_ledger_estates/models/money.dart';
import 'package:mystic_ledger_estates/models/payment.dart';

Invoice _inv(String id, int month, Santim total, {InvoiceKind kind = InvoiceKind.rent}) => Invoice(
      id: id,
      number: 'INV-$id',
      leaseId: 'L',
      unitId: 'u',
      unitLabel: '3-02',
      tenantName: 'Selam Trading PLC',
      year: 2026,
      month: month,
      rent: total,
      vat: 0,
      dueDate: DateTime(2026, month, 1),
      issuedAt: DateTime(2026, month, 1),
      kind: kind,
    );

void main() {
  group('normalizeEthiopianPhone', () {
    test('accepts the ways people write numbers', () {
      expect(normalizeEthiopianPhone('0911 23 45 67'), '251911234567');
      expect(normalizeEthiopianPhone('+251-911-234567'), '251911234567');
      expect(normalizeEthiopianPhone('911234567'), '251911234567');
      expect(normalizeEthiopianPhone('0711234567'), '251711234567'); // Safaricom
    });

    test('rejects landlines and junk', () {
      expect(normalizeEthiopianPhone('0111234567'), isNull);
      expect(normalizeEthiopianPhone('12345'), isNull);
      expect(normalizeEthiopianPhone(''), isNull);
    });
  });

  test('reminder lists every unpaid item and the total', () {
    final owing = [
      InvoiceView(_inv('a', 11, Money.birr(95450), kind: InvoiceKind.opening), 0, Money.birr(95450), InvoiceStatus.overdue, 30),
      InvoiceView(_inv('b', 12, Money.birr(95450)), Money.birr(50000), Money.birr(45450), InvoiceStatus.overdue, 8),
    ];
    final en = reminderText(
      buildingName: 'Test Tower',
      tenantName: 'Selam Trading PLC',
      unitLabel: '3-02',
      owing: owing,
      language: MessageLanguage.english,
    );
    expect(en, contains('ETB 140,900 unpaid'));
    expect(en, contains('earlier balance 95,450'));
    expect(en, contains('Dec 2026 rent 45,450'));
    final am = reminderText(
      buildingName: 'Test Tower',
      tenantName: 'Selam Trading PLC',
      unitLabel: '3-02',
      owing: owing,
      language: MessageLanguage.amharic,
    );
    expect(am, contains('140,900 ብር'));
  });

  test('receipt shows the exact amount and what it covered', () {
    final p = Payment(
      id: 'abc123',
      unitId: 'u',
      accountId: 'current',
      allocations: {'a': Money.birr(95450), 'b': Money.birr(4550)},
      amount: Money.birr(100000),
      method: PaymentMethod.bank,
      reference: 'FT26334ABCDE',
      receivedOn: DateTime(2026, 12, 3),
      recordedBy: 'm',
      recordedByName: 'Meron T.',
      recordedAt: DateTime(2026, 12, 3),
    );
    final r = receiptText(
      buildingName: 'Test Tower',
      tenantName: 'Selam Trading PLC',
      unitLabel: '3-02',
      payment: p,
      coveredLabels: const {'a': 'Earlier balance', 'b': 'December 2026 rent'},
      invoiceNumbers: const {},
    );
    expect(r, contains('Received ETB 100,000.00 on 3 Dec 2026 by Bank transfer (ref FT26334ABCDE)'));
    expect(r, contains('• December 2026 rent: 4,550.00'));
    expect(r, contains('Receipt no. ABC123'));
  });
}
