import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/data/demo_repository.dart';
import 'package:mystic_ledger_estates/domain/setup_progress.dart';
import 'package:mystic_ledger_estates/domain/tax_rules.dart';
import 'package:mystic_ledger_estates/models/approval.dart';
import 'package:mystic_ledger_estates/models/building.dart';
import 'package:mystic_ledger_estates/models/money.dart';
import 'package:mystic_ledger_estates/models/opening_seal.dart';
import 'package:mystic_ledger_estates/state/estates_state.dart';

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  final today = DateTime(2026, 12, 15);

  /// A sample building with everything the seal needs in place.
  Future<EstatesState> ready() async {
    final repo = DemoEstatesRepository(today: today);
    final s = EstatesState(repo, clock: () => today);
    await _settle();
    await _settle();

    final owners = s.members.where((m) => m.roles.contains(MemberRole.owner)).toList();
    await s.updateBuildingDetails(
      name: 'The Tower',
      city: 'Addis Ababa',
      vatRegistered: true,
      approvalThreshold: Money.birr(30000),
      tin: '0012345678',
      goLiveDate: DateTime(2026, 7, 8),
    );
    await _settle();
    await s.setOwnership(OwnershipType.company, const []);
    await _settle();
    await s.setShares([
      Share(uid: owners.first.uid, bps: 6000),
      Share(uid: owners[1].uid, bps: 4000),
    ]);
    await _settle();
    await s.setTaxRules(TaxRules.ethiopia2025);
    await _settle();
    // Give the current account a balance on the start date, so the seal has
    // something to lock.
    await s.saveAccount(
      s.accounts.first.copyWith(openingBalance: Money.birr(250000)),
      isNew: false,
    );
    await _settle();
    return s;
  }

  group('sealing the opening position', () {
    test('it takes two different owners, and the first one alone does not seal it', () async {
      final s = await ready();
      expect(canSealOpening(s.setupSteps), isTrue);
      expect(s.sealConfirmationsLeft, OpeningSeal.required);

      await s.sealOpening();
      await _settle();
      expect(s.seal, isNotNull);
      expect(s.seal!.sealed, isFalse, reason: 'one owner is not two');
      expect(s.sealConfirmationsLeft, 1);
      expect(s.setupSteps.last.state, SetupState.inProgress);

      // The same owner cannot count twice.
      expect(() => s.sealOpening(), throwsArgumentError);

      // A second owner finishes it.
      s.actAs('mekides');
      await s.sealOpening();
      await _settle();
      expect(s.seal!.sealed, isTrue);
      expect(s.seal!.confirmedByNames, hasLength(2));
      expect(s.sealConfirmationsLeft, 0);
      expect(s.setupSteps.last.state, SetupState.done);
      expect(canSealOpening(s.setupSteps), isFalse);
      expect(() => s.sealOpening(), throwsArgumentError);
    });

    test('it writes to the audit scroll, naming both owners when it seals', () async {
      final s = await ready();
      await s.sealOpening();
      await _settle();
      final first = s.audit.firstWhere((e) => e.kind.name == 'seal');
      expect(first.summary, contains('waiting for a second owner'));

      s.actAs('mekides');
      await s.sealOpening();
      await _settle();
      final sealed = s.audit.where((e) => e.kind.name == 'seal' && e.summary.contains('sealed'));
      expect(sealed, hasLength(1));
      expect(sealed.first.summary, contains('and'));
      expect(sealed.first.ref, 'seal/opening');
    });

    test('finance cannot seal it', () async {
      final s = await ready();
      s.actAs('netsanet');
      expect(s.myRoles, {MemberRole.finance});
      expect(() => s.sealOpening(), throwsA(isA<StateError>()));
    });

    test('a building with something still needed cannot seal', () async {
      final repo = DemoEstatesRepository(today: today);
      final s = EstatesState(repo, clock: () => today);
      await _settle();
      await _settle();
      // The demo leaves the building's own details blank on purpose.
      expect(canSealOpening(s.setupSteps), isFalse);
      expect(() => s.sealOpening(), throwsArgumentError);
    });

    test('the seal round-trips through its map', () {
      final seal = OpeningSeal(
        approvals: {
          'a': Approval(name: 'An owner', at: DateTime(2026, 12, 1)),
          'b': Approval(name: 'Another owner', at: DateTime(2026, 12, 2)),
        },
        sealedAt: DateTime(2026, 12, 2),
      );
      final back = OpeningSeal.fromMap(seal.toMap());
      expect(back.sealed, isTrue);
      expect(back.confirmedBy('a'), isTrue);
      expect(back.confirmedBy('c'), isFalse);
      expect(back.confirmedByNames, ['An owner', 'Another owner'], reason: 'in the order they confirmed');
      expect(back.confirmationsLeft, 0);
      expect(const OpeningSeal().confirmationsLeft, OpeningSeal.required);
    });
  });

  group('what the seal locks', () {
    Future<EstatesState> sealed() async {
      final s = await ready();
      await s.sealOpening();
      await _settle();
      s.actAs('mekides');
      await s.sealOpening();
      await _settle();
      s.actAs('tizita');
      expect(s.seal!.sealed, isTrue);
      return s;
    }

    test('the start date cannot move, but other settings still can', () async {
      final s = await sealed();
      expect(
        () => s.updateBuildingDetails(
          name: 'The Tower',
          city: 'Addis Ababa',
          vatRegistered: true,
          approvalThreshold: Money.birr(30000),
          tin: '0012345678',
          goLiveDate: DateTime(2026, 8, 1),
        ),
        throwsArgumentError,
      );
      await s.updateBuildingDetails(
        name: 'The Tower Renamed',
        city: 'Addis Ababa',
        vatRegistered: true,
        approvalThreshold: Money.birr(40000),
        tin: '0012345678',
        goLiveDate: DateTime(2026, 7, 8),
      );
      await _settle();
      expect(s.building!.name, 'The Tower Renamed');
    });

    test('what an account held on the start date is frozen', () async {
      final s = await sealed();
      final a = s.accounts.first;
      expect(
        () => s.saveAccount(a.copyWith(openingBalance: Money.birr(999999)), isNew: false),
        throwsArgumentError,
      );
      // Everything else about the account still changes.
      await s.saveAccount(a.copyWith(purpose: 'Rent in, bills out, reserves'), isNew: false);
      await _settle();
      expect(s.accounts.first.purpose, contains('reserves'));
      expect(s.accounts.first.openingBalance, a.openingBalance);
    });

    test('no new opening balance can be recorded against a tenant', () async {
      final s = await sealed();
      final lease = s.leases.firstWhere((l) => !s.hasOpeningBalance(l.id));
      expect(() => s.addOpeningBalance(lease, Money.birr(5000)), throwsArgumentError);
    });
  });

  group('the backup', () {
    test('holds every collection, with amounts left in santim', () async {
      final s = await ready();
      final json = s.backup();
      final doc = jsonDecode(json) as Map<String, Object?>;

      expect(doc['backup'], isA<Map<String, Object?>>());
      expect((doc['backup']! as Map)['format'], 1);
      for (final key in [
        'building', 'members', 'units', 'leases', 'invoices', 'payments', 'expenses',
        'accounts', 'transfers', 'reconciliations', 'staff', 'payruns', 'deadlines', 'audit',
      ]) {
        expect(doc.containsKey(key), isTrue, reason: key);
      }
      expect(doc['units'], hasLength(s.units.length));
      expect(doc['staff'], hasLength(s.staff.length));

      // Every row carries its id, so the copy can be read back by a person.
      final units = (doc['units']! as List).cast<Map<String, Object?>>();
      expect(units.first['id'], isNotEmpty);

      // Santim, not birr: the account that holds 250,000 birr reads 25000000.
      final accounts = (doc['accounts']! as List).cast<Map<String, Object?>>();
      expect(accounts.first['openingBalance'], 25000000);
    });

    test('dates come out as ISO-8601, so the file reads anywhere', () async {
      final s = await ready();
      final doc = jsonDecode(s.backup()) as Map<String, Object?>;
      final building = doc['building']! as Map<String, Object?>;
      expect(building['goLiveDate'], '2026-07-08T00:00:00.000');
      expect((doc['backup']! as Map)['takenAt'], startsWith('2026-12-15'));
    });

    test('the counts line says what was copied', () async {
      final s = await ready();
      final json = s.backup();
      final counts = s.backupCounts(json);
      expect(counts.characters, json.length);
      expect(counts.rows['units'], s.units.length);
      expect(counts.total, greaterThan(s.units.length));
      expect(counts.summary, contains('units'));
      expect(counts.rows['transfers'], 0);
      expect(counts.summary, isNot(contains('transfers')), reason: 'empty collections are left out');
    });
  });
}
