import '../models/money.dart';
import '../models/payment.dart';
import '../services/bank_sms_parser.dart';

/// What a pasted bank alert says about a rent payment.
class SmsPayment {
  const SmsPayment({
    required this.bank,
    required this.amount,
    required this.method,
    this.reference,
    this.payer,
    this.unitId,
    required this.incoming,
  });

  final CapturedBank? bank;
  final Santim? amount;
  final PaymentMethod method;
  final String? reference;
  final String? payer;

  /// The unit whose tenant best matches [payer], when one clearly does.
  final String? unitId;

  /// False when the alert looks like money going OUT — probably the wrong SMS.
  final bool incoming;
}

/// Reads a pasted CBE / Telebirr / Awash alert and guesses which tenant paid.
///
/// [tenants] maps unitId → tenant name for units that currently owe.
SmsPayment readPaymentSms(String body, Map<String, String> tenants) {
  final bank = detectBank(sender: '', body: body);
  final parsed = parseSms(bank ?? CapturedBank.cbe, body);
  final amount = parsed.amount == null || parsed.amount! <= 0 ? null : Money.birr(parsed.amount!);
  return SmsPayment(
    bank: bank,
    amount: amount,
    method: bank == CapturedBank.telebirr ? PaymentMethod.telebirr : PaymentMethod.bank,
    reference: parsed.reference,
    payer: parsed.counterparty,
    unitId: matchTenant(parsed.counterparty, tenants),
    incoming: parsed.direction != CapturedDirection.expense,
  );
}

Set<String> _tokens(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-zሀ-፿\s]'), ' ')
    .split(RegExp(r'\s+'))
    .where((t) => t.length >= 3 && !const {'plc', 'the', 'and', 'share', 'company', 'trading'}.contains(t))
    .toSet();

/// The unit whose tenant shares the most name words with [payer], or null
/// when nobody matches or two tenants tie (a guess there would be worse than
/// asking).
String? matchTenant(String? payer, Map<String, String> tenants) {
  if (payer == null || payer.trim().isEmpty) return null;
  final want = _tokens(payer);
  if (want.isEmpty) return null;
  String? best;
  var bestScore = 0;
  var tie = false;
  tenants.forEach((unitId, name) {
    final score = _tokens(name).intersection(want).length;
    if (score > bestScore) {
      best = unitId;
      bestScore = score;
      tie = false;
    } else if (score == bestScore && score > 0) {
      tie = true;
    }
  });
  return tie ? null : best;
}
