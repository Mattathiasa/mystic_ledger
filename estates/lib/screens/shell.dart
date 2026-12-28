import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../session/session.dart';
import '../services/local_alerts.dart';
import '../services/push.dart';
import '../state/estates_state.dart';
import '../state/platform_session.dart';
import '../theme/estates_theme.dart';
import '../widgets/grimoire_widgets.dart';
import '../widgets/responsive.dart';
import 'accounts_screen.dart';
import 'admin_screen.dart';
import 'expenses_screen.dart';
import 'invoices_screen.dart';
import 'members_screen.dart';
import 'overview_screen.dart';
import 'payroll_screen.dart';
import 'platform_screen.dart';
import 'reports_screen.dart';
import 'tax_screen.dart';
import 'units_screen.dart';

class _Dest {
  const _Dest(this.label, this.icon, this.builder);
  final String label;
  final IconData icon;
  final Widget Function() builder;
}

final _baseDestinations = <_Dest>[
  _Dest('Overview', Icons.auto_stories_outlined, () => const OverviewScreen()),
  _Dest('Floors & Units', Icons.apartment_outlined, () => const UnitsScreen()),
  _Dest('Rent & Invoices', Icons.receipt_long_outlined, () => const InvoicesScreen()),
  _Dest('Bank Accounts', Icons.account_balance_wallet_outlined, () => const AccountsScreen()),
  _Dest('Expenses', Icons.payments_outlined, () => const ExpensesScreen()),
  _Dest('Payroll', Icons.badge_outlined, () => const PayrollScreen()),
  _Dest('Tax Center', Icons.account_balance_outlined, () => const TaxScreen()),
  _Dest('Reports', Icons.summarize_outlined, () => const ReportsScreen()),
  _Dest('Members & Audit', Icons.group_outlined, () => const MembersScreen()),
  _Dest('Admin', Icons.tune_outlined, () => const AdminScreen()),
];

/// Navigation shell. Wide screens (stakeholders on a laptop) get the sidebar
/// from the web designs; phones (finance staff) get the bottom bar from the
/// mobile designs, with Tax and Members in the drawer.
class EstatesShell extends StatefulWidget {
  const EstatesShell({super.key});

  /// Lets any screen jump to another tab, e.g. "All invoices →".
  static void goTo(BuildContext context, String label) =>
      context.findAncestorStateOfType<_EstatesShellState>()?.select(label);

  @override
  State<EstatesShell> createState() => _EstatesShellState();
}

