import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../domain/ethiopian_calendar.dart';
import '../domain/invoice_generator.dart';
import '../domain/payroll.dart';
import '../domain/setup_progress.dart';
import '../domain/tenant_import.dart';
import '../domain/shares.dart';
import '../domain/tax_rules.dart';
import '../domain/unit_plan.dart';
import '../models/account.dart';
import '../models/building.dart';
import '../models/lease.dart';
import '../models/money.dart';
import '../models/opening_seal.dart';
import '../models/staff.dart';
import '../models/unit.dart';
import '../state/estates_state.dart';
import '../theme/estates_theme.dart';
import '../widgets/ethiopian_date_field.dart';
import '../widgets/grimoire_widgets.dart';
import '../widgets/responsive.dart';
import 'deadlines.dart';
import 'import_screen.dart';
import 'lease_form.dart';
import 'payroll_screen.dart';
import 'shell.dart';
import 'tax_screen.dart';

/// Every building setting in one place, in the order a real building is
/// moved in: the eight steps of the founding charter, with a strip across the
/// top saying where each one stands.
///
/// Owners edit; everyone else sees the same settings read-only, so
/// stakeholders know which rules the numbers follow.
class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  /// One key per step, so the strip can scroll to its section.
  final _anchors = {for (final id in SetupStepId.values) id: GlobalKey()};

  /// The whole ledger as JSON, on the clipboard. Spark has no storage and no
  /// export job, so a backup is something a person takes and keeps.
  Future<void> _copyBackup(BuildContext context, EstatesState s) async {
    final json = s.backup();
    final counts = s.backupCounts(json);
    await Clipboard.setData(ClipboardData(text: json));
    if (!context.mounted) return;
    showResult(
      context,
      'Copied ${(counts.characters / 1024).round()} KB of JSON — '
      '${counts.summary}. Paste it into a file and keep it somewhere safe.',
    );
  }

  void _goTo(SetupStepId id) {
    final ctx = _anchors[id]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 350), alignment: 0.05);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EstatesState>();
    final b = s.building;
    if (b == null) return const Center(child: CircularProgressIndicator());
    final canEdit = s.canManage;
    final steps = s.setupSteps;
    final done = stepsDone(steps);
    final wide = MediaQuery.sizeOf(context).width >= 700;

    return CustomScrollView(
      // The progress strip can jump straight to the last section from a cold
      // scroll at the top. Scrollable.ensureVisible needs the target already
      // mounted, and a sliver's default 250px cache extent only mounts what's
      // near the current scroll position — nowhere near enough for an anchor
      // eight sections down. A generous cache extent keeps every section
      // mounted regardless of scroll position, so every chip's jump works on
      // the first tap.
      scrollCacheExtent: const ScrollCacheExtent.pixels(10000),
      slivers: [
        SliverAppBar.large(
          pinned: true,
          backgroundColor: Grimoire.appBar,
          foregroundColor: Grimoire.ink,
          title: Text(tr('The Founding Charter'), maxLines: 1, overflow: TextOverflow.ellipsis),
          titleTextStyle: Grimoire.display(isCompact(context) ? 22 : 28),
          toolbarTextStyle: Grimoire.display(18),
          actions: [
            // On a narrow screen three buttons here don't fit the bar's
            // plain, non-wrapping Row — the two less time-critical ones
            // move into the body instead, right below the eyebrow.
            if (wide) ...[
              OutlinedButton(
                onPressed: () {
                  Clipboard.setData(const ClipboardData(text: tenantCsvTemplate));
                  showResult(context, 'Blank tenant sheet copied — paste it into Excel or Google Sheets');
                },
                child: const T('BLANK SPREADSHEET'),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: () => _copyBackup(context, s),
                child: const T('BACK UP EVERYTHING'),
              ),
              const SizedBox(width: 8),
            ],
            FilledButton(
              onPressed: canSealOpening(steps) ? () => _goTo(SetupStepId.seal) : null,
              // A short label on a phone: the long one would not fit beside
              // even a one-word title.
              child: isCompact(context)
                  ? Text('${tr('SEAL')} · $done/8')
                  : T('${tr('SEAL OPENING BALANCES')} · $done ${tr('OF 8')}'),
            ),
            const SizedBox(width: 8),
          ],
        ),
        SliverPadding(
          padding: pageCritical(context),
          sliver: SliverList.list(children: [
            Text(
              tr(canEdit ? 'Admin · enter the real building once · ETB' : 'Admin · read-only for your role').toUpperCase(),
              style: Grimoire.label(size: 11),
            ),
            if (!wide) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton(
                  onPressed: () {
                    Clipboard.setData(const ClipboardData(text: tenantCsvTemplate));
                    showResult(context, 'Blank tenant sheet copied — paste it into Excel or Google Sheets');
                  },
                  child: const T('BLANK SPREADSHEET'),
                ),
                OutlinedButton(
                  onPressed: () => _copyBackup(context, s),
                  child: const T('BACK UP EVERYTHING'),
                ),
              ]),
            ],
            const SizedBox(height: 10),
            const Observation('Everything the ledger needs to know before the first real payment. '
                'Saved as you type; locked when you seal it.'),
            const SizedBox(height: 18),
            _ProgressStrip(steps: steps, onTap: _goTo),
            const SizedBox(height: 22),
            KeyedSubtree(
              key: _anchors[SetupStepId.building],
              child: ResponsiveGrid(minItemWidth: 380, children: [
                _BuildingSection(
                  key: ValueKey('b${b.name}${b.city}${b.vatRegistered}${b.approvalThreshold}'),
                  building: b,
                  canEdit: canEdit,
                ),
                _OwnershipSection(state: s, canEdit: canEdit),
              ]),
            ),
            const SizedBox(height: 20),
            // Not one of the eight setup steps — a standing settings card,
            // same as Members at the bottom, not part of the checklist.
            _PolicySection(
              key: ValueKey('p${s.policy.requiredApprovers}${s.policy.payday}${s.policy.defaultDueDay}'),
              state: s,
              canEdit: canEdit,
            ),
            const SizedBox(height: 20),
            KeyedSubtree(
              key: _anchors[SetupStepId.shareholders],
              child: _SharesSection(
                key: ValueKey(b.shares.map((x) => '${x.uid}:${x.bps}').join('|')),
                state: s,
                canEdit: canEdit,
              ),
            ),
            const SizedBox(height: 20),
            KeyedSubtree(key: _anchors[SetupStepId.accounts], child: _AccountsSection(state: s, canEdit: s.can('settings'))),
            const SizedBox(height: 20),
            KeyedSubtree(key: _anchors[SetupStepId.units], child: _FloorsSection(state: s)),
            const SizedBox(height: 20),
            KeyedSubtree(key: _anchors[SetupStepId.leases], child: _LeasesSection(state: s)),
            const SizedBox(height: 20),
            KeyedSubtree(key: _anchors[SetupStepId.staff], child: _StaffSection(state: s, canEdit: s.can('payroll'))),
            const SizedBox(height: 20),
            KeyedSubtree(
              key: _anchors[SetupStepId.rules],
              child: Column(children: [
                _TaxRatesSection(
                  key: ValueKey(b.taxRules?.toMap().toString() ?? 'default'),
                  state: s,
                  canEdit: canEdit,
                ),
                const SizedBox(height: 20),
                ResponsiveGrid(minItemWidth: 380, children: [
                  _DeadlinesSection(state: s),
                  _BooksSection(state: s, canEdit: canEdit),
                ]),
              ]),
            ),
            const SizedBox(height: 20),
            KeyedSubtree(
              key: _anchors[SetupStepId.seal],
              child: _SealSection(
                state: s,
                step: steps.last,
                canSeal: canSealOpening(steps) && canEdit,
                onBackUp: () => _copyBackup(context, s),
              ),
            ),
            const SizedBox(height: 20),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const GroupHeading('Members'),
              const SizedBox(height: 8),
              Slip(
                color: Grimoire.slip,
                padding: const EdgeInsets.all(24),
                squircle: true,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${s.members.length} members · '
                      '${s.members.where((m) => m.roles.contains(MemberRole.owner)).length} owners'),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: () => EstatesShell.goTo(context, 'Members & Audit'),
                    child: const T('INVITE & MANAGE MEMBERS'),
                  ),
                ]),
              ),
            ]),
          ]),
        ),
      ],
    );
  }
}

/// The eight steps across the top, each saying where it stands. Tapping one
/// scrolls to its section.
class _ProgressStrip extends StatelessWidget {
  const _ProgressStrip({required this.steps, required this.onTap});

  final List<SetupStep> steps;
  final ValueChanged<SetupStepId> onTap;

