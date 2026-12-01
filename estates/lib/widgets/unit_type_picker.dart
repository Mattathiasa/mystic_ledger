import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/unit.dart';
import '../theme/estates_theme.dart';

/// Picks what a unit is: office, apartment, penthouse, terrace, parking or
/// storage. Six options is too many for a segmented row, so it is a dropdown.
///
/// The same control is used in the setup wizard, when adding a single unit and
/// when editing one, so the wording stays identical everywhere.
class UnitTypePicker extends StatelessWidget {
  const UnitTypePicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.label = 'WHAT IS THIS UNIT',
    this.enabled = true,
  });

  final UnitType value;
  final ValueChanged<UnitType> onChanged;
  final String label;
  final bool enabled;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<UnitType>(
        initialValue: value,
        decoration: InputDecoration(labelText: tr(label)),
        style: Grimoire.figure(14),
        items: [
          for (final t in UnitType.values)
            DropdownMenuItem(
              value: t,
              child: Text(
                '${tr(t.label)}${t.chargesVatByDefault ? ' · ${tr('VAT')}' : ''}',
                style: Grimoire.figure(14),
              ),
            ),
        ],
        onChanged: enabled ? (v) => v == null ? null : onChanged(v) : null,
      );
}
