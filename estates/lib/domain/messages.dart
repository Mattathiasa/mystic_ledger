import '../models/money.dart';
import '../models/payment.dart';
import 'ledger_math.dart';

enum MessageLanguage { english, amharic }

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _item(InvoiceView v) => v.invoice.isDaily
    ? '${v.invoice.days} day${v.invoice.days == 1 ? '' : 's'} from '
        '${v.invoice.from!.day} ${_months[v.invoice.from!.month - 1]} ${v.invoice.from!.year}'
    : v.invoice.isOpening
        ? 'earlier balance' : '${_months[v.invoice.month - 1]} ${v.invoice.year} rent';

/// Polite reminder for everything [owing] on one unit.
String reminderText({
  required String buildingName,
  required String tenantName,
  required String unitLabel,
  required List<InvoiceView> owing,
  required MessageLanguage language,
}) {
  final total = owing.fold<int>(0, (s, v) => s + v.balance);
  final amount = Money.format(total);
  switch (language) {
    case MessageLanguage.amharic:
      return 'ሰላም $tenantName፣ ለ$buildingName ክፍል $unitLabel ያልተከፈለ ኪራይ $amount ብር አለ። '
          'እባክዎ በቅርቡ ይክፈሉ። ከከፈሉ ይህን መልዕክት ይተዉት። እናመሰግናለን።';
    case MessageLanguage.english:
      final items = owing.map((v) => '${_item(v)} ${Money.format(v.balance)}').join(', ');
      return 'Hello $tenantName, a reminder from $buildingName: unit $unitLabel has ETB $amount unpaid '
          '($items). Please pay at your earliest convenience. If you have already paid, please ignore this. Thank you.';
  }
}

/// Receipt for one payment, safe to send to the tenant.
String receiptText({
  required String buildingName,
  required String tenantName,
  required String unitLabel,
  required Payment payment,
  required Map<String, String> coveredLabels,
  required Map<String, String> invoiceNumbers,
}) {
  final d = payment.receivedOn;
  final date = '${d.day} ${_months[d.month - 1]} ${d.year}';
  final lines = [
    'RECEIPT — $buildingName',
    'Unit $unitLabel · $tenantName',
    'Received ETB ${Money.exact(payment.amount)} on $date by ${payment.method.label}'
        '${payment.reference.isEmpty ? '' : ' (ref ${payment.reference})'}',
    for (final e in payment.allocations.entries)
      '• ${coveredLabels[e.key] ?? invoiceNumbers[e.key] ?? e.key}: ${Money.exact(e.value)}',
    'Receipt no. ${payment.id.toUpperCase()} · recorded by ${payment.recordedByName}',
    'ክፍያዎን ተቀብለናል። እናመሰግናለን።',
  ];
  return lines.join('\n');
}

/// Ethiopian numbers as people type them (09…, 9…, +2519…, 2519…) to the
/// international form without "+", which wa.me and sms: both accept.
String? normalizeEthiopianPhone(String raw) {
  final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (RegExp(r'^2519\d{8}$').hasMatch(digits) || RegExp(r'^2517\d{8}$').hasMatch(digits)) return digits;
  if (RegExp(r'^0[79]\d{8}$').hasMatch(digits)) return '251${digits.substring(1)}';
  if (RegExp(r'^[79]\d{8}$').hasMatch(digits)) return '251$digits';
  return null;
}