  static (Color, Color, String) tones(SetupState state) => switch (state) {
        SetupState.done => (Grimoire.forestWash, Grimoire.onForestWash, 'DONE'),
        SetupState.inProgress => (Grimoire.goldWash, Grimoire.onGoldWash, 'IN PROGRESS'),
        SetupState.needed => (Grimoire.oxbloodWash, Grimoire.oxblood, 'NEEDED'),
        SetupState.todo => (Grimoire.slip, Grimoire.inkSoft, 'TO DO'),
      };

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width;
    // Eight across on a laptop, fewer as it narrows — never a squeezed row.
    final columns = wide >= 1200 ? 8 : (wide >= 900 ? 4 : 2);
    return LayoutBuilder(
      builder: (context, box) {
        const gap = 8.0;
        final width = (box.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final step in steps)
              SizedBox(width: width, child: _StepChip(step: step, onTap: () => onTap(step.id))),
          ],
        );
      },
    );
  }
}

class _StepChip extends StatelessWidget {
  const _StepChip({required this.step, required this.onTap});
  final SetupStep step;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (back, fore, label) = _ProgressStrip.tones(step.state);
    const shape = ContinuousRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(10)));
    return Tooltip(
      message: tr(step.why),
      child: Material(
        color: back,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${step.number} · ${tr(label)}', style: Grimoire.label(size: 9, color: fore)),
              const SizedBox(height: 4),
              Text(tr(step.name), style: Grimoire.figure(13), maxLines: 2, overflow: TextOverflow.ellipsis),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The accountant's filing and payment dates. The app ships with none and
/// never guesses one.
class _DeadlinesSection extends StatelessWidget {
  const _DeadlinesSection({required this.state});
  final EstatesState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const GroupHeading('7 · Deadlines', subtitle: 'Filing and payment dates from your accountant'),
      const SizedBox(height: 8),
      Slip(
        color: Grimoire.slip,
        padding: const EdgeInsets.all(24),
        squircle: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (s.deadlines.isEmpty)
            const T('None yet. Ask the accountant for the VAT and rental-tax filing dates and add them here — '
                'the app does not guess them.'),
          for (final (i, d) in [...s.openDeadlines, ...s.deadlines.where((d) => d.done)].indexed) ...[
            StaggeredEntrance(index: i, child: DeadlineRow(deadline: d)),
            const SizedBox(height: 6),
          ],
          if (s.can('settings'))
            TextButton(onPressed: () => showDeadlineForm(context), child: const T('+ ADD DEADLINE')),
        ]),
      ),
    ]);
  }
}

/// Step 8: locking the opening position. The design's dark panel.
class _SealSection extends StatelessWidget {
  const _SealSection({
    required this.state,
    required this.step,
    required this.canSeal,
    required this.onBackUp,
  });

  final EstatesState state;
  final SetupStep step;
  final bool canSeal;
  final VoidCallback onBackUp;

  @override
  Widget build(BuildContext context) {
    final seal = state.seal;
    final sealed = seal?.sealed ?? false;
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(color: Grimoire.ink, borderRadius: BorderRadius.circular(20)),
      child: Wrap(
        spacing: 20,
        runSpacing: 16,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              T('8 · SEAL', style: Grimoire.label(size: 10, color: Grimoire.goldWash)),
              const SizedBox(height: 4),
              T(
                sealed ? 'The opening position is locked' : 'Lock the opening position',
                style: Grimoire.display(22, color: Grimoire.parchment),
              ),
              const SizedBox(height: 6),
              Text(
                tr('Two owners confirm. After that, bank balances and what tenants owed '
                    'on the start date can only be corrected with a visible adjustment, '
                    'never edited.'),
                style: Grimoire.figure(13, color: Grimoire.slipHighest, weight: FontWeight.w500),
              ),
              const SizedBox(height: 8),
              Text(
                sealed
                    ? '${tr('Confirmed by')} ${seal!.confirmedByNames.join(' ${tr('and')} ')} · '
                        '${shortDate(seal.sealedAt!)}, ${seal.sealedAt!.year}'
                    : tr(step.why),
                style: Grimoire.label(size: 9, color: Grimoire.goldLeaf),
              ),
              if (!sealed && (seal?.approvals.isNotEmpty ?? false)) ...[
                const SizedBox(height: 4),
                Text(
                  '${tr('Confirmed so far by')} ${seal!.confirmedByNames.join(', ')} · '
                  '${seal.confirmationsLeft} ${tr('more to go')}',
                  style: Grimoire.label(size: 9, color: Grimoire.goldWash),
                ),
              ],
            ]),
          ),
          Wrap(spacing: 10, runSpacing: 10, children: [
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: Grimoire.parchment,
                side: const BorderSide(color: Grimoire.outline),
              ),
              onPressed: onBackUp,
              child: const T('BACK UP FIRST'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Grimoire.goldWash,
                foregroundColor: Grimoire.onGoldWash,
              ),
              onPressed: sealed || !canSeal ? null : () => _confirm(context),
              child: T(sealed ? tr('SEALED') : tr('REVIEW & SEAL')),
            ),
          ]),
        ],
      ),
    );
  }

  Future<void> _confirm(BuildContext context) async {
    final s = state;
    final openings = s.openingInvoices;
    final owed = openings.fold<int>(0, (t, i) => t + i.total);
    final held = s.accounts.fold<int>(0, (t, a) => t + a.openingBalance);
    final last = (s.seal?.approvals.length ?? 0) >= OpeningSeal.required - 1;

    final yes = await showGrimoireDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Grimoire.parchment,
        title: Text(tr('Review the opening position'), style: Grimoire.display(20)),
        content: SizedBox(
          width: 460,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _SealLine(label: tr('Start date'), value: s.building?.goLiveDate == null
                ? '—'
                : '${shortDate(s.building!.goLiveDate!)}, ${s.building!.goLiveDate!.year}'),
            _SealLine(
              label: '${s.accounts.length} ${tr('accounts held')}',
              value: Money.format(held),
            ),
            _SealLine(
              label: '${openings.length} ${tr('tenants owed')}',
              value: Money.format(owed),
            ),
            const SizedBox(height: 12),
            T(last
                ? 'Yours is the second confirmation, so this locks it. These three '
                    'figures can then only be corrected with a visible adjustment.'
                : 'This records your confirmation. A second owner has to confirm '
                    'before anything is locked.'),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: T(last ? tr('SEAL IT') : tr('CONFIRM')),
          ),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await s.sealOpening();
      if (context.mounted) {
        showResult(context, last ? 'Opening position sealed' : 'Confirmed — waiting for a second owner');
      }
    } catch (e) {
      if (context.mounted) showResult(context, e is ArgumentError ? '${e.message}' : '$e');
    }
  }
}

class _SealLine extends StatelessWidget {
  const _SealLine({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(children: [
          Expanded(child: Text(label, style: Grimoire.figure(13, weight: FontWeight.w500))),
          Text(value, style: Grimoire.figure(14)),
        ]),
      );
}

// ── Building ────────────────────────────────────────────────────────────────

class _BuildingSection extends StatefulWidget {
  const _BuildingSection({super.key, required this.building, required this.canEdit});
  final Building building;
  final bool canEdit;

  @override
  State<_BuildingSection> createState() => _BuildingSectionState();
}

class _BuildingSectionState extends State<_BuildingSection> {
  late final _name = TextEditingController(text: widget.building.name);
  late final _city = TextEditingController(text: widget.building.city);
  late final _tin = TextEditingController(text: widget.building.tin);
  late final _vatNo = TextEditingController(text: widget.building.vatNumber);
  late final _threshold = TextEditingController(text: Money.format(widget.building.approvalThreshold));
  late bool _vat = widget.building.vatRegistered;
  late DateTime? _goLive = widget.building.goLiveDate;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _city.dispose();
    _tin.dispose();
    _vatNo.dispose();
    _threshold.dispose();
    super.dispose();
  }

  Future<void> _pickGoLive() async {
    final now = DateTime.now();
    final picked = await pickDate(context, initial: _goLive ?? now);
    if (picked != null && mounted) setState(() => _goLive = picked);
  }

