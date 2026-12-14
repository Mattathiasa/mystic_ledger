import 'package:flutter/material.dart';

import '../domain/dates.dart';
import '../domain/ethiopian_calendar.dart';
import '../l10n/l10n.dart';
import '../models/firestore_codec.dart';
import '../theme/estates_theme.dart';
import 'grimoire_widgets.dart';

/// A date, picked in whichever calendar the person thinks in.
///
/// Leases are signed on Ethiopian dates and bank statements arrive on
/// Gregorian ones, so both have to be first-class. The value stored is always
/// a plain [DateTime] — one truth in the ledger — and the Ethiopian side is a
/// rendering of it, converted by `EthiopianDate`, which is tested both ways.
class EthiopianDateField extends StatelessWidget {
  const EthiopianDateField({
    super.key,
    required this.label,
    required this.day,
    required this.onPick,
    this.hint,
    this.onClear,
    this.firstYear = 2015,
  });

  final String label;
  final DateTime? day;

  /// Shown when nothing is set yet — "Still employed", "No end date".
  final String? hint;
  final ValueChanged<DateTime> onPick;
  final VoidCallback? onClear;
  final int firstYear;

  @override
  Widget build(BuildContext context) {
    final d = day;
    return Row(children: [
      SizedBox(width: 92, child: Text(tr(label), style: Grimoire.label(size: 9))),
      Expanded(
        child: OutlinedButton(
          onPressed: () async {
            final picked = await pickDate(context, initial: d, firstYear: firstYear);
            if (picked != null) onPick(picked);
          },
          child: Text(
            d == null ? tr(hint ?? 'Pick a date') : bothCalendars(d),
            style: Grimoire.figure(12, weight: FontWeight.w600),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
      if (onClear != null)
        IconButton(
          tooltip: tr('Remove'),
          icon: const Icon(Icons.close, size: 18),
          onPressed: onClear,
        ),
    ]);
  }
}

/// Opens the two-calendar picker and returns the chosen day, or null.
Future<DateTime?> pickDate(BuildContext context, {DateTime? initial, int firstYear = 2015}) =>
    showGrimoireDialog<DateTime>(
      context: context,
      builder: (_) => _TwoCalendars(initial: initial ?? DateTime.now(), firstYear: firstYear),
    );

class _TwoCalendars extends StatefulWidget {
  const _TwoCalendars({required this.initial, required this.firstYear});
  final DateTime initial;
  final int firstYear;

  @override
  State<_TwoCalendars> createState() => _TwoCalendarsState();
}

class _TwoCalendarsState extends State<_TwoCalendars> {
  late EthiopianDate _ec = EthiopianDate.fromGregorian(dateOnly(widget.initial));

  /// Pagume is five days long, six in a leap year. Rather than encode the
  /// leap rule twice, ask the converter: if Pagume 6 round-trips, it exists.
  int get _daysInMonth {
    if (_ec.month < 13) return 30;
    final sixth = EthiopianDate(_ec.year, 13, 6);
    return EthiopianDate.fromGregorian(sixth.toGregorian()) == sixth ? 6 : 5;
  }

  void _set({int? year, int? month, int? day}) {
    final m = month ?? _ec.month;
    final y = year ?? _ec.year;
    var d = day ?? _ec.day;
    setState(() {
      _ec = EthiopianDate(y, m, 1);
      // Clamp after the month changes: Hidar 30 exists, Pagume 30 does not.
      final max = _daysInMonth;
      if (d > max) d = max;
      _ec = EthiopianDate(y, m, d);
    });
  }

  @override
  Widget build(BuildContext context) {
    final gregorian = _ec.toGregorian();
    final thisYear = EthiopianDate.fromGregorian(DateTime.now()).year;

    return AlertDialog(
      backgroundColor: Grimoire.parchment,
      title: Text(tr('Pick a date'), style: Grimoire.display(20)),
      content: SizedBox(
        width: 380,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              flex: 3,
              child: DropdownButtonFormField<int>(
                initialValue: _ec.month,
                isExpanded: true,
                decoration: InputDecoration(labelText: tr('MONTH')),
                items: [
                  for (var m = 1; m <= 13; m++)
                    DropdownMenuItem(
                      value: m,
                      child: Text(
                        L10n.instance.isAmharic
                            ? EthiopianDate.monthsAm[m - 1]
                            : EthiopianDate.monthsEn[m - 1],
                        style: Grimoire.figure(14, weight: FontWeight.w600),
                      ),
                    ),
                ],
                onChanged: (v) => v == null ? null : _set(month: v),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<int>(
                initialValue: _ec.day,
                decoration: InputDecoration(labelText: tr('DAY')),
                items: [
                  for (var d = 1; d <= _daysInMonth; d++)
                    DropdownMenuItem(value: d, child: Text('$d', style: Grimoire.figure(14))),
                ],
                onChanged: (v) => v == null ? null : _set(day: v),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<int>(
                initialValue: _ec.year,
                decoration: InputDecoration(labelText: tr('YEAR')),
                items: [
                  for (var y = widget.firstYear; y <= thisYear + 10; y++)
                    DropdownMenuItem(value: y, child: Text('$y', style: Grimoire.figure(14))),
                ],
                onChanged: (v) => v == null ? null : _set(year: v),
              ),
            ),
          ]),
          const SizedBox(height: 14),
          // The Gregorian equivalent, always visible: picking Hamle 1 should
          // never be a leap of faith about which July day that is.
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Grimoire.goldWash,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(children: [
              const Icon(Icons.swap_horiz, size: 18, color: Grimoire.onGoldWash),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  bothCalendars(gregorian),
                  style: Grimoire.figure(13, color: Grimoire.onGoldWash, weight: FontWeight.w700),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.calendar_today, size: 16),
              label: Text(tr('USE THE GREGORIAN CALENDAR')),
              onPressed: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: gregorian,
                  firstDate: DateTime(widget.firstYear + 7),
                  lastDate: DateTime(DateTime.now().year + 10),
                );
                if (picked != null) {
                  setState(() => _ec = EthiopianDate.fromGregorian(dateOnly(picked)));
                }
              },
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
        FilledButton(
          onPressed: () => Navigator.pop(context, dateOnly(gregorian)),
          child: Text(tr('USE THIS DATE')),
        ),
      ],
    );
  }
}
