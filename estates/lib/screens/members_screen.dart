import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../models/audit_entry.dart';
import '../state/estates_state.dart';
import '../theme/estates_theme.dart';
import '../widgets/grimoire_widgets.dart';
import '../widgets/responsive.dart';

class MembersScreen extends StatelessWidget {
  const MembersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EstatesState>();
    final members = [...s.members]..sort((a, b) => a.primary.index.compareTo(b.primary.index));

    return CustomScrollView(
      slivers: [
        SliverAppBar.large(
          pinned: true,
          backgroundColor: Grimoire.appBar,
          foregroundColor: Grimoire.ink,
          title: Text(tr('Members & Archives'), maxLines: 1, overflow: TextOverflow.ellipsis),
          titleTextStyle: Grimoire.display(isCompact(context) ? 22 : 28),
          toolbarTextStyle: Grimoire.display(18),
        ),
        SliverPadding(
          padding: pageCritical(context),
          sliver: SliverList.list(children: [
            Text(tr('Who holds a key · what they did').toUpperCase(), style: Grimoire.label(size: 11)),
            const SizedBox(height: 22),
            const ResponsiveGrid(columns: 3, minItemWidth: 220, gap: 18, children: [
              _RoleCard(
                role: 'Owner',
                title: 'Holds the seal',
                body: 'Sees everything, approves large expenses, sets ownership and tax settings, manages members.',
                color: Grimoire.goldWash,
                ink: Grimoire.onGoldWash,
                tilt: -0.6,
              ),
              _RoleCard(
                role: 'Building Manager',
                title: 'Runs the day-to-day',
                body: 'Records rent, invoices and expenses. Cannot approve a large spend, seal the ledger or change settings.',
                color: Grimoire.slipHigh,
                ink: Grimoire.inkSoft,
                tilt: -0.4,
              ),
              _RoleCard(
                role: 'Finance',
                title: 'Keeps the ledger',
                body: 'Records payments and expenses, issues invoices, files reversals. Cannot delete anything.',
                color: Grimoire.forestWash,
                ink: Grimoire.onForestWash,
                tilt: 0.5,
              ),
            ]),
            const SizedBox(height: 24),
            ResponsiveGrid(children: [
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const GroupHeading('Members'),
                const SizedBox(height: 8),
                Slip(
                  padding: const EdgeInsets.all(24),
                  squircle: true,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (s.repo.isDemo) ...[
                      T('SAMPLE BUILDING · TAP A MEMBER TO VIEW THE APP AS THEM', style: Grimoire.label(size: 9, color: Grimoire.gold)),
                      const SizedBox(height: 14),
                    ],
                    for (final m in members) ...[
                      LedgerRow(
                        color: m.uid == s.repo.currentUid ? Grimoire.goldWash : Grimoire.parchment,
                        onTap: s.repo.isDemo ? () => s.actAs(m.uid) : null,
                        child: Row(children: [
                          Container(
                            width: 40,
                            height: 40,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: Grimoire.slipHighest, borderRadius: BorderRadius.circular(12)),
                            child: Text(m.name.isEmpty ? '?' : m.name[0], style: Grimoire.display(18, color: Grimoire.gold)),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(m.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                              Text(m.note.isEmpty ? m.email : m.note,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12, color: Grimoire.inkSoft)),
                              // A phone cannot fit three role stamps beside the
                              // name, so they go under it.
                              if (isCompact(context))
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Wrap(spacing: 4, runSpacing: 4, children: [
                                    for (final r in m.orderedRoles) _roleStamp(r),
                                  ]),
                                ),
                            ]),
                          ),
                          if (!isCompact(context))
                            Row(mainAxisSize: MainAxisSize.min, children: [
                              for (final (i, r) in m.orderedRoles.indexed) ...[
                                if (i > 0) const SizedBox(width: 4),
                                _roleStamp(r),
                              ],
                            ]),
                          if (s.canManage && m.uid != s.repo.currentUid) _MemberMenu(member: m),
                          if (s.repo.isDemo) ...[
                            const SizedBox(width: 4),
                            const Icon(Icons.chevron_right, size: 16, color: Grimoire.outline),
                          ],
                        ]),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (s.canManage)
                      TextButton(
                        onPressed: () => _invite(context, s),
                        child: const T('+ INVITE MEMBER'),
                      ),
                  ]),
                ),
              ]),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const GroupHeading('The Audit Scroll', subtitle: 'Write-once · nothing here can be edited'),
                const SizedBox(height: 8),
                Slip(
                  color: Grimoire.slip,
                  padding: const EdgeInsets.all(24),
                  squircle: true,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final (i, e) in s.audit.take(60).indexed) ...[
                      StaggeredEntrance(index: i, child: _AuditRow(entry: e)),
                      const SizedBox(height: 8),
                    ],
                  ]),
                ),
              ]),
            ]),
          ]),
        ),
      ],
    );
  }

  Future<void> _invite(BuildContext context, EstatesState s) async {
    final roles = <MemberRole>{MemberRole.finance};
    final note = TextEditingController();
    final go = await showGrimoireDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setLocal) => AlertDialog(
          backgroundColor: Grimoire.parchment,
          title: T('Invite a Member', style: Grimoire.display(24)),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            T('ROLES', style: Grimoire.label()),
            const SizedBox(height: 6),
            Wrap(spacing: 6, children: [
              for (final r in MemberRole.values)
                ChoiceChip(
                  label: Text(tr(r.label)),
                  selected: roles.contains(r),
                  showCheckmark: false,
                  onSelected: (v) => setLocal(() {
                    if (v) {
                      roles.add(r);
                    } else if (roles.length > 1) {
                      roles.remove(r);
                    }
                  }),
                ),
            ]),
            const SizedBox(height: 12),
            TextField(
              controller: note,
              decoration: InputDecoration(labelText: tr('NOTE (E.G. "30% SHARE", "ACCOUNTANT")')),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const T('CREATE CODE')),
          ],
        ),
      ),
    );
    final noteText = note.text;
    note.dispose();
    if (go != true || !context.mounted) return;
    try {
      final invite = await s.createInvite(roles, note: noteText);
      if (!context.mounted) return;
      await showGrimoireDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: Grimoire.parchment,
          title: T('Share this Code', style: Grimoire.display(24)),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            SelectableText(invite.pretty, style: Grimoire.figure(30)),
            const SizedBox(height: 8),
            Text(
              'Joins as ${invite.roleLabel}. Works once, until ${shortDate(invite.expiresAt)}. '
              'They sign in to Estates, choose "Join with an invite code" and type it.',
            ),
          ]),
          actions: [
            TextButton(
              onPressed: () => Clipboard.setData(ClipboardData(text: invite.pretty)),
              child: const T('COPY'),
            ),
            FilledButton(onPressed: () => Navigator.pop(c), child: const T('DONE')),
          ],
        ),
      );
    } catch (e) {
      if (context.mounted) showResult(context, 'Could not create the invite: $e');
    }
  }

  Widget _roleStamp(MemberRole r) => switch (r) {
        MemberRole.owner => const Stamp('Owner', background: Grimoire.goldWash, foreground: Grimoire.onGoldWash),
        MemberRole.manager => const Stamp('Building Manager', background: Grimoire.slipHighest, foreground: Grimoire.inkSoft),
        MemberRole.finance => const Stamp('Finance', background: Grimoire.forestWash, foreground: Grimoire.onForestWash),
      };
}