  Future<void> _save() async {
    final s = context.read<EstatesState>();
    final threshold = _threshold.text.trim() == '0' ? 0 : Money.parse(_threshold.text);
    if (threshold == null) {
      showResult(context, 'The approval limit must be an amount.');
      return;
    }
    setState(() => _busy = true);
    try {
      await s.updateBuildingDetails(
        name: _name.text,
        city: _city.text,
        tin: _tin.text,
        vatNumber: _vatNo.text,
        goLiveDate: _goLive,
        vatRegistered: _vat,
        approvalThreshold: threshold,
      );
      if (mounted) showSuccess(context, 'Building settings saved');
    } catch (e) {
      if (mounted) showResult(context, e is ArgumentError ? '${e.message}' : '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.canEdit;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const GroupHeading('1 · Building & Company', subtitle: 'Name, tax numbers, VAT and approvals'),
      const SizedBox(height: 8),
      Slip(
        padding: const EdgeInsets.all(24),
        squircle: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(controller: _name, enabled: on, decoration: InputDecoration(labelText: tr('BUILDING NAME'))),
        const SizedBox(height: 10),
        TextField(controller: _city, enabled: on, decoration: InputDecoration(labelText: tr('CITY'))),
        const SizedBox(height: 10),
        TextField(
          controller: _tin,
          enabled: on,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: tr('TAX ID (TIN)'), helperText: tr('Ten digits, as on the licence')),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _vatNo,
          enabled: on,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: tr('VAT REGISTRATION NO.'),
            helperText: tr('Leave empty until the owner is registered'),
          ),
        ),
        const SizedBox(height: 14),
        _GoLiveField(day: _goLive, enabled: on, onPick: _pickGoLive),
        // A tile inside the coloured slip needs its own Material, or its ink
        // paints behind the slip's colour.
        Material(
          type: MaterialType.transparency,
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _vat,
            onChanged: on ? (v) => setState(() => _vat = v) : null,
            title: const T('The owner is VAT-registered'),
            subtitle: const T('When off, no invoice carries VAT. Applies to invoices issued from now on.'),
          ),
        ),
        TextField(
          controller: _threshold,
          enabled: on,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: tr('EXPENSES NEEDING OWNER APPROVAL FROM (ETB)'),
            helperText: tr('0 means every expense from finance needs approval'),
          ),
        ),
        if (on) ...[
          const SizedBox(height: 14),
          FilledButton(onPressed: _busy ? null : _save, child: Text(tr(_busy ? 'SAVING…' : 'SAVE'))),
        ],
        ]),
      ),
    ]);
  }
}

// ── Tenants & rent ────────────────────────────────────────────────────────

/// Admin section 5: every lease in one table — unit, tenant, phone, start,
/// end, rent, what they owed on go-live and whether they withhold tax.
/// Finance may enter these; only owners change the opening balances.
class _LeasesSection extends StatelessWidget {
  const _LeasesSection({required this.state});

  final EstatesState state;

  @override
  Widget build(BuildContext context) {
    final leases = state.leasesByUnit;
    // "12 of 32 entered": how many units that could be let have a lease.
    final lettable = state.units.where((u) => u.type != UnitType.parking).length;
    final canEdit = state.can('leases');

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      GroupHeading(
        '5 · Tenants & Rent',
        subtitle: leases.isEmpty ? 'Not started' : '${leases.length} of $lettable entered',
      ),
      const SizedBox(height: 8),
      Slip(
        color: Grimoire.slip,
        padding: const EdgeInsets.all(24),
        squircle: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (leases.isEmpty)
          const T('No rentals yet. Add them one at a time, or paste the whole tenant list '
              'from a spreadsheet.')
        else ...[
          Row(children: [
            SizedBox(width: 56, child: Text(tr('UNIT'), style: Grimoire.label(size: 9))),
            Expanded(flex: 3, child: Text(tr('TENANT'), style: Grimoire.label(size: 9))),
            SizedBox(width: 96, child: Text(tr('START'), style: Grimoire.label(size: 9))),
            SizedBox(width: 96, child: Text(tr('END'), style: Grimoire.label(size: 9))),
            SizedBox(
              width: 92,
              child: Text(tr('RENT'), textAlign: TextAlign.right, style: Grimoire.label(size: 9)),
            ),
            SizedBox(
              width: 104,
              child: Text(tr('OWED ON GO-LIVE'), textAlign: TextAlign.right, style: Grimoire.label(size: 9)),
            ),
            const SizedBox(width: 56),
          ]),
          const SizedBox(height: 6),
          for (final (i, l) in leases.indexed) ...[
            StaggeredEntrance(index: i, child: _LeaseAdminRow(lease: l, state: state, canEdit: canEdit)),
            const SizedBox(height: 6),
          ],
        ],
        const SizedBox(height: 10),
        if (canEdit)
          Wrap(spacing: 10, runSpacing: 6, children: [
            TextButton(
              onPressed: () => showTenantImport(context),
              child: const T('+ PASTE A TENANT LIST'),
            ),
          ]),
        const SizedBox(height: 4),
        const T("Have it in a spreadsheet? Paste the tenant list and you'll see every row "
            'before anything is saved, with problems marked.'),
        ]),
      ),
    ]);
  }
}

class _LeaseAdminRow extends StatelessWidget {
  const _LeaseAdminRow({required this.lease, required this.state, required this.canEdit});

  final Lease lease;
  final EstatesState state;
  final bool canEdit;

  @override
  Widget build(BuildContext context) {
    final unit = state.unit(lease.unitId);
    final priced = rentWithVat(
      rent: lease.rent,
      unit: unit,
      building: state.building,
      rules: state.rules,
    );
    final owed = state.openingBalanceFor(lease.id);
    final ended = lease.end != null && !lease.isActiveOn(state.today);

    final tappable = canEdit && unit != null;
    return LedgerRow(
      color: Colors.transparent,
      onTap: tappable ? () => showLeaseForm(context, unit: unit, lease: lease) : null,
      child: Row(children: [
        SizedBox(
          width: 56,
          child: Text(unit?.label ?? lease.unitId, style: Grimoire.label(size: 11, color: Grimoire.gold)),
        ),
        Expanded(
          flex: 3,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              lease.tenantName,
              overflow: TextOverflow.ellipsis,
              style: Grimoire.figure(13, color: ended ? Grimoire.inkSoft : Grimoire.ink),
            ),
            if (lease.tenantPhone.isNotEmpty)
              Text(lease.tenantPhone, style: Grimoire.label(size: 9, weight: FontWeight.w500)),
          ]),
        ),
        SizedBox(
          width: 96,
          child: Text('${shortDate(lease.start)} ${lease.start.year}', style: Grimoire.figure(12)),
        ),
        SizedBox(
          width: 96,
          child: Text(
            lease.end == null ? '—' : '${shortDate(lease.end!)} ${lease.end!.year}',
            style: Grimoire.figure(12, color: ended ? Grimoire.oxblood : Grimoire.ink),
          ),
        ),
        SizedBox(
          width: 92,
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(Money.format(priced.rent), style: Grimoire.figure(13)),
            if (lease.isDaily) Text(tr('a day'), style: Grimoire.label(size: 8)),
            if (priced.charged)
              Text('${Money.format(priced.total)} ${tr('with VAT')}', style: Grimoire.label(size: 8)),
          ]),
        ),
        SizedBox(
          width: 104,
          child: Text(
            owed == 0 ? '—' : Money.format(owed),
            textAlign: TextAlign.right,
            style: Grimoire.figure(13, color: owed > 0 ? Grimoire.oxblood : Grimoire.inkSoft),
          ),
        ),
        SizedBox(
          width: 56,
          child: lease.tenantWithholds
              ? const Stamp('WHT', background: Grimoire.goldWash, foreground: Grimoire.onGoldWash)
              : const SizedBox.shrink(),
        ),
        if (tappable) ...[
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right, size: 16, color: Grimoire.outline),
        ],
      ]),
    );
  }
}

// ── Bank accounts ───────────────────────────────────────────────────────────

/// Admin section 3: the bank accounts and cash boxes, with what each held on
/// the go-live date and anything the owners have set aside inside it.
class _AccountsSection extends StatelessWidget {
  const _AccountsSection({required this.state, required this.canEdit});

  final EstatesState state;
  final bool canEdit;

  @override
  Widget build(BuildContext context) {
    final accounts = state.accounts;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      GroupHeading(
        '3 · Bank Accounts',
        subtitle: accounts.isEmpty ? 'Nothing yet' : '${accounts.length} accounts and cash boxes',
      ),
      const SizedBox(height: 8),
      Slip(
        color: Grimoire.slip,
        padding: const EdgeInsets.all(24),
        squircle: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (state.building?.goLiveDate == null)
          const T('Set the start date under Building & Company first — an opening '
              'balance needs a day to be true on.')
        else if (accounts.isEmpty)
          const T('Add the current account, the savings account and any cash box, '
              'with what each held on the start date.'),
        for (final (i, a) in accounts.indexed) ...[
          StaggeredEntrance(index: i, child: _AccountAdminRow(account: a, state: state, canEdit: canEdit)),
          const SizedBox(height: 6),
        ],
        const SizedBox(height: 4),
        const T('Never the full account number. The last 4 digits are enough to tell them apart.'),
        if (canEdit && state.building?.goLiveDate != null) ...[
          const SizedBox(height: 10),
          TextButton(
            onPressed: () => showAccountForm(context, state),
            child: const T('+ ADD ACCOUNT OR CASH BOX'),
          ),
        ],
        ]),
      ),
    ]);
  }
}

class _AccountAdminRow extends StatelessWidget {
  const _AccountAdminRow({required this.account, required this.state, required this.canEdit});

  final Account account;
  final EstatesState state;
  final bool canEdit;

