import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../domain/accounts.dart';
import '../domain/reports.dart';
import '../l10n/l10n.dart';
import '../widgets/ethiopian_date_field.dart';
import '../models/account.dart';
import '../models/money.dart';
import '../models/transfer.dart';
import '../state/estates_state.dart';
import '../theme/estates_theme.dart';
import '../widgets/account_picker.dart';
import '../widgets/grimoire_widgets.dart';
import '../widgets/responsive.dart';
import 'shell.dart';

/// Where the building's money sits, what moved, and whether it agrees with
/// the bank. Every member reads the same figures; finance and owners record.
class AccountsScreen extends StatefulWidget {
  const AccountsScreen({super.key});

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  String? _showing;

  static const _words = [
    'No', 'One', 'Two', 'Three', 'Four', 'Five',
    'Six', 'Seven', 'Eight', 'Nine', 'Ten',
  ];

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EstatesState>();
    if (!s.ready) return const Center(child: CircularProgressIndicator());

    final accounts = s.accounts;
    // "The Two Vaults" in the design — counted from what the building really
    // has, so it never claims two when there is one.
    final title = accounts.length < _words.length
        ? 'The ${_words[accounts.length]} Vaults'
        : 'The Vaults';
    final showing = accounts.any((a) => a.id == _showing) ? _showing! : (accounts.firstOrNull?.id ?? '');

    return CustomScrollView(
      slivers: [
        SliverAppBar.large(
          pinned: true,
          backgroundColor: Grimoire.appBar,
          foregroundColor: Grimoire.ink,
          title: Text(tr(accounts.length == 1 ? 'The Vault' : title),
              maxLines: 1, overflow: TextOverflow.ellipsis),
          titleTextStyle: Grimoire.display(isCompact(context) ? 22 : 28),
          toolbarTextStyle: Grimoire.display(18),
          actions: [
            AdaptiveActions(actions: [
              if (accounts.isNotEmpty && s.can('export'))
                AdaptiveAction(
                  label: tr('Copy the statement'),
                  wide: OutlinedButton(onPressed: () => _export(context, s, showing), child: const T('STATEMENT EXPORT')),
                  onSelected: () => _export(context, s, showing),
                ),
              if (s.can('transfers-enter') && accounts.length >= 2)
                AdaptiveAction(
                  label: tr('Move money'),
                  wide: FilledButton(
                    onPressed: () => _showMoveMoney(context, s),
                    child: const T('⇄ MOVE MONEY'),
                  ),
                  onSelected: () => _showMoveMoney(context, s),
                ),
            ]),
          ],
        ),
        SliverPadding(
          padding: pageCritical(context),
          sliver: SliverList.list(children: [
            Text(tr('As of today · ${shortDate(s.today)} · ETB').toUpperCase(), style: Grimoire.label(size: 11)),
            const SizedBox(height: 18),
            if (accounts.isEmpty)
              _NoAccounts(canManage: s.can('accounts-edit') && s.canOpen('Admin'))
            else ...[
              const Observation('Every owner sees the same balance. No one person holds the only copy.'),
              const SizedBox(height: 20),
              ResponsiveGrid(minItemWidth: 300, children: [
                for (final a in accounts) _AccountCard(account: a, state: s),
              ]),
              const SizedBox(height: 26),
              Wrap(spacing: 28, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
                GoldFigure(amount: s.totalInAccounts, size: 30),
                Text(tr('in all accounts'), style: Grimoire.label(size: 10)),
              ]),
              const SizedBox(height: 26),
              // A pending transfer moves nothing, so without this it would be
              // invisible: not in any balance and not in the movements table.
              if (s.pendingTransfers.isNotEmpty) ...[
                _PendingTransfers(state: s),
                const SizedBox(height: 26),
              ],
              _Movements(
                state: s,
                showing: showing,
                onPick: (id) => setState(() => _showing = id),
              ),
              const SizedBox(height: 20),
              if (s.can('bank-check')) _BankCheck(state: s, initialAccountId: showing),
            ],
          ]),
        ),
      ],
    );
  }

  Future<void> _export(BuildContext context, EstatesState s, String showing) async {
    await Clipboard.setData(ClipboardData(text: accountStatementCsv(s.movementsFor(showing))));
    if (context.mounted) showResult(context, 'Statement copied — paste into Excel or Google Sheets');
  }

  Future<void> _showMoveMoney(BuildContext context, EstatesState s) => showGrimoireSheet<void>(
        context: context,
        builder: (_) => ChangeNotifierProvider<EstatesState>.value(
          value: s,
          child: const _MoveMoneySheet(),
        ),
      );
}