class _MemberMenu extends StatelessWidget {
  const _MemberMenu({required this.member});
  final Member member;

  @override
  Widget build(BuildContext context) {
    final s = context.read<EstatesState>();
    return PopupMenuButton<String>(
      tooltip: 'Change ${member.name}',
      icon: const Icon(Icons.more_vert, color: Grimoire.inkSoft),
      onSelected: (choice) async {
        try {
          if (choice == 'roles') {
            final chosen = {...member.roles};
            final ok = await showGrimoireDialog<bool>(
              context: context,
              builder: (c) => StatefulBuilder(
                builder: (c, setLocal) => AlertDialog(
                  backgroundColor: Grimoire.parchment,
                  title: Text('Change ${member.name}’s roles'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    for (final r in MemberRole.values)
                      CheckboxListTile(
                        value: chosen.contains(r),
                        title: Text(tr(r.label)),
                        controlAffinity: ListTileControlAffinity.leading,
                        onChanged: chosen.length == 1 && chosen.contains(r)
                            ? null
                            : (v) => setLocal(() => v == true ? chosen.add(r) : chosen.remove(r)),
                      ),
                  ]),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
                    FilledButton(
                      onPressed: chosen.isEmpty ? null : () => Navigator.pop(c, true),
                      child: const T('SAVE'),
                    ),
                  ],
                ),
              ),
            );
            if (ok == true) await s.changeRoles(member, chosen);
          } else if (choice == 'remove') {
            final ok = await showGrimoireDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                title: Text('Remove ${member.name}?'),
                content: const T('They lose access at once. Their past entries stay in the ledger and the audit scroll.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c, false), child: const T('Cancel')),
                  FilledButton(onPressed: () => Navigator.pop(c, true), child: const T('REMOVE')),
                ],
              ),
            );
            if (ok == true) await s.removeMember(member);
          }
        } catch (e) {
          if (context.mounted) showResult(context, '$e');
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'roles', child: T('Change roles…')),
        const PopupMenuItem(value: 'remove', child: T('Remove from building')),
      ],
    );
  }
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.role,
    required this.title,
    required this.body,
    required this.color,
    required this.ink,
    required this.tilt,
  });
  final String role, title, body;
  final Color color, ink;
  final double tilt;

  @override
  Widget build(BuildContext context) {
    return Slip(
      color: color,
      tiltDegrees: tilt,
      raised: true,
      squircle: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr(role).toUpperCase(), style: Grimoire.label(color: ink)),
        const SizedBox(height: 6),
        Text(tr(title), style: Grimoire.display(20)),
        const SizedBox(height: 6),
        Text(tr(body), style: TextStyle(fontSize: 13, color: ink)),
      ]),
    );
  }
}