  @override
  Widget build(BuildContext context) {
    final a = account;
    return LedgerRow(
      color: Colors.transparent,
      onTap: canEdit ? () => showAccountForm(context, state, existing: a) : null,
      child: Row(children: [
        SizedBox(width: 92, child: Text(tr(a.type.label), style: Grimoire.figure(13))),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(a.bankName.isEmpty ? '—' : a.bankName, style: Grimoire.figure(13)),
            if (a.purpose.isNotEmpty) Text(a.purpose, style: Grimoire.label(size: 9)),
          ]),
        ),
        SizedBox(
          width: 70,
          child: Text(a.last4.isEmpty ? '—' : '••••${a.last4}', style: Grimoire.figure(12)),
        ),
        SizedBox(
          width: 110,
          child: Text(
            Money.format(a.openingBalance),
            textAlign: TextAlign.right,
            style: Grimoire.figure(13),
          ),
        ),
        if (a.earmarks.isNotEmpty) ...[
          const SizedBox(width: 8),
          Stamp(
            '${a.earmarks.length} ${tr('SET ASIDE')}',
            background: Grimoire.slipHighest,
            foreground: Grimoire.inkSoft,
          ),
        ],
        if (canEdit) ...[
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right, size: 16, color: Grimoire.outline),
        ],
      ]),
    );
  }
}

/// Add or edit one account, including its set-aside amounts.
Future<void> showAccountForm(BuildContext context, EstatesState state, {Account? existing}) async {
  final bank = TextEditingController(text: existing?.bankName ?? '');
  final last4 = TextEditingController(text: existing?.last4 ?? '');
  final purpose = TextEditingController(text: existing?.purpose ?? '');
  final opening = TextEditingController(
    text: existing == null || existing.openingBalance == 0 ? '' : Money.format(existing.openingBalance),
  );
  var type = existing?.type ?? AccountType.current;
  final earmarks = [...?existing?.earmarks];

  final saved = await showGrimoireDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) => AlertDialog(
        backgroundColor: Grimoire.parchment,
        title: Text(
          existing == null ? tr('Add an account') : tr('Edit account'),
          style: Grimoire.display(20),
        ),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              DropdownButtonFormField<AccountType>(
                initialValue: type,
                decoration: InputDecoration(labelText: tr('TYPE')),
                items: [
                  for (final t in AccountType.values)
                    DropdownMenuItem(value: t, child: Text(tr(t.label), style: Grimoire.figure(14))),
                ],
                onChanged: (v) => setLocal(() => type = v ?? type),
              ),
              const SizedBox(height: 10),
              if (type.isBank) ...[
                TextField(
                  controller: bank,
                  decoration: InputDecoration(labelText: tr('BANK & BRANCH')),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: last4,
                  keyboardType: TextInputType.number,
                  maxLength: 4,
                  decoration: InputDecoration(
                    labelText: tr('LAST 4'),
                    helperText: tr('Never the full account number'),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: opening,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: tr('BALANCE ON GO-LIVE')),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: purpose,
                decoration: InputDecoration(labelText: tr('WHAT IS IT FOR')),
              ),
              const SizedBox(height: 16),
              Text(tr('SET ASIDE FOR'), style: Grimoire.label(size: 9)),
              const SizedBox(height: 4),
              const T('A note to the owners, not a lock — it never moves money.'),
              for (var i = 0; i < earmarks.length; i++)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(children: [
                    Expanded(
                      child: Text(earmarks[i].label, style: Grimoire.figure(13)),
                    ),
                    Text(Money.format(earmarks[i].amount), style: Grimoire.figure(13)),
                    IconButton(
                      tooltip: tr('Remove'),
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => setLocal(() => earmarks.removeAt(i)),
                    ),
                  ]),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () async {
                    final added = await _askEarmark(c);
                    if (added != null) setLocal(() => earmarks.add(added));
                  },
                  child: const T('+ SET ASIDE AN AMOUNT'),
                ),
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const T('SAVE')),
        ],
      ),
    ),
  );

  final bankText = bank.text.trim();
  final last4Text = last4.text.trim();
  final purposeText = purpose.text.trim();
  final openingText = opening.text.trim();
  bank.dispose();
  last4.dispose();
  purpose.dispose();
  opening.dispose();
  if (saved != true) return;

  final openingBalance = openingText.isEmpty ? 0 : Money.parse(openingText);
  if (openingBalance == null) {
    if (context.mounted) showResult(context, 'The opening balance must be an amount.');
    return;
  }

  final account = Account(
    id: existing?.id ?? state.repo.newId(),
    type: type,
    bankName: type.isBank ? bankText : '',
    last4: type.isBank ? last4Text : '',
    openingBalance: openingBalance,
    purpose: purposeText,
    earmarks: earmarks,
  );
  try {
    await state.saveAccount(account, isNew: existing == null);
    if (context.mounted) showResult(context, existing == null ? 'Account added' : 'Account saved');
  } catch (e) {
    if (context.mounted) showResult(context, e is ArgumentError ? '${e.message}' : '$e');
  }
}

Future<Earmark?> _askEarmark(BuildContext context) async {
  final label = TextEditingController();
  final amount = TextEditingController();
  final ok = await showGrimoireDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: Grimoire.parchment,
      title: Text(tr('Set aside an amount'), style: Grimoire.display(18)),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: label, decoration: InputDecoration(labelText: tr('WHAT FOR'))),
        const SizedBox(height: 10),
        TextField(
          controller: amount,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: tr('AMOUNT')),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const T('ADD')),
      ],
    ),
  );
  final labelText = label.text.trim();
  final value = Money.parse(amount.text);
  label.dispose();
  amount.dispose();
  if (ok != true || labelText.isEmpty || value == null) return null;
  return Earmark(label: labelText, amount: value);
}

// ── Staff ───────────────────────────────────────────────────────────────────

/// Admin section 6: who is on the payroll and what they earn. Every pay run
/// is computed from this, which is why only owners may change it.
class _StaffSection extends StatelessWidget {
  const _StaffSection({required this.state, required this.canEdit});

  final EstatesState state;
  final bool canEdit;

  @override
  Widget build(BuildContext context) {
    final staff = state.staff;
    final active = state.activeStaff;
    final monthly = active.fold<int>(0, (t, p) => t + p.monthlyGross);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      GroupHeading(
        '6 · Staff',
        subtitle: staff.isEmpty
            ? 'Nobody yet'
            : '${active.length} on the payroll · ${Money.format(monthly)} a month',
      ),
      const SizedBox(height: 8),
      Slip(
        color: Grimoire.slip,
        padding: const EdgeInsets.all(24),
        squircle: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (staff.isEmpty)
          const T('Add the guards, the cleaners and the manager with their monthly '
              'salary. Payroll then works out each person\'s income tax and both '
              'pension shares every month.'),
        for (final (i, p) in staff.indexed) ...[
          StaggeredEntrance(index: i, child: _StaffAdminRow(person: p, state: state, canEdit: canEdit)),
          const SizedBox(height: 6),
        ],
        const SizedBox(height: 4),
        const T('Nobody is ever deleted — a sealed pay run names them. Give a last '
            'day instead, and they drop out of later months.'),
        if (canEdit) ...[
          const SizedBox(height: 10),
          Row(children: [
            TextButton(
              onPressed: () => showStaffForm(context, state),
              child: const T('+ ADD STAFF'),
            ),
            const Spacer(),
            TextButton(
              onPressed: () => EstatesShell.goTo(context, 'Payroll'),
              child: const T('RUN THE PAYROLL →'),
            ),
          ]),
        ],
        ]),
      ),
    ]);
  }
}

class _StaffAdminRow extends StatelessWidget {
  const _StaffAdminRow({required this.person, required this.state, required this.canEdit});

  final Staff person;
  final EstatesState state;
  final bool canEdit;

  @override
  Widget build(BuildContext context) {
    final line = payLineFor(person, state.rules);
    final gone = person.endedOn != null && !person.isActiveOn(state.today);
    return LedgerRow(
      color: Colors.transparent,
      onTap: canEdit ? () => showStaffForm(context, state, existing: person) : null,
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(person.name, style: Grimoire.figure(13)),
            Text(person.role, style: Grimoire.label(size: 9)),
          ]),
        ),
        SizedBox(
          width: 110,
          child: Text(
            Money.format(person.monthlyGross),
            textAlign: TextAlign.right,
            style: Grimoire.figure(13),
          ),
        ),
        SizedBox(
          width: 120,
          child: Text(
            '${tr('takes home')} ${Money.format(line.takeHome)}',
            textAlign: TextAlign.right,
            style: Grimoire.label(size: 9),
          ),
        ),
        if (gone) ...[
          const SizedBox(width: 8),
          // When, not just that: a departure is a date the payroll depends on.
          Stamp(
            '${tr('LEFT')} ${shortDate(person.endedOn!)}',
            background: Grimoire.slipHighest,
            foreground: Grimoire.inkSoft,
          ),
        ],
        if (canEdit) ...[
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right, size: 16, color: Grimoire.outline),
        ],
      ]),
    );
  }
}

