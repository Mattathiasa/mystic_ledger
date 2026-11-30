import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/domain/sms_payment.dart';
import 'package:mystic_ledger_estates/models/money.dart';
import 'package:mystic_ledger_estates/models/payment.dart';

void main() {
  const tenants = {
    'u302': 'Selam Trading PLC',
    'u804': 'Hanna Tesfaye',
    'u501': 'Dawit Alemu',
  };

  test('a CBE credit alert fills amount, reference and the tenant', () {
    const sms = 'Dear Customer your Account 1****0486 has been credited by HANNA TESFAYE with ETB 22,000.00. '
        'Your Current Balance is ETB 121878.45. Ref FT26334ABCDE. Thank you for Banking with CBE!';
    final p = readPaymentSms(sms, tenants);
    expect(p.amount, Money.birr(22000));
    expect(p.method, PaymentMethod.bank);
    expect(p.reference, 'FT26334ABCDE');
    expect(p.unitId, 'u804');
    expect(p.incoming, isTrue);
  });

  test('an outgoing transfer is flagged', () {
    const sms = 'Dear Customer your Account 1****0486 has been debited with ETB 500.00. '
        'Your Current Balance is ETB 1000.00. Thank you for Banking with CBE!';
    expect(readPaymentSms(sms, tenants).incoming, isFalse);
  });

  group('matchTenant', () {
    test('matches on shared name words, ignoring case and "PLC"', () {
      expect(matchTenant('SELAM TRADING', tenants), 'u302');
      expect(matchTenant('dawit alemu kebede', tenants), 'u501');
    });

    test('no match or a tie gives null', () {
      expect(matchTenant('Abebe Bikila', tenants), isNull);
      expect(matchTenant('Hanna Alemu', tenants), isNull); // one word each for two tenants
      expect(matchTenant(null, tenants), isNull);
    });
  });
}
