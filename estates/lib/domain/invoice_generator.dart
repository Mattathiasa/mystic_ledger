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

  /// Every invoice already raised. Only daily rentals read it: which of
  /// their days are still to be charged depends on the days already charged.
  List<Invoice> issued = const [],
}) {
  final out = <Invoice>[];
  final sorted = [...leases]..sort((a, b) {
      final ua = unitsById[a.unitId], ub = unitsById[b.unitId];
      return (ua?.label ?? a.unitId).compareTo(ub?.label ?? b.unitId);
    });
  for (final lease in sorted) {
    if (lease.isDaily) {
      final unit = unitsById[lease.unitId];
      if (unit == null) continue;
      for (final (from, to) in _unbilledDays(lease, year, month, building, issued)) {
        final id = Invoice.dailyIdFor(lease.id, from, to);
        // Exactly these days were invoiced and then voided: that was a
        // decision, so they are not quietly raised again.
        if (existingInvoiceIds.contains(id)) continue;
        final days = daysBetween(from, to) + 1;
        final rent = lease.rent * days;
        final first = DateTime(year, month, 1);
        out.add(Invoice(
          id: id,
          number: 'INV-${id.substring(id.length - 17, id.length - 9)}-${days}D-${unit.label}',
          leaseId: lease.id,
          unitId: unit.id,
          unitLabel: unit.label,
          tenantName: lease.tenantName,
          year: year,
          month: month,
          rent: rent,
          vat: rentWithVat(rent: rent, unit: unit, building: building, rules: rules).vat,
          dueDate: from.isBefore(first) ? first : from,
          issuedAt: issuedAt,
          kind: InvoiceKind.daily,
          from: from,
          to: to,
        ));
      }
      continue;
    }
    if (!lease.coversMonth(year, month)) continue;
    final id = Invoice.idFor(lease.id, year, month);
    if (existingInvoiceIds.contains(id)) continue;
    final unit = unitsById[lease.unitId];
    if (unit == null) continue;

    final priced = rentWithVat(
      rent: lease.rent,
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
      rent: lease.rent,
      vat: priced.vat,
      dueDate: lease.dueDateFor(year, month),
      issuedAt: issuedAt,
    ));
  }
  return out;
}

/// The runs of days a daily rental still owes an invoice for, up to the end
/// of [month].
///
/// It starts from the first day of the stay, not of the month, so a stay
/// typed in after the month turned is still charged in full — but never from
/// before the building's go-live date, because that is an opening balance.
List<(DateTime, DateTime)> _unbilledDays(
    Lease lease, int year, int month, Building building, List<Invoice> issued) {
  final goLive = building.goLiveDate;
  var day = dateOnly(lease.start);
  if (goLive != null && dateOnly(goLive).isAfter(day)) day = dateOnly(goLive);
  var last = DateTime(year, month, daysInMonth(year, month));
  final end = lease.end;
  if (end != null && dateOnly(end).isBefore(last)) last = dateOnly(end);

  final billed = [
    for (final i in issued)
      if (i.leaseId == lease.id && i.isDaily && !i.voided) (dateOnly(i.from!), dateOnly(i.to!)),
  ];
  final out = <(DateTime, DateTime)>[];
  DateTime? runFrom, runTo;
  for (; !day.isAfter(last); day = DateTime(day.year, day.month, day.day + 1)) {
    final d = day;
    if (billed.any((b) => !d.isBefore(b.$1) && !d.isAfter(b.$2))) {
      if (runFrom != null) out.add((runFrom, runTo!));
      runFrom = null;
    } else {
      runFrom ??= d;
      runTo = d;
    }
  }
  if (runFrom != null) out.add((runFrom, runTo!));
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