class _NoAccounts extends StatelessWidget {
  const _NoAccounts({required this.canManage});
  final bool canManage;

  @override
  Widget build(BuildContext context) => Slip(
        padding: const EdgeInsets.all(24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          T('No accounts yet', style: Grimoire.display(20)),
          const SizedBox(height: 8),
          const T('Rent has to land somewhere and bills have to come from somewhere. '
              'An owner adds the bank accounts and cash boxes in Admin, with what each held '
              'on the day the ledger starts.'),
          if (canManage) ...[
            const SizedBox(height: 14),
            FilledButton(
              onPressed: () => EstatesShell.goTo(context, 'Admin'),
              child: const T('SET UP ACCOUNTS'),
            ),
          ],
        ]),
      );
}

/// One vault: what it holds, when it last agreed with the bank, what came in
/// and went out this month, and anything set aside.
class _AccountCard extends StatelessWidget {
  const _AccountCard({required this.account, required this.state});

  final Account account;
  final EstatesState state;

  @override
  Widget build(BuildContext context) {
    final balance = state.balanceFor(account.id);
    final last = state.lastCheckFor(account.id);
    final inM = state.monthInFor(account.id);
    final outM = state.monthOutFor(account.id);
    final left = unreserved(account, balance);

    // Current accounts carry the gold wash, savings the forest one — the
    // colours the design gives them.
    final wash = switch (account.type) {
      AccountType.current => Grimoire.goldWash,
      AccountType.savings => Grimoire.forestWash,
      AccountType.cash => Grimoire.slipHigh,
    };
    final on = switch (account.type) {
      AccountType.current => Grimoire.onGoldWash,
      AccountType.savings => Grimoire.onForestWash,
      AccountType.cash => Grimoire.inkSoft,
    };

    return Slip(
      color: wash,
      padding: EdgeInsets.all(isCompact(context) ? 16 : 22),
      squircle: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Text(
              [tr(account.type.cardLabel), if (account.subtitle.isNotEmpty) account.subtitle]
                  .join(' · ')
                  .toUpperCase(),
              style: Grimoire.label(size: 9, color: on),
            ),
          ),
          if (last != null)
            Stamp(
              last.matches ? 'MATCHED ${shortDate(last.checkedOn)}' : 'GAP ${shortDate(last.checkedOn)}',
              background: last.matches ? Grimoire.forestWash : Grimoire.oxbloodWash,
              foreground: last.matches ? Grimoire.onForestWash : Grimoire.oxblood,
            ),
        ]),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('ETB ', style: Grimoire.figure(16, color: on)),
          // A big balance and a narrow phone: shrink the figure, never clip it.
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.bottomLeft,
              child: Text(
                Money.format(balance),
                style: Grimoire.figure(30, color: balance < 0 ? Grimoire.oxblood : Grimoire.ink),
              ),
            ),
          ),
        ]),
        if (account.purpose.trim().isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(account.purpose, style: Grimoire.figure(12, color: on)),
        ],
        const SizedBox(height: 14),
        Row(children: [
          Expanded(
            child: _Mini(label: 'IN · ${monthName(state.today.month).substring(0, 3).toUpperCase()}', amount: inM, color: on),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: _Mini(label: 'OUT · ${monthName(state.today.month).substring(0, 3).toUpperCase()}', amount: outM, color: on),
          ),
        ]),
        if (account.earmarks.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(tr('SET ASIDE FOR'), style: Grimoire.label(size: 9, color: on)),
          const SizedBox(height: 6),
          for (final e in account.earmarks)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Row(children: [
                Expanded(child: Text(e.label, style: Grimoire.figure(12, color: on))),
                Text(Money.format(e.amount), style: Grimoire.figure(12, color: on)),
              ]),
            ),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: Text(tr('Unreserved'), style: Grimoire.label(size: 9, color: on))),
            Text(
              Money.format(left),
              style: Grimoire.figure(14, color: left < 0 ? Grimoire.oxblood : Grimoire.ink),
            ),
          ]),
          if (left < 0)
            Text(
              tr('The set-aside amounts promise more than this account holds.'),
              style: Grimoire.figure(11, color: Grimoire.oxblood),
            ),
        ],
      ]),
    );
  }
}

