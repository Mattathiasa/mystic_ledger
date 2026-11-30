import 'package:intl/intl.dart';

/// Every amount in Estates is a whole number of santim (1 birr = 100 santim).
///
/// A shared ledger that shareholders audit has to add up exactly. Doubles do
/// not (0.1 + 0.2 != 0.3), so no domain code uses `double` for money; only
/// display code divides by 100.
typedef Santim = int;

/// Tax and VAT rates are basis points: 15% = 1500, 30% = 3000.
typedef BasisPoints = int;

class Money {
  Money._();

  static final NumberFormat _whole = NumberFormat('#,##0', 'en_US');
  static final NumberFormat _cents = NumberFormat('#,##0.00', 'en_US');

  /// Birr → santim. Only use at the edges (seed data, parsing user input).
  static Santim birr(num amount) => (amount * 100).round();

  /// Parses user input such as "95,450" or "95450.50". Returns null when the
  /// text is not a positive amount.
  static Santim? parse(String text) {
    final cleaned = text.replaceAll(',', '').replaceAll(' ', '').trim();
    if (cleaned.isEmpty) return null;
    final value = num.tryParse(cleaned);
    if (value == null || value <= 0) return null;
    return birr(value);
  }

  /// "95,450" — whole birr, the way the designs show figures.
  static String format(Santim s) => _whole.format(s / 100);

  /// "95,450.00" — for receipts and exports, where santim matter.
  static String exact(Santim s) => _cents.format(s / 100);

  /// "+60,000" / "−18,500" (true minus sign, not a hyphen).
  static String signed(Santim s) => '${s < 0 ? '−' : '+'}${format(s.abs())}';

  /// [amount] × [rate], rounded half-up to the santim.
  static Santim percentOf(Santim amount, BasisPoints rate) =>
      (amount * rate + (amount >= 0 ? 5000 : -5000)) ~/ 10000;

  /// The VAT portion of a VAT-inclusive [gross] amount, e.g. a supplier
  /// receipt of 115 at 15% contains 15 of VAT.
  static Santim vatInsideGross(Santim gross, BasisPoints rate) =>
      (gross * rate + (10000 + rate) ~/ 2) ~/ (10000 + rate);
}