// ── Shareholders ────────────────────────────────────────────────────────────

/// Admin section 2: who owns the building and what percentage each holds.
/// Only owners may hold a share, and the total has to be exactly 100% before
/// anything can be saved — the same rule `firestore.rules` enforces.
class _SharesSection extends StatefulWidget {
  const _SharesSection({super.key, required this.state, required this.canEdit});

  final EstatesState state;
  final bool canEdit;

  @override
  State<_SharesSection> createState() => _SharesSectionState();
}

class _SharesSectionState extends State<_SharesSection> {
  /// uid → percentage text, so a half-typed total can be shown live.
  late final Map<String, TextEditingController> _pct = {
    for (final m in _eligible)
      m.uid: TextEditingController(text: _initialFor(m.uid)),
  };
  bool _busy = false;

  List<Member> get _eligible =>
      widget.state.members.where((m) => m.roles.contains(MemberRole.owner)).toList();

  String _initialFor(String uid) {
    final existing = widget.state.building?.shares.where((s) => s.uid == uid).firstOrNull;
    return existing == null ? '' : (existing.bps / 100).toString().replaceAll(RegExp(r'\.0$'), '');
  }

  @override
  void dispose() {
    for (final c in _pct.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// What is typed right now, as shares. Blank rows are left out.
  List<Share> get _typed {
    final out = <Share>[];
    for (final entry in _pct.entries) {
      final text = entry.value.text.trim();
      if (text.isEmpty) continue;
      final pct = double.tryParse(text);
      if (pct == null) continue;
      out.add(Share(uid: entry.key, bps: (pct * 100).round()));
    }
    return out;
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await widget.state.setShares(_typed);
      if (mounted) showSuccess(context, 'Shares saved');
    } catch (e) {
      if (mounted) showResult(context, e is ArgumentError ? '${e.message}' : '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final typed = _typed;
    final total = sharesTotalBps(typed);
    final problem = sharesProblem(typed, members: widget.state.members);
    final on = widget.canEdit;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const GroupHeading('2 · Shareholders', subtitle: 'Who owns the building and how much'),
      const SizedBox(height: 8),
      Slip(
        color: Grimoire.slip,
        padding: const EdgeInsets.all(24),
        squircle: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (_eligible.isEmpty)
          const T('Only owners can hold a share. Invite the shareholders as owners from '
              'Members & Audit first, then set their percentages here.')
        else ...[
          Row(children: [
            Expanded(flex: 3, child: Text(tr('NAME'), style: Grimoire.label(size: 9))),
            SizedBox(width: 96, child: Text(tr('SHARE %'), style: Grimoire.label(size: 9))),
          ]),
          const SizedBox(height: 6),
          for (final m in _eligible) ...[
            Row(children: [
              Expanded(
                flex: 3,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(m.name, style: Grimoire.figure(14)),
                  Text(m.email, style: Grimoire.label(size: 9)),
                ]),
              ),
              SizedBox(
                width: 96,
                child: TextField(
                  controller: _pct[m.uid],
                  enabled: on,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.right,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(suffixText: '%', isDense: true),
                ),
              ),
            ]),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 4),
          Row(children: [
            Expanded(
              child: Text(
                '${formatBps(total)} ${tr('of 100%')}',
                style: Grimoire.figure(16, color: total == 10000 ? Grimoire.forest : Grimoire.oxblood),
              ),
            ),
            if (total == 10000) Stamp(tr('ADDS UP'), background: Grimoire.forestWash, foreground: Grimoire.onForestWash),
          ]),
          if (problem != null && typed.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(tr(problem), style: Grimoire.figure(12, color: Grimoire.oxblood)),
          ],
          if (on) ...[
            const SizedBox(height: 6),
            const T("Can't save until the shares add up to exactly 100%."),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy || problem != null ? null : _save,
              child: Text(tr(_busy ? 'SAVING…' : 'SAVE SHARES')),
            ),
          ],
        ],
        ]),
      ),
    ]);
  }
}

// ── Floors & units ──────────────────────────────────────────────────────────

/// Admin section 4: one row per floor and unit type, with the size, default
/// rent and VAT flag the whole row shares. Finance may enter these too.
class _FloorsSection extends StatelessWidget {
  const _FloorsSection({required this.state});

  final EstatesState state;

  Future<void> _applyPreset(BuildContext context) async {
    final ok = await showGrimoireDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Grimoire.parchment,
        title: Text(tr(mixedUsePresetName), style: Grimoire.display(20)),
        content: const T('Writes 7 basement parking bays, 3 ground-floor offices, an office on 1, '
            '4 apartments each on floors 2 to 8, the penthouse on 9 and the roof terrace on 10 — '
            '34 units and 7 bays. Sizes and rents stay empty for you to fill in.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const T('APPLY PRESET')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await state.applyUnitPreset();
      if (context.mounted) showResult(context, 'Preset applied');
    } catch (e) {
      if (context.mounted) showResult(context, e is ArgumentError ? '${e.message}' : '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = state.floorGroups;
    final parking = state.units.where((u) => u.type == UnitType.parking).length;
    final rooms = state.units.length - parking;
    final canEdit = state.can('settings');

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      GroupHeading(
        '4 · Floors & Units',
        subtitle: groups.isEmpty ? 'Nothing yet' : '$rooms units + $parking parking',
      ),
      const SizedBox(height: 8),
      Slip(
        color: Grimoire.slip,
        padding: const EdgeInsets.all(24),
        squircle: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (groups.isEmpty) ...[
          const T('No units yet. Apply the preset the building was designed around, '
              'then change any row — or add units one at a time from Floors & Units.'),
          if (canEdit) ...[
            const SizedBox(height: 12),
            FilledButton(onPressed: () => _applyPreset(context), child: Text(tr('APPLY "$mixedUsePresetName"'))),
          ],
        ] else ...[
          Text(
            '${tr('Preset')}: ${tr(mixedUsePresetName)}',
            style: Grimoire.label(size: 10, color: Grimoire.gold),
          ),
          const SizedBox(height: 4),
          const T('Change any row. The rent here is the default; each rental can differ.'),
          const SizedBox(height: 14),
          for (final g in groups) ...[
            _FloorRow(group: g, canEdit: canEdit, state: state),
            const SizedBox(height: 6),
          ],
        ],
        ]),
      ),
    ]);
  }
}

/// "FLOOR · USE · UNITS · NAMED AS · M² EACH · DEFAULT RENT · VAT", the
/// columns the design's section 4 table shows.
class _FloorRow extends StatelessWidget {
  const _FloorRow({required this.group, required this.canEdit, required this.state});

  final FloorGroup group;
  final bool canEdit;
  final EstatesState state;

  Future<void> _edit(BuildContext context) async {
    final size = TextEditingController(text: '${group.sharedSizeSqm ?? ''}');
    final rent = TextEditingController(
      text: group.sharedDefaultRent == null || group.sharedDefaultRent == 0
          ? ''
          : Money.format(group.sharedDefaultRent!),
    );
    var vat = group.sharedChargesVat ?? group.type.chargesVatByDefault;
    final ok = await showGrimoireDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setLocal) => AlertDialog(
          backgroundColor: Grimoire.parchment,
          title: Text(
            '${tr('Floor')} ${floorPrefix(group.floor)} · ${tr(group.type.label)}',
            style: Grimoire.display(20),
          ),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
              '${group.count} ${tr('units')} · ${group.idRange}',
              style: Grimoire.figure(13, color: Grimoire.inkSoft),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: size,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: tr('M² EACH')),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: rent,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: tr('DEFAULT RENT (ETB)')),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: vat,
              onChanged: (v) => setLocal(() => vat = v),
              title: const T('Rent on these units carries VAT'),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const T('SAVE ROW')),
          ],
        ),
      ),
    );
    final sizeText = size.text.trim(), rentText = rent.text.trim();
    size.dispose();
    rent.dispose();
    if (ok != true) return;
    try {
      await state.setFloorDefaults(
        floor: group.floor,
        type: group.type,
        sizeSqm: sizeText.isEmpty ? null : int.tryParse(sizeText),
        defaultRent: rentText.isEmpty ? null : Money.parse(rentText),
        chargesVat: vat,
      );
    } catch (e) {
      if (context.mounted) showResult(context, e is ArgumentError ? '${e.message}' : '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = group.sharedSizeSqm, rentFor = group.sharedDefaultRent;
    final vat = group.sharedChargesVat;
    return InkWell(
      onTap: canEdit ? () => _edit(context) : null,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(children: [
          SizedBox(width: 34, child: Text(floorPrefix(group.floor), style: Grimoire.figure(16))),
          Expanded(
            flex: 3,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr(group.type.label), style: Grimoire.figure(13)),
              Text(group.idRange, style: Grimoire.label(size: 9)),
            ]),
          ),
          SizedBox(width: 44, child: Text('${group.count}', style: Grimoire.figure(13))),
          SizedBox(
            width: 62,
            child: Text(
              size == null ? '—' : (size == 0 ? '—' : '$size m²'),
              style: Grimoire.figure(12, color: Grimoire.inkSoft),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              rentFor == null || rentFor == 0 ? '—' : Money.format(rentFor),
              textAlign: TextAlign.right,
              style: Grimoire.figure(13),
            ),
          ),
          const SizedBox(width: 10),
          Stamp(
            vat == null ? 'MIXED' : (vat ? 'VAT 15%' : 'EXEMPT'),
            background: vat == true ? Grimoire.goldWash : Grimoire.slipHighest,
            foreground: vat == true ? Grimoire.onGoldWash : Grimoire.inkSoft,
          ),
        ]),
      ),
    );
  }
}