class _Mini extends StatelessWidget {
  const _Mini({required this.label, required this.amount, required this.color});
  final String label;
  final Santim amount;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr(label), style: Grimoire.label(size: 9, color: color), maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(Money.format(amount), style: Grimoire.figure(16), maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      );
}

/// The WHEN · WHAT · IN · OUT · BALANCE table, one account at a time.
class _Movements extends StatelessWidget {
  const _Movements({required this.state, required this.showing, required this.onPick});

  final EstatesState state;
  final String showing;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final rows = state.movementsFor(showing).reversed.toList();
    final account = state.accountById(showing);

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      GroupHeading(account == null ? 'Movements' : '${tr(account.type.cardLabel)} · ${tr('Movements')}'),
      const SizedBox(height: 8),
      Slip(
        color: Grimoire.slip,
        padding: const EdgeInsets.all(24),
        squircle: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final a in state.accounts)
              ChoiceChip(
                label: Text(tr(a.type.label)),
                selected: a.id == showing,
                showCheckmark: false,
                onSelected: (_) => onPick(a.id),
              ),
          ]),
          const SizedBox(height: 14),
          if (rows.isEmpty)
            const T('Nothing has moved through this account yet.')
          else ...[
            Row(children: [
              SizedBox(width: 86, child: Text(tr('WHEN'), style: Grimoire.label(size: 9))),
              Expanded(child: Text(tr('WHAT'), style: Grimoire.label(size: 9))),
              SizedBox(width: 92, child: Text(tr('IN'), textAlign: TextAlign.right, style: Grimoire.label(size: 9))),
              SizedBox(width: 92, child: Text(tr('OUT'), textAlign: TextAlign.right, style: Grimoire.label(size: 9))),
              SizedBox(width: 104, child: Text(tr('BALANCE'), textAlign: TextAlign.right, style: Grimoire.label(size: 9))),
            ]),
            const SizedBox(height: 8),
            for (final (i, m) in rows.take(40).indexed) StaggeredEntrance(index: i, child: _MovementRow(movement: m)),
            if (rows.length > 40)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${rows.length - 40} ${tr('older entries not shown')}',
                  style: Grimoire.label(size: 9),
                ),
              ),
          ],
        ]),
      ),
    ]);
  }
}

class _MovementRow extends StatelessWidget {
  const _MovementRow({required this.movement});
  final AccountMovement movement;

  @override
  Widget build(BuildContext context) {
    final m = movement;
    // A bank check and a reversal are the two rows a reader should notice.
    final tone = switch (m.kind) {
      MovementKind.check => Grimoire.forestWash,
      MovementKind.reversal => Grimoire.oxbloodWash,
      _ => Grimoire.parchment,
    };
    return LedgerRow(
      color: tone,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 86,
          child: Text(shortDate(m.at).toUpperCase(), style: Grimoire.label(size: 9)),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(m.what, style: Grimoire.figure(13)),
            if (m.note.isNotEmpty)
              Text(m.note, style: Grimoire.label(size: 9, weight: FontWeight.w500)),
          ]),
        ),
        SizedBox(
          width: 92,
          child: Text(
            m.inAmount == 0 ? '' : Money.format(m.inAmount),
            textAlign: TextAlign.right,
            style: Grimoire.figure(13, color: Grimoire.forest),
          ),
        ),
        SizedBox(
          width: 92,
          child: Text(
            m.outAmount == 0 ? '' : Money.format(m.outAmount),
            textAlign: TextAlign.right,
            style: Grimoire.figure(13, color: Grimoire.oxblood),
          ),
        ),
        SizedBox(
          width: 104,
          child: Text(
            Money.format(m.balanceAfter),
            textAlign: TextAlign.right,
            style: Grimoire.figure(13),
          ),
        ),
      ]),
    );
  }
}

/// "Check Against the Bank" — type what the statement says and the ledger
/// shows the gap. Saving it records the check; it never moves money.
class _BankCheck extends StatefulWidget {
  const _BankCheck({required this.state, required this.initialAccountId});

  final EstatesState state;
  final String initialAccountId;

