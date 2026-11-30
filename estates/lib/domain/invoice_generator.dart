import '../models/building.dart';
import '../models/invoice.dart';
import '../models/lease.dart';
import '../models/money.dart';
import '../models/unit.dart';
import 'tax_rules.dart';

/// Builds the rent invoices for one month from the active leases.
///
/// Pure function: no Firestore, no clock — so it is fully unit-testable.
/// Leases that already have an invoice for the month are skipped; together
/// with the deterministic invoice id this makes "issue December's invoices"
/// safe to press twice.
List<Invoice> invoicesForMonth({
  required int year,
  required int month,
  required Building building,
  required List<Lease> leases,
  required Map<String, Unit> unitsById,
  required Set<String> existingInvoiceIds,
  required DateTime issuedAt,
  TaxRules rules = TaxRules.ethiopia2025,
}) {
  final out = <Invoice>[];
  final sorted = [...leases]..sort((a, b) {
      final ua = unitsById[a.unitId], ub = unitsById[b.unitId];
      return (ua?.label ?? a.unitId).compareTo(ub?.label ?? b.unitId);
    });
  for (final lease in sorted) {
    if (!lease.coversMonth(year, month)) continue;
    final id = Invoice.idFor(lease.id, year, month);
    if (existingInvoiceIds.contains(id)) continue;
    final unit = unitsById[lease.unitId];
    if (unit == null) continue;

    final vat = building.vatRegistered && unit.chargesVat
        ? Money.percentOf(lease.monthlyRent, rules.vatRate)
        : 0;
    out.add(Invoice(
      id: id,
      number: 'INV-$year${month.toString().padLeft(2, '0')}-${unit.label}',
      leaseId: lease.id,
      unitId: unit.id,
      unitLabel: unit.label,
      tenantName: lease.tenantName,
      year: year,
      month: month,
      rent: lease.monthlyRent,
      vat: vat,
      dueDate: lease.dueDateFor(year, month),
      issuedAt: issuedAt,
    ));
  }
  return out;
}