class _AuditRow extends StatelessWidget {
  const _AuditRow({required this.entry});
  final AuditEntry entry;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (entry.kind) {
      AuditKind.payment => (Grimoire.forestWash, Grimoire.onForestWash),
      AuditKind.expense => (Grimoire.oxbloodWash, Grimoire.oxblood),
      AuditKind.reversal => (Grimoire.ink, Grimoire.parchment),
      AuditKind.approval => (Grimoire.goldWash, Grimoire.onGoldWash),
      AuditKind.transfer => (Grimoire.goldWash, Grimoire.onGoldWash),
      AuditKind.reconciliation => (Grimoire.forestWash, Grimoire.onForestWash),
      AuditKind.payroll => (Grimoire.goldWash, Grimoire.onGoldWash),
      AuditKind.seal => (Grimoire.ink, Grimoire.parchment),
      AuditKind.invoice || AuditKind.member || AuditKind.setting || AuditKind.lease => (Grimoire.slipHighest, Grimoire.inkSoft),
    };
    final t = entry.at;
    final time = '${shortDate(t).toUpperCase()} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return LedgerRow(
      color: Colors.transparent,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 92, child: Padding(padding: const EdgeInsets.only(top: 2), child: Text(time, style: Grimoire.label(size: 10)))),
        Expanded(
          child: Text.rich(TextSpan(children: [
            TextSpan(text: entry.actorName, style: const TextStyle(fontWeight: FontWeight.w700)),
            TextSpan(text: ' ${entry.summary}'),
          ])),
        ),
        const SizedBox(width: 8),
        Stamp(entry.kind.name, background: bg, foreground: fg),
      ]),
    );
  }
}