/// "Start counting from" — the day the ledger takes over from however the
/// building was tracked before. Shown with the fiscal year for context,
/// because the two are easy to confuse.
class _GoLiveField extends StatelessWidget {
  const _GoLiveField({required this.day, required this.enabled, required this.onPick});

  final DateTime? day;
  final bool enabled;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final d = day;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 6, runSpacing: 2, children: [
        Text(tr('FISCAL YEAR STARTS'), style: Grimoire.label(size: 9)),
        Text(tr('Hamle 1 (Jul 8)'), style: Grimoire.figure(12, color: Grimoire.inkSoft)),
      ]),
      const SizedBox(height: 10),
      Text(tr('START COUNTING FROM'), style: Grimoire.label(size: 9)),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(
          child: Text(
            d == null ? tr('Not set') : '${shortDate(d)}, ${d.year}',
            style: Grimoire.figure(18, color: d == null ? Grimoire.outline : Grimoire.ink),
          ),
        ),
        if (enabled) TextButton(onPressed: onPick, child: const T('CHOOSE DAY')),
      ]),
      const T('The go-live date. Balances, unpaid rent and rentals are entered as they stand on this day.'),
      const SizedBox(height: 4),
    ]);
  }
}

// ── Books (closing months) ──────────────────────────────────────────────────

class _BooksSection extends StatelessWidget {
  const _BooksSection({required this.state, required this.canEdit});
  final EstatesState state;
  final bool canEdit;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final c = s.closedThrough;
    final today = s.today;
    // The next month that could be closed: the one after the closed month,
    // as long as it has ended.
    final candidate = c == null ? DateTime(today.year, today.month - 1, 1) : DateTime(c.year, c.month + 1, 1);
    final candidateEnded = DateTime(candidate.year, candidate.month + 1, 0).isBefore(DateTime(today.year, today.month, today.day));

    Future<void> run(Future<void> Function() action, String done) async {
      try {
        await action();
        if (context.mounted) showResult(context, done);
      } catch (e) {
        if (context.mounted) showResult(context, e is ArgumentError ? '${e.message}' : '$e');
      }
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const GroupHeading('7 · The Books', subtitle: 'Closing finished months'),
      const SizedBox(height: 8),
      Slip(
        color: Grimoire.slip,
        padding: const EdgeInsets.all(24),
        squircle: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(
          c == null
              ? 'No month is closed. Every entry can still be added or reversed in any month.'
              : 'Closed through ${monthName(c.month)} ${c.day}, ${c.year} '
                  '(${EthiopianDate.fromGregorian(c)}). Nothing dated on or before it can be added or changed.',
        ),
        const SizedBox(height: 8),
        const Text(
          'Close a month once the accountant has its figures. It keeps reports from shifting after they were shared.',
          style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Grimoire.inkSoft),
        ),
        if (canEdit) ...[
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton(
              onPressed: candidateEnded
                  ? () async {
                      final ok = await _confirm(context, 'Close ${monthName(candidate.month)} ${candidate.year}?',
                          'Payments, expenses and invoices dated in it (and before) will be locked.');
                      if (ok) {
                        await run(() => s.closeMonth(candidate.year, candidate.month),
                            '${monthName(candidate.month)} closed');
                      }
                    }
                  : null,
              child: Text('CLOSE ${monthName(candidate.month).toUpperCase()} ${candidate.year}'),
            ),
            if (c != null)
              OutlinedButton(
                onPressed: () async {
                  final ok = await _confirm(context, 'Reopen ${monthName(c.month)} ${c.year}?',
                      'Entries in that month can be changed again. The reopening is written to the audit scroll.');
                  if (ok) await run(s.reopenLastMonth, '${monthName(c.month)} reopened');
                },
                child: Text('REOPEN ${monthName(c.month).toUpperCase()}'),
              ),
          ]),
        ],
        ]),
      ),
    ]);
  }
}

Future<bool> _confirm(BuildContext context, String title, String body) async =>
    await showGrimoireDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const T('CONFIRM')),
        ],
      ),
    ) ==
    true;

// ── Tax rates ───────────────────────────────────────────────────────────────

class _BracketRow {
  _BracketRow(Bracket b)
      : upTo = TextEditingController(text: b.upTo == null ? '' : Money.format(b.upTo!)),
        rate = TextEditingController(text: _pct(b.rate));
  final TextEditingController upTo, rate;
  void dispose() {
    upTo.dispose();
    rate.dispose();
  }
}

String _pct(int bps) => bps % 100 == 0 ? '${bps ~/ 100}' : (bps / 100).toString();

int? _bps(String text) {
  final v = double.tryParse(text.replaceAll('%', '').trim());
  return v == null ? null : (v * 100).round();
}

class _TaxRatesSection extends StatefulWidget {
  const _TaxRatesSection({super.key, required this.state, required this.canEdit});
  final EstatesState state;
  final bool canEdit;

  @override
  State<_TaxRatesSection> createState() => _TaxRatesSectionState();
}

