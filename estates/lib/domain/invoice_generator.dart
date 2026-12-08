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

    final priced = rentWithVat(
      rent: lease.monthlyRent,
      unit: unit,
      building: building,
      rules: rules,
    );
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
      vat: priced.vat,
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

/// What a rent costs a tenant: the rent itself, the VAT on it, and the two
/// together.
///
/// One rule, in one place. An invoice is raised from it, and so is every
/// screen that quotes a rent — before this they each decided for themselves
/// whether to mention VAT, and the Floors & Units card said "+ VAT" without
/// ever saying how much.
class RentWithVat {
  const RentWithVat({required this.rent, required this.vat});

  final Santim rent;

  /// Zero when the building is not VAT-registered, or the unit is exempt.
  final Santim vat;

  Santim get total => rent + vat;

  /// Whether to show a VAT line at all. A unit that charges none should show
  /// nothing, not a zero — a zero reads as a mistake.
  bool get charged => vat > 0;
}

RentWithVat rentWithVat({
  required Santim rent,
  required Unit? unit,
  required Building? building,
  required TaxRules rules,
}) {
  final charges = (building?.vatRegistered ?? false) && (unit?.chargesVat ?? false);
  return RentWithVat(
    rent: rent,
    vat: charges ? Money.percentOf(rent, rules.vatRate) : 0,
  );
}