class _EstatesShellState extends State<EstatesShell> with WidgetsBindingObserver {
  /// The label of the page being shown. A label and not a position, because
  /// which pages there are depends on who is looking.
  String? _page;
  StreamSubscription<String>? _syncErrors;
  StreamSubscription<String>? _alertTaps;
  StreamSubscription<String>? _pushTaps;
  bool _askedToNotify = false;
  bool _pushStarted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncErrors ??= context.read<EstatesState>().repo.syncErrors.listen((message) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 8)),
      );
    });
    _alertTaps ??= LocalAlerts.instance.onTap.listen(_openWhatTheAlertNames);
    _pushTaps ??= Push.instance.onTap.listen(_openWhatTheAlertNames);
    _startPush();
  }

  /// Registers this device, once, and only for a real building: the sample
  /// building has nobody to notify and no Firestore document to register
  /// against. A build with no server URL does nothing at all.
  Future<void> _startPush() async {
    if (_pushStarted || !Push.instance.configured) return;
    final state = context.read<EstatesState>();
    if (state.repo.isDemo) return;
    _pushStarted = true;
    await Push.instance.start();
  }

  /// Re-arm whenever the app comes back: the schedule is only ever as current
  /// as the last time somebody looked at the ledger, and ids are stable so
  /// this replaces rather than duplicates.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _armAlerts();
  }

  /// A phone shows the sample building's reminders as readily as a real
  /// one's, which would be a lie on somebody's lock screen — so the demo
  /// schedules nothing.
  Future<void> _armAlerts() async {
    if (!LocalAlerts.instance.supported || !mounted) return;
    final state = context.read<EstatesState>();
    if (state.repo.isDemo || !state.ready) return;
    if (!_askedToNotify) {
      _askedToNotify = true;
      await LocalAlerts.instance.askPermission();
    }
    await LocalAlerts.instance.arm(state.scheduledAlerts);
  }

  /// Opens the screen an alert was about. The key's prefix is the routing.
  void _openWhatTheAlertNames(String key) {
    if (!mounted) return;
    final where = switch (key.split(':').first) {
      'rent' || 'invoices' => 'Rent & Invoices',
      'deadline' => 'Tax Center',
      'lease' => 'Floors & Units',
      // A push carries the screen the server named, with no colon in it.
      'expenses' => 'Expenses',
      'accounts' => 'Bank Accounts',
      _ => 'Overview',
    };
    select(where);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _syncErrors?.cancel();
    _alertTaps?.cancel();
    _pushTaps?.cancel();
    super.dispose();
  }

  void select(String label) {
    if (_destinations.any((d) => d.label == label)) {
      setState(() => _page = label);
    } else {
      showResult(context, tr('That page is closed to your role. Ask an owner.'));
    }
  }

  /// The pages this member's roles may open, plus the platform desk for the
  /// one account holding the superAdmin claim.
  List<_Dest> get _destinations => [
        for (final d in _baseDestinations)
          if (context.read<EstatesState>().canOpen(d.label)) d,
        if (context.read<PlatformSession>().isSuperAdmin)
          _Dest('Platform', Icons.admin_panel_settings_outlined, () => const PlatformScreen()),
      ];

  @override
  Widget build(BuildContext context) {
    final state = context.watch<EstatesState>();
    final loadError = state.loadError;
    if (loadError != null && !state.accessReady) return _LoadProblem(error: loadError);
    if (state.ready && !_askedToNotify) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _armAlerts());
    }
    final wide = MediaQuery.sizeOf(context).width >= 900;
    // Nobody knows yet which pages are open, so show none of them.
    if (!state.accessReady) {
      return const Scaffold(body: Center(child: CircularProgressIndicator(color: Grimoire.gold)));
    }
    final destinations = _destinations;
    // The page may have been closed to them while they were on it.
    final found = destinations.indexWhere((d) => d.label == _page);
    final index = found < 0 ? 0 : found;
    final body = destinations.isEmpty
        ? const _NothingOpen()
        : KeyedSubtree(key: ValueKey(destinations[index].label), child: destinations[index].builder());

    final Widget banner = state.repo.isDemo ? const _DemoBanner() : const _OfflineBanner();

    if (wide) {
      return Scaffold(
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Sidebar(destinations: destinations, index: index, onSelect: (i) => select(destinations[i].label)),
            Expanded(child: Column(children: [banner, Expanded(child: body)])),
          ],
        ),
      );
    }

    // Phone: up to four tabs at the bottom, the rest in the drawer.
    final myRoles = state.me?.orderedRoles ?? const <MemberRole>[];
    final tabs = [
      for (final t in _tabs)
        if (state.canOpen(t.page)) t,
    ];
    final tab = destinations.isEmpty ? -1 : tabs.indexWhere((t) => t.page == destinations[index].label);
    return Scaffold(
      appBar: AppBar(
        title: T('Clarion', style: Grimoire.display(21)),
        actions: [
          // The drawer carries the language switch and the full seal, so a
          // phone's app bar keeps only one role stamp and stays on one line.
          if (!isCompact(context)) const LanguageButton(color: Grimoire.gold),
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                for (final (i, r) in (isCompact(context) ? myRoles.take(1) : myRoles).indexed) ...[
                  if (i > 0) const SizedBox(width: 4),
                  _RoleStamp(role: r),
                ],
              ]),
            ),
          ),
        ],
      ),
      drawer: Drawer(
        backgroundColor: Grimoire.nav,
        child: SafeArea(
          child: _Sidebar(
            destinations: destinations,
            index: index,
            onSelect: (i) {
              Navigator.of(context).pop();
              select(destinations[i].label);
            },
          ),
        ),
      ),
      body: Column(children: [banner, Expanded(child: body)]),
      // A bar needs two tabs to be a choice; with fewer, the drawer does.
      bottomNavigationBar: tabs.length < 2
          ? null
          : NavigationBar(
              backgroundColor: Grimoire.nav,
              indicatorColor: Grimoire.goldWash,
              selectedIndex: tab < 0 ? 0 : tab,
              onDestinationSelected: (i) => select(tabs[i].page),
              destinations: [
                for (final t in tabs) NavigationDestination(icon: Icon(t.icon), label: tr(t.label)),
              ],
            ),
    );
  }
}