  @override
  State<_BankCheck> createState() => _BankCheckState();
}

class _BankCheckState extends State<_BankCheck> {
  final _bank = TextEditingController();
  final _note = TextEditingController();
  late String _accountId = widget.initialAccountId;
  late DateTime _on = widget.state.today;
  bool _busy = false;

  @override
  void dispose() {
    _bank.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final bank = Money.parse(_bank.text) ?? (_bank.text.trim() == '0' ? 0 : null);
    if (bank == null) {
      showResult(context, 'Type what the bank statement says.');
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.state.recordReconciliation(
        accountId: _accountId,
        bankSays: bank,
        checkedOn: _on,
        note: _note.text,
      );
      if (mounted) {
        _bank.clear();
        _note.clear();
        showSuccess(context, 'Check saved to the audit scroll');
      }
    } catch (e) {
      if (mounted) showResult(context, e is ArgumentError ? '${e.message}' : '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final ledger = s.balanceFor(_accountId, asOf: _on);
    final typed = Money.parse(_bank.text) ?? (_bank.text.trim() == '0' ? 0 : null);
    final gap = typed == null ? null : typed - ledger;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const GroupHeading('Check Against the Bank'),
      const SizedBox(height: 8),
      Slip(
        padding: const EdgeInsets.all(24),
        squircle: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const T('Type what the bank statement or app says. The ledger shows any gap '
            'and keeps the check in the audit scroll.'),
        const SizedBox(height: 16),
        ResponsiveGrid(minItemWidth: 220, gap: 12, children: [
          AccountPicker(
            accounts: s.accounts,
            value: _accountId,
            onChanged: (v) => setState(() => _accountId = v),
          ),
          TextField(
            controller: _bank,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: '${tr('BANK SAYS ON')} ${shortDate(_on).toUpperCase()}',
            ),
          ),
        ]),
        const SizedBox(height: 10),
        TextButton.icon(
          onPressed: () async {
            final d = await pickDate(context, initial: _on);
            if (d != null && mounted) setState(() => _on = d);
          },
          icon: const Icon(Icons.event_outlined, size: 18),
          label: Text('${tr('Statement date')}: ${shortDate(_on)}'),
        ),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Ledger says'), style: Grimoire.label(size: 9)),
              Text(Money.format(ledger), style: Grimoire.figure(20)),
            ]),
          ),
          if (gap != null)
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(tr('Gap'), style: Grimoire.label(size: 9)),
              Text(
                gap == 0 ? tr('None') : Money.signed(gap),
                style: Grimoire.figure(20, color: gap == 0 ? Grimoire.forest : Grimoire.oxblood),
              ),
            ]),
        ]),
        if (gap != null && gap != 0) ...[
          const SizedBox(height: 6),
          const T('Often a bank fee or a payment not yet recorded. Add it, or save the gap with a note.'),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _note,
          decoration: InputDecoration(labelText: tr('NOTE (OPTIONAL)')),
        ),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: _busy || s.accounts.isEmpty ? null : _save,
          child: Text(tr(_busy ? 'SAVING…' : 'SAVE THE CHECK')),
        ),
        ]),
      ),
    ]);
  }
}

/// "Move Money" — between the building's own accounts, with a reason.
class _MoveMoneySheet extends StatefulWidget {
  const _MoveMoneySheet();

  @override
  State<_MoveMoneySheet> createState() => _MoveMoneySheetState();
}

