import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../domain/tenant_import.dart';
import '../models/money.dart';
import '../state/estates_state.dart';
import '../theme/estates_theme.dart';
import '../theme/motion.dart';
import '../widgets/grimoire_widgets.dart';

/// Paste the tenant list from a spreadsheet, check it, import it.
Future<void> showTenantImport(BuildContext context) => Navigator.of(context).push(
      GrimoireRoute<void>(
        fullscreenDialog: true,
        builder: (_) => ChangeNotifierProvider.value(
          value: context.read<EstatesState>(),
          child: const _TenantImportScreen(),
        ),
      ),
    );

class _TenantImportScreen extends StatefulWidget {
  const _TenantImportScreen();

  @override
  State<_TenantImportScreen> createState() => _TenantImportScreenState();
}

class _TenantImportScreenState extends State<_TenantImportScreen> {
  final _text = TextEditingController();
  ImportParse? _parse;
  List<ImportCheck> _checks = const [];
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _check(EstatesState s) {
    final parse = parseTenantCsv(_text.text, today: s.today);
    setState(() {
      _parse = parse;
      _checks = s.checkImport(parse);
      _error = null;
    });
  }

  Future<void> _import(EstatesState s) async {
    final ready = _checks.where((c) => c.ok).length;
    final ok = await showGrimoireDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Import $ready rentals?'),
        content: const T('Each becomes a rental in the ledger, with its opening balance if one was given. '
            'Lines with problems are skipped.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const T('IMPORT')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final n = await s.applyImport(_checks);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(SnackBar(content: Text('Imported $n rentals')));
    } catch (e) {
      setState(() {
        _busy = false;
        _error = e is ArgumentError ? '${e.message}' : '$e';
        _checks = s.checkImport(_parse!); // rows already imported now show as leased
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EstatesState>();
    final parse = _parse;
    final ready = _checks.where((c) => c.ok).length;

    return Scaffold(
      appBar: AppBar(title: T('Import Tenants', style: Grimoire.display(22))),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Observation('Copy the tenant table from Excel or Google Sheets (with its header row) and paste it below. '
              'Columns: unit, tenant, rent — and optionally phone, due_day, start, end, deposit, '
              'opening_balance, withholds.'),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () {
                Clipboard.setData(const ClipboardData(text: tenantCsvTemplate));
                showResult(context, 'Template copied — paste it into a spreadsheet to fill in');
              },
              icon: const Icon(Icons.copy, size: 18),
              label: const T('COPY A TEMPLATE'),
            ),
          ),
          TextField(
            controller: _text,
            minLines: 8,
            maxLines: 16,
            style: Grimoire.figure(13, weight: FontWeight.w500),
            decoration: InputDecoration(labelText: tr('PASTE HERE'), alignLabelWithHint: true),
          ),
          const SizedBox(height: 12),
          Row(children: [
            OutlinedButton(onPressed: () => _check(s), child: const T('CHECK')),
            const SizedBox(width: 10),
            FilledButton(
              onPressed: _busy || ready == 0 || !s.can('leases-import') ? null : () => _import(s),
              child: Text(_busy ? 'IMPORTING…' : 'IMPORT $ready'),
            ),
          ]),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: const TextStyle(color: Grimoire.oxblood, fontWeight: FontWeight.w600)),
          ],
          if (parse != null) ...[
            const SizedBox(height: 20),
            for (final e in parse.errors)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(e, style: const TextStyle(color: Grimoire.oxblood)),
              ),
            for (final c in _checks) ...[
              LedgerRow(
                color: c.ok ? Grimoire.slipLow : Grimoire.oxbloodWash,
                child: Row(children: [
                  SizedBox(width: 56, child: Text(c.row.unitLabel, style: Grimoire.label(size: 12, color: Grimoire.gold))),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c.row.tenantName, style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(
                        c.problem ??
                            'Rent ${Money.format(c.row.rent)} · due day ${c.row.dueDay} · from ${shortDate(c.row.start)} ${c.row.start.year}'
                                '${c.row.end == null ? '' : ' · to ${shortDate(c.row.end!)} ${c.row.end!.year}'}'
                                '${c.row.openingBalance > 0 ? ' · owes ${Money.format(c.row.openingBalance)}' : ''}'
                                '${c.row.tenantWithholds ? ' · withholds' : ''}',
                        style: TextStyle(fontSize: 12, color: c.ok ? Grimoire.inkSoft : Grimoire.oxblood),
                      ),
                    ]),
                  ),
                  Stamp(
                    c.ok ? 'Ready' : 'Skip',
                    background: c.ok ? Grimoire.forestWash : Grimoire.slipHighest,
                    foreground: c.ok ? Grimoire.onForestWash : Grimoire.inkSoft,
                  ),
                ]),
              ),
              const SizedBox(height: 6),
            ],
          ],
        ],
      ),
    );
  }
}