/// The phone's tabs: the page each opens, and the shorter name it wears.
const _tabs = [
  (page: 'Overview', label: 'Today', icon: Icons.auto_stories_outlined),
  (page: 'Floors & Units', label: 'Units', icon: Icons.apartment_outlined),
  (page: 'Rent & Invoices', label: 'Ledger', icon: Icons.receipt_long_outlined),
  (page: 'Expenses', label: 'Expenses', icon: Icons.payments_outlined),
];

/// For a member whose every page an owner has closed.
class _NothingOpen extends StatelessWidget {
  const _NothingOpen();

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            T('No page is open to your role', style: Grimoire.display(26), textAlign: TextAlign.center),
            const SizedBox(height: 10),
            const T('An owner chooses what each role sees, in Admin. Ask one to open a page for you.',
                textAlign: TextAlign.center),
          ]),
        ),
      );
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.destinations, required this.index, required this.onSelect});
  final List<_Dest> destinations;
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<EstatesState>();
    return Container(
      width: 248,
      color: Grimoire.nav,
      padding: const EdgeInsets.fromLTRB(16, 28, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                T('Clarion', style: Grimoire.display(24)),
                const SizedBox(height: 2),
                Text(
                  'PROFILE · ${(state.building?.name ?? '').toUpperCase()}',
                  style: Grimoire.label(size: 11, color: Grimoire.gold),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          for (var i = 0; i < destinations.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Material(
                color: i == index ? Grimoire.goldWash : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onSelect(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(children: [
                      Icon(destinations[i].icon, size: 20, color: i == index ? Grimoire.onGoldWash : Grimoire.inkSoft),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          tr(destinations[i].label),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: i == index ? FontWeight.w700 : FontWeight.w600,
                            color: i == index ? Grimoire.onGoldWash : Grimoire.inkSoft,
                          ),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          const Spacer(),
          Transform.rotate(
            angle: Grimoire.tilt(-1),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Grimoire.slipHigh, borderRadius: BorderRadius.circular(14)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  T('YOUR SEAL', style: Grimoire.label(color: Grimoire.gold)),
                  const SizedBox(height: 4),
                  Text(
                    '${state.me?.name ?? '—'} · '
                    '${state.me == null ? '—' : state.me!.orderedRoles.map((r) => tr(r.label)).join(' + ')}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (state.me != null)
                    Text(state.me!.orderedRoles.map(_roleLine).join(' · '),
                        style: const TextStyle(fontSize: 12, color: Grimoire.inkSoft)),
                ],
              ),
            ),
          ),
          const _SessionButton(),
          const LanguageButton(color: Grimoire.gold),
        ],
      ),
    );
  }
}

/// "Sign out" in real mode, "Leave sample" when the demo was opened from the
/// sign-in screen, nothing when the app runs without Firebase.
class _SessionButton extends StatelessWidget {
  const _SessionButton();

