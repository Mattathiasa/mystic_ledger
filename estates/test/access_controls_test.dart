import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/data/demo_repository.dart';
import 'package:mystic_ledger_estates/l10n/am.dart';
import 'package:mystic_ledger_estates/models/audit_entry.dart';
import 'package:mystic_ledger_estates/models/building_policy.dart';
import 'package:mystic_ledger_estates/screens/shell.dart';
import 'package:mystic_ledger_estates/session/session.dart';
import 'package:mystic_ledger_estates/state/estates_state.dart';
import 'package:mystic_ledger_estates/theme/estates_theme.dart';
import 'package:mystic_ledger_estates/widgets/permissions_matrix.dart';
import 'package:provider/provider.dart';

const _all = [...kPageControls, ...kActionControls];
AccessControl _c(String id) => _all.firstWhere((c) => c.id == id);

Future<EstatesState> _demo() async {
  final s = EstatesState(DemoEstatesRepository());
  addTearDown(s.dispose);
  await _settle();
  return s;
}

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  group('what an older saved policy means', () {
    test('every page stays open, and a broad permission still covers all its parts', () {
      final p = BuildingPolicy.fromMap(const {
        'financeCapabilities': ['payments', 'settings'],
        'managerCapabilities': ['leases'],
      });
      for (final c in kPageControls) {
        expect(p.grants(MemberRole.finance, c.id), isTrue, reason: c.id);
        expect(p.grants(MemberRole.manager, c.id), isTrue, reason: c.id);
      }
      for (final c in kActionControls.where((c) => c.parent != null)) {
        expect(p.grants(MemberRole.finance, c.id), {'payments', 'settings'}.contains(c.parent), reason: c.id);
        expect(p.grants(MemberRole.manager, c.id), c.parent == 'leases', reason: c.id);
      }
    });
  });

  test('switching any one row changes that row and no other', () {
    for (final start in [<String>{}, {'payments', 'leases'}, {...kCapabilities}]) {
      for (final c in _all) {
        for (final on in [true, false]) {
          final (caps, off) = withAccess(start, const {}, c, on);
          expect(kCapabilities.toSet().containsAll(caps), isTrue);
          expect(kBlockable.containsAll(off), isTrue);
          for (final other in _all) {
            expect(
              accessAllows(caps, off, other.id),
              other.id == c.id ? on : accessAllows(start, const {}, other.id),
              reason: '${c.id} → $on, seen at ${other.id}, from $start',
            );
          }
        }
      }
    }
  });

  test('the blocked lists survive storage', () {
    const p = BuildingPolicy(financeBlocked: {'page-tax'}, managerBlocked: {'export', 'units-edit'});
    final back = BuildingPolicy.fromMap(p.toMap());
    expect(back.financeBlocked, {'page-tax'});
    expect(back.managerBlocked, {'export', 'units-edit'});
  });

  test('firestore.rules allows exactly the ids the app can write', () {
    final rules = File('firestore.rules').readAsStringSync();
    final body = rules.substring(rules.indexOf('function blockedListOk'));
    final list = body.substring(body.indexOf('hasOnly(['), body.indexOf('])'));
    final ids = {for (final m in RegExp("'([a-z-]+)'").allMatches(list)) m.group(1)!};
    expect(ids, kBlockable);
  });

  test('every row of the matrix has an Amharic name', () {
    for (final label in [for (final c in _all) c.label, ...kOwnerOnlyActions]) {
      expect(amharic[label], isNotNull, reason: label);
    }
  });

  group('in the sample building', () {
    test('closing Payroll empties the salaries for finance, and reopening brings them back', () async {
      final s = await _demo();
      expect(s.staff, isNotEmpty);
      await s.updatePolicy(financeBlocked: {'page-payroll'}, summary: 'test');
      expect(s.staff, isNotEmpty, reason: 'the owner still sees them');

      s.actAs('netsanet');
      await _settle();
      expect(s.staff, isEmpty);
      expect(s.payRuns, isEmpty);
      expect(s.audit, isNotEmpty);
      expect(s.audit.where((e) => e.kind == AuditKind.payroll), isEmpty);
      final last = DateTime(s.today.year, s.today.month - 1);
      expect(s.returnsFor(last.year, last.month).last.how, contains('closed to your role'));
      expect(s.backup, throwsStateError, reason: 'it would be missing the payroll without saying so');

      s.actAs('tizita');
      await _settle();
      expect(s.staff, isNotEmpty);
      expect(s.payRuns, isNotEmpty);
    });

    test('one part of a permission can be taken away on its own', () async {
      final s = await _demo();
      await s.updatePolicy(financeBlocked: {'payments-reverse'}, summary: 'test');
      s.actAs('netsanet');
      expect(s.can('payments-record'), isTrue);
      expect(() => s.reversePayment(s.payments.first, 'x'), throwsStateError);
    });

    test('an unknown id is refused', () async {
      final s = await _demo();
      expect(() => s.updatePolicy(financeBlocked: {'made-up'}, summary: 'test'), throwsArgumentError);
    });
  });

  group('on screen', () {
    Future<EstatesState> pump(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(theme: Grimoire.theme(), home: BuildingSession.demo()));
      await tester.pump(const Duration(milliseconds: 300));
      return tester.element(find.byType(EstatesShell)).read<EstatesState>();
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    testWidgets('a closed page leaves the sidebar, and whoever is on it is moved off', (tester) async {
      final s = await pump(tester, const Size(1400, 1000));
      EstatesShell.goTo(tester.element(find.byType(CustomScrollView).first), 'Reports');
      await settle(tester);
      expect(find.text('Export for the Accountant', skipOffstage: false), findsWidgets);

      await s.updatePolicy(financeBlocked: {'page-reports'}, summary: 'test');
      s.actAs('netsanet');
      await settle(tester);
      expect(find.text('Reports'), findsNothing);
      expect(find.text('Tax Center'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('every page draws for finance with everything taken away', (tester) async {
      for (final size in [const Size(1400, 1000), const Size(390, 844)]) {
        final s = await pump(tester, size);
        await s.updatePolicy(
          financeCapabilities: const {},
          financeBlocked: {for (final id in kBlockable) if (!id.startsWith('page-')) id},
          summary: 'test',
        );
        s.actAs('netsanet');
        for (final page in kPageControls) {
          EstatesShell.goTo(tester.element(find.byType(CustomScrollView).first), page.label);
          await settle(tester);
          expect(tester.takeException(), isNull, reason: '${page.label} at $size');
        }
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('with no page open it says so', (tester) async {
      final s = await pump(tester, const Size(390, 844));
      await s.updatePolicy(financeBlocked: {for (final c in kPageControls) c.id}, summary: 'test');
      s.actAs('netsanet');
      await settle(tester);
      expect(find.text('No page is open to your role'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets("the phone's Expenses tab opens Expenses", (tester) async {
      await pump(tester, const Size(390, 844));
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Expenses')));
      await settle(tester);
      expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 3);
      expect(find.text('The Vault'), findsNothing);
    });

    testWidgets('ticking a box changes that box for that role', (tester) async {
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      var policy = const BuildingPolicy();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (_, set) => PermissionsMatrix(policy: policy, onChanged: (p) => set(() => policy = p)),
            ),
          ),
        ),
      ));
      await tester.tap(find.byKey(const ValueKey('finance:page-tax')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('manager:units-edit')));
      await tester.pump();
      expect(policy.grants(MemberRole.finance, 'page-tax'), isFalse);
      expect(policy.grants(MemberRole.manager, 'page-tax'), isTrue);
      expect(policy.grants(MemberRole.manager, 'units-edit'), isTrue);
      expect(policy.grants(MemberRole.manager, 'accounts-edit'), isFalse);
      expect(accessAllows(policy.managerCapabilities, policy.managerBlocked, _c('units-edit').id), isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
