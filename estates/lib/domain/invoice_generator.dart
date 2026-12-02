import '../models/building.dart';
import '../models/firestore_codec.dart';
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

/// The debt a tenant carried in when the building started using Estates.
///
/// No VAT is added: the amount is taken as the total already owed (any VAT
/// on those old months was charged on the old paperwork).
///
/// [owedOn] is the building's go-live date — the day the whole opening
/// position is true on. Dating these invoices on the day somebody happened
/// to type them would scatter the opening balances across the calendar and
/// land them in whichever month the import ran in.
Invoice openingBalanceInvoice({
  required Lease lease,
  required Unit unit,
  required Santim amount,
  required DateTime owedOn,
  DateTime? issuedAt,
}) {
  if (amount <= 0) throw ArgumentError('An opening balance must be more than zero.');
  final due = dateOnly(owedOn);
  return Invoice(
    id: Invoice.openingIdFor(lease.id),
    number: 'OPEN-${unit.label}',
    leaseId: lease.id,
    unitId: unit.id,
    unitLabel: unit.label,
    tenantName: lease.tenantName,
    year: due.year,
    month: due.month,
    rent: amount,
    vat: 0,
    dueDate: due,
    issuedAt: issuedAt ?? due,
    kind: InvoiceKind.opening,
  );
}