class _TaxRatesSectionState extends State<_TaxRatesSection> {
  late final TaxRules _start = widget.state.rules;
  late final _label = TextEditingController(text: _start.label);
  late final _company = TextEditingController(text: _pct(_start.companyRentalRate));
  late final _vat = TextEditingController(text: _pct(_start.vatRate));
  // Design section 7: every rate and threshold the ledger uses, so a law
  // change is a number the owner types, not a new app release. Some of these
  // are read by later steps (withholding, payroll, the quarterly advance);
  // they are configurable here from the start so each step adds logic only.
  late final _withholding = TextEditingController(text: _pct(_start.withholdingRate));
  late final _goodsOver = TextEditingController(text: Money.format(_start.withholdingGoodsOver));
  late final _servicesOver = TextEditingController(text: Money.format(_start.withholdingServicesOver));
  late final _minTurnover = TextEditingController(text: _pct(_start.minTurnoverTaxRate));
  late final _advance = TextEditingController(text: _pct(_start.quarterlyAdvanceRate));
  late final _lastYear = TextEditingController(text: Money.format(_start.lastYearProfitTax));
  late final _pensionStaff = TextEditingController(text: _pct(_start.pensionEmployeeRate));
  late final _pensionFirm = TextEditingController(text: _pct(_start.pensionEmployerRate));
  late final _leaseAlert = TextEditingController(text: '${_start.leaseAlertDays}');
  late final _leaseNotify = TextEditingController(text: '${_start.leaseNotifyDays}');
  late final _deadlineNotify = TextEditingController(text: '${_start.deadlineNotifyDays}');
  late final _alertHour = TextEditingController(text: '${_start.alertHour}');
  late final List<_BracketRow> _rows = [for (final b in _start.individualRentalBrackets) _BracketRow(b)];
  late final List<_BracketRow> _payRows = [for (final b in _start.employmentBrackets) _BracketRow(b)];
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _label.dispose();
    _company.dispose();
    _vat.dispose();
    for (final c in [
      _withholding, _goodsOver, _servicesOver, _minTurnover,
      _advance, _lastYear, _pensionStaff, _pensionFirm, _leaseAlert, _leaseNotify, _deadlineNotify, _alertHour,
    ]) {
      c.dispose();
    }
    for (final r in [..._rows, ..._payRows]) {
      r.dispose();
    }
    super.dispose();
  }

  TaxRules? _read() {
    final company = _bps(_company.text), vat = _bps(_vat.text);
    if (company == null || vat == null) {
      setState(() => _error = 'Rates must be numbers, e.g. 30 or 15.');
      return null;
    }
    final brackets = <Bracket>[];
    for (var i = 0; i < _rows.length; i++) {
      final r = _rows[i];
      final rate = _bps(r.rate.text);
      final last = i == _rows.length - 1;
      final up = last ? null : Money.parse(r.upTo.text);
      if (rate == null || (!last && up == null)) {
        setState(() => _error = 'Bracket ${i + 1}: fill in the amount and the rate.');
        return null;
      }
      brackets.add(Bracket(up, rate));
    }
    final wht = _bps(_withholding.text),
        minT = _bps(_minTurnover.text),
        adv = _bps(_advance.text),
        pStaff = _bps(_pensionStaff.text),
        pFirm = _bps(_pensionFirm.text);
    final goods = Money.parse(_goodsOver.text) ?? (_goodsOver.text.trim() == '0' ? 0 : null);
    final services = Money.parse(_servicesOver.text) ?? (_servicesOver.text.trim() == '0' ? 0 : null);
    final lastYear = Money.parse(_lastYear.text) ?? (_lastYear.text.trim() == '0' ? 0 : null);
    final alertDays = int.tryParse(_leaseAlert.text.trim());
    final notifyDays = int.tryParse(_leaseNotify.text.trim());
    final deadlineDays = int.tryParse(_deadlineNotify.text.trim());
    final hour = int.tryParse(_alertHour.text.trim());
    if (wht == null || minT == null || adv == null || pStaff == null || pFirm == null) {
      setState(() => _error = 'Rates must be numbers, e.g. 3 or 2.5.');
      return null;
    }
    if (goods == null || services == null || lastYear == null) {
      setState(() => _error = 'Thresholds and amounts must be numbers.');
      return null;
    }
    if (alertDays == null || notifyDays == null) {
      setState(() => _error = 'Rent alerts must be a number of days.');
      return null;
    }
    if (deadlineDays == null) {
      setState(() => _error = 'Deadline alerts must be a number of days.');
      return null;
    }
    if (hour == null) {
      setState(() => _error = 'The hour reminders arrive must be a number, 0 to 23.');
      return null;
    }
    final payBrackets = <Bracket>[];
    for (var i = 0; i < _payRows.length; i++) {
      final r = _payRows[i];
      final rate = _bps(r.rate.text);
      final last = i == _payRows.length - 1;
      final up = last ? null : Money.parse(r.upTo.text);
      if (rate == null || (!last && up == null)) {
        setState(() => _error = 'Employment bracket ${i + 1}: fill in the amount and the rate.');
        return null;
      }
      payBrackets.add(Bracket(up, rate));
    }
    return _start.copyWith(
      label: _label.text,
      employmentBrackets: payBrackets,
      companyRentalRate: company,
      vatRate: vat,
      individualRentalBrackets: brackets,
      withholdingRate: wht,
      withholdingGoodsOver: goods,
      withholdingServicesOver: services,
      minTurnoverTaxRate: minT,
      quarterlyAdvanceRate: adv,
      lastYearProfitTax: lastYear,
      pensionEmployeeRate: pStaff,
      pensionEmployerRate: pFirm,
      leaseAlertDays: alertDays,
      leaseNotifyDays: notifyDays,
      deadlineNotifyDays: deadlineDays,
      alertHour: hour,
    );
  }

  Future<void> _save() async {
    final next = _read();
    if (next == null) return;
    final problem = next.problem;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    final ok = await _confirm(context, 'Use these tax rates?',
        'Every estimate in the Tax Center will be recalculated with them. VAT on invoices already issued does not change.');
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.state.setTaxRules(next);
      if (mounted) showSuccess(context, 'Tax rates saved');
    } catch (e) {
      if (mounted) setState(() => _error = e is ArgumentError ? '${e.message}' : '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.canEdit;
    final isDefault = widget.state.building?.taxRules == null;
    Widget pctField(TextEditingController c, String label) => SizedBox(
          width: 150,
          child: TextField(
            controller: c,
            enabled: on,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: label, suffixText: '%'),
          ),
        );
    Widget amountField(TextEditingController c, String label) => SizedBox(
          width: 190,
          child: TextField(
            controller: c,
            enabled: on,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: tr(label), suffixText: 'ETB'),
          ),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      GroupHeading('7 · Tax Rates', subtitle: isDefault ? 'Built-in: ${TaxRules.ethiopia2025.label}' : 'Custom rates set by an owner'),
      const SizedBox(height: 8),
      Slip(
        padding: const EdgeInsets.all(24),
        squircle: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text(
          'Change these only when the law changes or your accountant says so. Every change is written to the audit scroll.',
          style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Grimoire.inkSoft),
        ),
        const SizedBox(height: 14),
        Wrap(spacing: 12, runSpacing: 12, children: [
          SizedBox(
            width: 320,
            child: TextField(controller: _label, enabled: on, decoration: InputDecoration(labelText: tr('NAME / LAW REFERENCE'))),
          ),
          pctField(_company, 'PROFIT TAX'),
          pctField(_vat, 'VAT RATE'),
        ]),
        const SizedBox(height: 18),
        T('WITHHOLDING', style: Grimoire.label()),
        const SizedBox(height: 8),
        Wrap(spacing: 12, runSpacing: 12, children: [
          pctField(_withholding, 'WITHHOLDING'),
          amountField(_goodsOver, 'WHT GOODS OVER'),
          amountField(_servicesOver, 'WHT SERVICES OVER'),
        ]),
        const SizedBox(height: 18),
        T('COMPANY TAXES', style: Grimoire.label()),
        const SizedBox(height: 8),
        Wrap(spacing: 12, runSpacing: 12, children: [
          pctField(_minTurnover, 'MIN TAX ON TURNOVER'),
          pctField(_advance, 'ADVANCE PER QUARTER'),
          amountField(_lastYear, "LAST YEAR'S PROFIT TAX"),
        ]),
        const SizedBox(height: 18),
        T('PENSION', style: Grimoire.label()),
        const SizedBox(height: 8),
        Wrap(spacing: 12, runSpacing: 12, children: [
          pctField(_pensionStaff, 'PENSION · STAFF'),
          pctField(_pensionFirm, 'PENSION · EMPLOYER'),
        ]),
        const SizedBox(height: 18),
        T('ALERTS', style: Grimoire.label()),
        const SizedBox(height: 8),
        Wrap(spacing: 12, runSpacing: 12, children: [
          SizedBox(
            width: 190,
            child: TextField(
              controller: _deadlineNotify,
              enabled: on,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: tr('DEADLINE, DAYS BEFORE'), suffixText: tr('days')),
            ),
          ),
          SizedBox(
            width: 190,
            child: TextField(
              controller: _leaseAlert,
              enabled: on,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: tr('RENT ENDING, DAYS BEFORE'), suffixText: tr('days')),
            ),
          ),
          SizedBox(
            width: 190,
            child: TextField(
              controller: _leaseNotify,
              enabled: on,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: tr('NOTIFY ME, DAYS BEFORE'),
                suffixText: 'days',
                helperText: tr('Rent ending, on phone'),
              ),
            ),
          ),
          SizedBox(
            width: 190,
            child: TextField(
              controller: _alertHour,
              enabled: on,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: tr('REMINDERS ARRIVE AT'),
                suffixText: ':00',
              ),
            ),
          ),
        ]),
        const SizedBox(height: 18),
        T('INDIVIDUAL BRACKETS (ANNUAL, PER CO-OWNER)', style: Grimoire.label()),
        const SizedBox(height: 8),
        for (var i = 0; i < _rows.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              SizedBox(
                width: 110,
                child: Text(
                  i == 0 ? 'From 0' : 'Above ${_rows[i - 1].upTo.text.isEmpty ? '…' : _rows[i - 1].upTo.text}',
                  style: Grimoire.figure(13, weight: FontWeight.w500),
                ),
              ),
              Expanded(
                child: i == _rows.length - 1
                    ? T('and above', style: Grimoire.label(size: 10))
                    : TextField(
                        controller: _rows[i].upTo,
                        enabled: on,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(labelText: tr('UP TO (ETB)')),
                      ),
              ),
              const SizedBox(width: 10),
              pctField(_rows[i].rate, 'RATE'),
              if (on && _rows.length > 1)
                IconButton(
                  tooltip: tr('Remove bracket'),
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _rows.removeAt(i).dispose()),
                ),
            ]),
          ),
        if (on)
          TextButton(
            onPressed: () => setState(() => _rows.insert(_rows.length - 1, _BracketRow(const Bracket(0, 0)))),
            child: const T('+ ADD BRACKET'),
          ),
        const SizedBox(height: 18),
        T('EMPLOYMENT BRACKETS (MONTHLY, PER PERSON)', style: Grimoire.label()),
        const SizedBox(height: 4),
        // The design says this in as many words on the Payroll screen, and it
        // belongs here too: these are the bands the app will tax real
        // salaries with.
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Grimoire.goldWash,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const T('Confirm the brackets above 7,000 with your accountant before '
              'the first pay run. The lower bands are settled; the upper ones are '
              "the app's reading of the law, not advice."),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < _payRows.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              SizedBox(
                width: 110,
                child: Text(
                  i == 0
                      ? 'From 0'
                      : 'Above ${_payRows[i - 1].upTo.text.isEmpty ? '…' : _payRows[i - 1].upTo.text}',
                  style: Grimoire.figure(13, weight: FontWeight.w500),
                ),
              ),
              Expanded(
                child: i == _payRows.length - 1
                    ? T('and above', style: Grimoire.label(size: 10))
                    : TextField(
                        controller: _payRows[i].upTo,
                        enabled: on,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(labelText: tr('UP TO (ETB / MONTH)')),
                      ),
              ),
              const SizedBox(width: 10),
              pctField(_payRows[i].rate, 'RATE'),
              if (on && _payRows.length > 1)
                IconButton(
                  tooltip: tr('Remove bracket'),
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _payRows.removeAt(i).dispose()),
                ),
            ]),
          ),
        if (on)
          TextButton(
            onPressed: () =>
                setState(() => _payRows.insert(_payRows.length - 1, _BracketRow(const Bracket(0, 0)))),
            child: const T('+ ADD EMPLOYMENT BRACKET'),
          ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: const TextStyle(color: Grimoire.oxblood, fontWeight: FontWeight.w600)),
        ],
        if (on) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton(onPressed: _busy ? null : _save, child: Text(tr(_busy ? 'SAVING…' : 'SAVE RATES'))),
            if (!isDefault)
              OutlinedButton(
                onPressed: _busy
                    ? null
                    : () async {
                        final ok = await _confirm(context, 'Go back to the built-in rates?',
                            '${TaxRules.ethiopia2025.label}. Your custom rates will be replaced.');
                        if (!ok) return;
                        try {
                          await widget.state.setTaxRules(null);
                        } catch (e) {
                          if (context.mounted) showResult(context, '$e');
                        }
                      },
                child: const T('RESET TO THE LAW'),
              ),
          ]),
        ],
        ]),
      ),
    ]);
  }
}

