import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/account.dart';
import '../theme/estates_theme.dart';

/// Chooses which of the building's accounts money moved through.
///
/// Used when recording a payment, adding an expense, moving money and
/// checking against the bank, so the wording is identical everywhere. The
/// type is translated; the bank name is data and is not.
class AccountPicker extends StatelessWidget {
  const AccountPicker({
    super.key,
    required this.accounts,
    required this.value,
    required this.onChanged,
    this.label = 'ACCOUNT',
    this.enabled = true,
    this.exclude,
  });

  final List<Account> accounts;

  /// The chosen account id, or null when nothing is chosen yet.
  final String? value;
  final ValueChanged<String> onChanged;
  final String label;
  final bool enabled;

  /// An account to leave out — the other side of a transfer.
  final String? exclude;

  @override
  Widget build(BuildContext context) {
    final choices = accounts.where((a) => a.id != exclude).toList();
    if (choices.isEmpty) {
      return Text(
        tr('No accounts yet. An owner adds them in Admin.'),
        style: Grimoire.figure(12, color: Grimoire.oxblood),
      );
    }
    // Keep the shown value in the list, or the dropdown would assert.
    final current = choices.any((a) => a.id == value) ? value : null;
    return DropdownButtonFormField<String>(
      initialValue: current,
      decoration: InputDecoration(labelText: tr(label)),
      style: Grimoire.figure(14),
      isExpanded: true,
      items: [
        for (final a in choices)
          DropdownMenuItem(
            value: a.id,
            child: Text(
              [tr(a.type.label), if (a.subtitle.isNotEmpty) a.subtitle].join(' · '),
              overflow: TextOverflow.ellipsis,
              style: Grimoire.figure(14),
            ),
          ),
      ],
      onChanged: enabled ? (v) => v == null ? null : onChanged(v) : null,
    );
  }
}