  @override
  Widget build(BuildContext context) {
    final controls = context.read<SessionControls>();
    final signOut = controls.signOut;
    final exitDemo = controls.exitDemo;
    final switchBuilding = controls.switchBuilding;
    if (signOut == null && exitDemo == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Only shown to somebody who actually holds more than one key.
        if (switchBuilding != null)
          TextButton.icon(
            onPressed: switchBuilding,
            icon: const Icon(Icons.swap_horiz, size: 18),
            label: Text(tr('SWITCH BUILDING'), style: Grimoire.label(size: 11, color: Grimoire.gold)),
          ),
        TextButton.icon(
          onPressed: signOut != null ? () => signOut() : exitDemo,
          icon: const Icon(Icons.logout, size: 18),
          label: Text(tr(signOut != null ? 'SIGN OUT' : 'LEAVE SAMPLE'), style: Grimoire.label(size: 11, color: Grimoire.gold)),
        ),
      ]),
    );
  }
}

/// Shown when the building's data can't be read (e.g. the member was removed).
class _LoadProblem extends StatelessWidget {
  const _LoadProblem({required this.error});
  final Object error;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              T('The ledger is closed to you', style: Grimoire.display(28), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              Text(
                '$error'.contains('permission-denied')
                    ? 'You are no longer a member of this building, or your role was changed. Ask an owner.'
                    : 'Could not load the building: $error',
                textAlign: TextAlign.center,
              ),
              if (context.read<SessionControls>().forgetBuilding != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: FilledButton(
                    onPressed: () => context.read<SessionControls>().forgetBuilding!(),
                    child: const T('JOIN OR OPEN ANOTHER BUILDING'),
                  ),
                ),
              const _SessionButton(),
            ]),
          ),
        ),
      ),
    );
  }
}

String _roleLine(MemberRole r) => switch (r) {
      MemberRole.owner => 'Sees all, approves, manages members',
      MemberRole.manager => 'May run rent, invoices and payments',
      MemberRole.finance => 'May record and reverse entries',
    };

class _RoleStamp extends StatelessWidget {
  const _RoleStamp({required this.role});
  final MemberRole role;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (role) {
      MemberRole.owner => (Grimoire.goldWash, Grimoire.onGoldWash),
      MemberRole.manager => (Grimoire.slipHighest, Grimoire.inkSoft),
      MemberRole.finance => (Grimoire.forestWash, Grimoire.onForestWash),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(tr(role.label).toUpperCase(), style: Grimoire.label(size: 9, color: fg)),
    );
  }
}

/// Shown while the device has no network. Entries still save locally and
/// sync when the connection returns.
class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<ConnectivityResult>>(
      stream: Connectivity().onConnectivityChanged,
      builder: (context, snap) {
        final results = snap.data;
        final offline = results != null && results.every((r) => r == ConnectivityResult.none);
        if (!offline) return const SizedBox.shrink();
        return Container(
          width: double.infinity,
          color: Grimoire.ink,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Text(
            'OFFLINE · ENTRIES ARE SAVED ON THIS DEVICE AND WILL SYNC WHEN YOU RECONNECT',
            style: Grimoire.label(size: 10, color: Grimoire.parchment),
            textAlign: TextAlign.center,
          ),
        );
      },
    );
  }
}

/// The strip above the sample building.
///
/// Two different situations wear this banner, and they must not look alike: a
/// demo somebody asked for, and a real deployment whose Firebase did not
/// start. The second one says so, in red, with what went wrong — otherwise a
/// misconfigured release is indistinguishable from the demo, and the only
/// other signal is a debugPrint nobody sees.
class _DemoBanner extends StatelessWidget {
  const _DemoBanner();

  @override
  Widget build(BuildContext context) {
    final problem = context.watch<SessionControls>().demoBecause;
    final broken = problem != null;
    return Container(
      width: double.infinity,
      color: broken ? Grimoire.oxbloodWash : Grimoire.goldWash,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Column(children: [
        Text(
          broken
              ? tr('FIREBASE DID NOT START · SHOWING THE SAMPLE BUILDING')
              : tr('SAMPLE BUILDING · NOTHING YOU DO IS SAVED'),
          style: Grimoire.label(size: 10, color: broken ? Grimoire.oxblood : Grimoire.onGoldWash),
          textAlign: TextAlign.center,
        ),
        if (broken)
          Text(
            problem,
            style: Grimoire.figure(11, color: Grimoire.oxblood, weight: FontWeight.w500),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
      ]),
    );
  }
}
