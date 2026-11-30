import '../models/money.dart';

/// Moving an existing building in: paste the tenant list from Excel / Google
/// Sheets (saved or copied as CSV) instead of typing 50 leases.
///
/// Header row required. Columns, any order, case-insensitive:
///   unit, tenant, rent            (required)
///   phone, due_day, start, deposit, opening_balance   (optional)
/// `start` is YYYY-MM-DD. Amounts may use thousands commas inside quotes.
const tenantCsvTemplate = 'unit,tenant,phone,rent,due_day,start,deposit,opening_balance\n'
    '3-02,Selam Trading PLC,0911000000,83000,1,2026-01-01,166000,95450\n'
    '8-04,Hanna Tesfaye,0922000000,22000,5,2025-07-01,44000,0\n';

class ImportRow {
  const ImportRow({
    required this.line,
    required this.unitLabel,
    required this.tenantName,
    this.phone = '',
    required this.rent,
    required this.dueDay,
    required this.start,
    this.deposit = 0,
    this.openingBalance = 0,
  });

  final int line;
  final String unitLabel;
  final String tenantName;
  final String phone;
  final Santim rent;
  final int dueDay;
  final DateTime start;
  final Santim deposit;
  final Santim openingBalance;
}

class ImportParse {
  const ImportParse(this.rows, this.errors);
  final List<ImportRow> rows;

  /// "Line 4: rent is not a number" — shown to the user, nothing imported
  /// from those lines.
  final List<String> errors;
}

/// Splits one CSV line, honouring "quoted, fields" and "" escapes.
List<String> splitCsvLine(String line) {
  final out = <String>[];
  final cur = StringBuffer();
  var quoted = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < line.length && line[i + 1] == '"') {
          cur.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cur.write(ch);
      }
    } else if (ch == '"') {
      quoted = true;
    } else if (ch == ',' || ch == '\t' || ch == ';') {
      // Comma for CSV, tab for a paste from a spreadsheet, semicolon for
      // European-locale Excel exports.
      out.add(cur.toString().trim());
      cur.clear();
    } else {
      cur.write(ch);
    }
  }
  out.add(cur.toString().trim());
  return out;
}

Santim? _amount(String text, {bool allowZero = false}) {
  final t = text.replaceAll(',', '').trim();
  if (t.isEmpty || t == '0') return allowZero ? 0 : null;
  return Money.parse(t);
}

ImportParse parseTenantCsv(String text, {required DateTime today}) {
  final lines = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
  final rows = <ImportRow>[];
  final errors = <String>[];

  final headerAt = lines.indexWhere((l) => l.trim().isNotEmpty);
  if (headerAt < 0) return const ImportParse([], ['Nothing to import — paste the tenant list first.']);
  final header = splitCsvLine(lines[headerAt]).map((h) => h.toLowerCase().replaceAll(' ', '_')).toList();
  int col(String name) => header.indexOf(name);
  for (final required in ['unit', 'tenant', 'rent']) {
    if (col(required) < 0) {
      return ImportParse(const [], ['The first line must name the columns; "$required" is missing.']);
    }
  }

  final seenUnits = <String, int>{};
  for (var i = headerAt + 1; i < lines.length; i++) {
    final raw = lines[i];
    if (raw.trim().isEmpty) continue;
    final lineNo = i + 1;
    final cells = splitCsvLine(raw);
    String cell(String name) {
      final c = col(name);
      return c >= 0 && c < cells.length ? cells[c] : '';
    }

    final unit = cell('unit').toUpperCase();
    final tenant = cell('tenant');
    final rent = _amount(cell('rent'));
    final dueText = cell('due_day');
    final due = dueText.isEmpty ? 1 : int.tryParse(dueText);
    final startText = cell('start');
    final start = startText.isEmpty ? DateTime(today.year, today.month, 1) : DateTime.tryParse(startText);
    final deposit = _amount(cell('deposit'), allowZero: true);
    final opening = _amount(cell('opening_balance'), allowZero: true);

    final problems = <String>[
      if (unit.isEmpty) 'unit is empty',
      if (tenant.isEmpty) 'tenant is empty',
      if (rent == null) 'rent "${cell('rent')}" is not an amount',
      if (due == null || due < 1 || due > 31) 'due_day must be 1–31',
      if (start == null) 'start "$startText" is not a date like 2026-01-31',
      if (deposit == null) 'deposit is not an amount',
      if (opening == null) 'opening_balance is not an amount',
      if (seenUnits.containsKey(unit)) 'unit $unit already appears on line ${seenUnits[unit]}',
    ];
    if (problems.isNotEmpty) {
      errors.add('Line $lineNo: ${problems.join('; ')}');
      continue;
    }
    seenUnits[unit] = lineNo;
    rows.add(ImportRow(
      line: lineNo,
      unitLabel: unit,
      tenantName: tenant,
      phone: cell('phone'),
      rent: rent!,
      dueDay: due!,
      start: start!,
      deposit: deposit!,
      openingBalance: opening!,
    ));
  }
  if (rows.isEmpty && errors.isEmpty) errors.add('The header is there but no tenant lines follow it.');
  return ImportParse(rows, errors);
}