// ── Ownership ───────────────────────────────────────────────────────────────

class _OwnershipSection extends StatelessWidget {
  const _OwnershipSection({required this.state, required this.canEdit});
  final EstatesState state;
  final bool canEdit;

  @override
  Widget build(BuildContext context) {
    final b = state.building!;
    Future<void> set(OwnershipType t) async {
      try {
        var owners = b.coOwners;
        if (t == OwnershipType.individuals && !b.coOwnerSharesValid) {
          final edited = await showCoOwnerEditor(context, b.coOwners);
          if (edited == null) return;
          owners = edited;
        }
        await state.setOwnership(t, t == OwnershipType.company ? const [] : owners);
      } catch (e) {
        if (context.mounted) showResult(context, '$e');
      }
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const GroupHeading('1 · Who owns it in law', subtitle: 'Decides which rental tax rule applies'),
      const SizedBox(height: 8),
      Slip(
        padding: const EdgeInsets.all(24),
        squircle: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SegmentedButton<OwnershipType>(
          segments: const [
            ButtonSegment(value: OwnershipType.company, label: T('A company')),
            ButtonSegment(value: OwnershipType.individuals, label: T('Co-owners')),
          ],
          emptySelectionAllowed: true,
          selected: {if (b.ownership != OwnershipType.unset) b.ownership},
          onSelectionChanged: canEdit ? (sel) => sel.isEmpty ? null : set(sel.first) : null,
        ),
        const SizedBox(height: 12),
        if (b.ownership == OwnershipType.individuals)
          for (final o in b.coOwners)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(children: [
                Expanded(child: Text(o.name)),
                Text('${(o.shareBps / 100).toStringAsFixed(o.shareBps % 100 == 0 ? 0 : 2)}%', style: Grimoire.figure(13)),
              ]),
            ),
        if (canEdit && b.ownership == OwnershipType.individuals)
          TextButton(
            onPressed: () async {
              final edited = await showCoOwnerEditor(context, b.coOwners);
              if (edited != null) await state.setOwnership(OwnershipType.individuals, edited);
            },
            child: const T('EDIT CO-OWNERS & SHARES'),
          ),
        if (b.ownership == OwnershipType.unset) const T('Not set yet — the Tax Center shows no estimate until it is.'),
        ]),
      ),
    ]);
  }
}

// ── Policy ───────────────────────────────────────────────────────────────

/// Required-approvers count, payroll payday and the default lease due-day.
/// Not one of the eight setup steps — a standing settings card, same as the
/// Members card at the bottom of this screen.
class _PolicySection extends StatefulWidget {
  const _PolicySection({super.key, required this.state, required this.canEdit});
  final EstatesState state;
  final bool canEdit;

  @override
  State<_PolicySection> createState() => _PolicySectionState();
}

/// What each row of the matrix means, in the order it's shown.
const Map<String, String> _capabilityLabels = {
  'invoices': 'Invoices — issue rent invoices, send reminders',
  'payments': 'Payments — record, reverse, check against the bank',
  'expenses-enter': 'Expenses — enter a bill',
  'transfers-enter': 'Transfers — move money between accounts',
  'leases': 'Rent — start, end, import tenants',
  'settings': 'Settings — units, floors, accounts, deadlines',
  'payroll': 'Payroll — staff, pay runs, paid-over records',
};

class _PolicySectionState extends State<_PolicySection> {
  late int _requiredApprovers = widget.state.policy.requiredApprovers;
  late final _payday = TextEditingController(text: widget.state.policy.payday?.toString() ?? '');
  late final _defaultDueDay = TextEditingController(text: '${widget.state.policy.defaultDueDay}');
  late final Set<String> _finance = {...widget.state.policy.financeCapabilities};
  late final Set<String> _manager = {...widget.state.policy.managerCapabilities};
  bool _busy = false;

  @override
  void dispose() {
    _payday.dispose();
    _defaultDueDay.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final paydayText = _payday.text.trim();
    final payday = paydayText.isEmpty ? null : int.tryParse(paydayText);
    if (paydayText.isNotEmpty && payday == null) {
      showResult(context, 'Payday must be a day of the month, or left blank for the last day.');
      return;
    }
    final defaultDueDay = int.tryParse(_defaultDueDay.text.trim());
    if (defaultDueDay == null) {
      showResult(context, 'The default due day must be a number.');
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.state.updatePolicy(
        requiredApprovers: _requiredApprovers,
        payday: payday,
        clearPayday: payday == null,
        defaultDueDay: defaultDueDay,
        financeCapabilities: _finance,
        managerCapabilities: _manager,
        summary: 'changed approvals, payroll and the permissions matrix',
      );
      if (mounted) showSuccess(context, 'Policy saved');
    } catch (e) {
      if (mounted) showResult(context, e is ArgumentError ? '${e.message}' : '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.canEdit;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const GroupHeading(
        'Approvals & Payroll',
        subtitle: 'How many owners a large spend needs, and two scheduling defaults',
      ),
      const SizedBox(height: 8),
      Slip(
        padding: const EdgeInsets.all(24),
        squircle: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('REQUIRED APPROVERS FOR A LARGE SPEND'), style: Grimoire.label()),
          const SizedBox(height: 8),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 1, label: T('1')),
              ButtonSegment(value: 2, label: T('2')),
              ButtonSegment(value: 3, label: T('3')),
            ],
            selected: {_requiredApprovers},
            onSelectionChanged: on ? (sel) => setState(() => _requiredApprovers = sel.first) : null,
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _payday,
            enabled: on,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: tr('PAYROLL PAYDAY (DAY OF MONTH, BLANK = LAST DAY)')),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _defaultDueDay,
            enabled: on,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: tr('DEFAULT DUE DAY FOR A NEW RENTAL')),
          ),
          const SizedBox(height: 20),
          Text(tr('WHAT MANAGER AND FINANCE CAN DO'), style: Grimoire.label()),
          const SizedBox(height: 4),
          const Observation('An owner always has everything. Approving a large expense or transfer '
              'stays owner-only no matter how this is set.'),
          const SizedBox(height: 10),
          Row(children: [
            const Expanded(flex: 3, child: SizedBox()),
            Expanded(child: Text(tr('OWNER'), style: Grimoire.label(size: 10), textAlign: TextAlign.center)),
            Expanded(child: Text(tr('MANAGER'), style: Grimoire.label(size: 10), textAlign: TextAlign.center)),
            Expanded(child: Text(tr('FINANCE'), style: Grimoire.label(size: 10), textAlign: TextAlign.center)),
          ]),
          for (final capability in kCapabilities)
            Row(children: [
              Expanded(flex: 3, child: Text(tr(_capabilityLabels[capability] ?? capability))),
              const Expanded(
                child: Checkbox(value: true, onChanged: null),
              ),
              Expanded(
                child: Checkbox(
                  value: _manager.contains(capability),
                  onChanged: on
                      ? (v) => setState(() => v == true ? _manager.add(capability) : _manager.remove(capability))
                      : null,
                ),
              ),
              Expanded(
                child: Checkbox(
                  value: _finance.contains(capability),
                  onChanged: on
                      ? (v) => setState(() => v == true ? _finance.add(capability) : _finance.remove(capability))
                      : null,
                ),
              ),
            ]),
          if (on) ...[
            const SizedBox(height: 14),
            FilledButton(onPressed: _busy ? null : _save, child: Text(tr(_busy ? 'SAVING…' : 'SAVE'))),
          ],
        ]),
      ),
    ]);
  }
}