class _MoveMoneySheetState extends State<_MoveMoneySheet> {
  final _amount = TextEditingController();
  final _reason = TextEditingController();
  String? _from;
  String? _to;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save(EstatesState s) async {
    final amount = Money.parse(_amount.text);
    if (amount == null) {
      setState(() => _error = 'How much is moving?');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await s.recordTransfer(
        fromAccountId: _from ?? '',
        toAccountId: _to ?? '',
        amount: amount,
        reason: _reason.text,
        movedOn: s.today,
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(SnackBar(content: Text('${Money.format(amount)} moved')));
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e is ArgumentError ? '${e.message}' : '$e';
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EstatesState>();
    final from = _from ?? s.accounts.firstOrNull?.id;
    final to = _to ?? s.accounts.where((a) => a.id != from).firstOrNull?.id;
    final amount = Money.parse(_amount.text);
    final threshold = s.building?.approvalThreshold ?? 0;
    final big = amount != null && threshold > 0 && amount >= threshold;

    return Padding(
      padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          T('Move Money', style: Grimoire.display(24)),
          const SizedBox(height: 16),
          AccountPicker(
            accounts: s.accounts,
            value: from,
            label: 'FROM',
            exclude: to,
            onChanged: (v) => setState(() => _from = v),
          ),
          const SizedBox(height: 12),
          AccountPicker(
            accounts: s.accounts,
            value: to,
            label: 'TO',
            exclude: from,
            onChanged: (v) => setState(() => _to = v),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _amount,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: tr('AMOUNT')),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reason,
            decoration: InputDecoration(labelText: tr('REASON')),
          ),
          if (threshold > 0) ...[
            const SizedBox(height: 10),
            Text(
              '${tr('Over')} ${Money.format(threshold)} ${tr("needs a second owner's approval.")}',
              style: Grimoire.figure(12, color: big ? Grimoire.oxblood : Grimoire.inkSoft),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(tr(_error!), style: Grimoire.figure(13, color: Grimoire.oxblood)),
          ],
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _busy
                ? null
                : () {
                    _from = from;
                    _to = to;
                    _save(s);
                  },
            child: Text(tr(_busy ? 'MOVING…' : 'MOVE THE MONEY')),
          ),
        ]),
      ),
    );
  }
}

/// Transfers waiting on owners. They have moved nothing yet, so they appear
/// here rather than in a balance or the movements table.
class _PendingTransfers extends StatelessWidget {
  const _PendingTransfers({required this.state});

  final EstatesState state;

  Future<void> _decide(BuildContext context, Transfer t, bool approve) async {
    try {
      await state.decideTransfer(t, approve: approve);
      if (context.mounted) {
        showResult(context, approve ? 'Approved' : 'Rejected');
      }
    } catch (e) {
      if (context.mounted) showResult(context, e is ArgumentError ? '${e.message}' : '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final pending = state.pendingTransfers;
    return Slip(
      color: Grimoire.goldWash,
      padding: const EdgeInsets.all(22),
      squircle: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          '${pending.length} ${tr(pending.length == 1 ? 'move waiting on owners' : 'moves waiting on owners')}',
          style: Grimoire.label(size: 10, color: Grimoire.onGoldWash),
        ),
        const SizedBox(height: 4),
        const T('Nothing has moved yet. Two different owners have to agree.'),
        const SizedBox(height: 12),
        for (final t in pending) ...[
          _PendingTransferRow(
            transfer: t,
            state: state,
            onDecide: (approve) => _decide(context, t, approve),
          ),
          const SizedBox(height: 6),
        ],
      ]),
    );
  }
}

class _PendingTransferRow extends StatelessWidget {
  const _PendingTransferRow({
    required this.transfer,
    required this.state,
    required this.onDecide,
  });

  final Transfer transfer;
  final EstatesState state;
  final ValueChanged<bool> onDecide;

  @override
  Widget build(BuildContext context) {
    final t = transfer;
    final short = state.approvalsStillNeededForTransfer(t);
    final mine = state.hasApprovedTransfer(t);
    return LedgerRow(
      color: Colors.transparent,
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              '${state.accountName(t.fromAccountId)} → ${state.accountName(t.toAccountId)}',
              style: Grimoire.figure(13),
            ),
            Text(
              [
                t.reason,
                if (t.approvals.isNotEmpty)
                  '${tr('approved by')} ${t.approvals.values.map((a) => a.name).join(', ')}',
                if (short > 0) '${tr('needs')} $short ${tr('more')}',
              ].join(' · '),
              style: Grimoire.label(size: 9),
            ),
          ]),
        ),
        Text(Money.format(t.amount), style: Grimoire.figure(15)),
        if (state.canApprove) ...[
          const SizedBox(width: 10),
          if (!mine)
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Grimoire.forest),
              onPressed: () => onDecide(true),
              child: const T('APPROVE'),
            )
          else
            T('WAITING FOR ANOTHER OWNER', style: Grimoire.label(size: 9, color: Grimoire.onGoldWash)),
          const SizedBox(width: 6),
          TextButton(onPressed: () => onDecide(false), child: const T('REJECT')),
        ],
      ]),
    );
  }
}
