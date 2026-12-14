import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/domain/shares.dart';
import 'package:mystic_ledger_estates/models/building.dart';
import 'package:mystic_ledger_estates/models/member.dart';
import 'package:mystic_ledger_estates/models/money.dart';

void main() {
  // The five TAMSS names. The demo building carries them too, but it seeds no
  // shares: a split is entered through Admin and read back from `members`,
  // because one that did not make 100% would put wrong figures in front of
  // stakeholders.
  const names = ['Tizita', 'Almaz', 'Mekides', 'Samuel', 'Sintayehu'];

  List<Share> even() => [for (var i = 0; i < 5; i++) Share(uid: 'u$i', bps: 2000)];

  List<Member> owners({int count = 5, MemberRole role = MemberRole.owner}) => [
        for (var i = 0; i < count; i++)
          Member(uid: 'u$i', name: names[i], email: 'u$i@x.et', roles: {role}),
      ];

  group('validation', () {
    test('an empty list is fine — nothing is set at the start', () {
      expect(sharesProblem(const []), isNull);
    });

    test('five equal shares make 100%', () {
      expect(sharesTotalBps(even()), 10000);
      expect(sharesProblem(even()), isNull);
    });

    test('a total other than 100% is refused, and says what it came to', () {
      final short = [...even()]..removeLast();
      expect(sharesProblem(short), contains('80%'));
      final over = [...even(), const Share(uid: 'u9', bps: 500)];
      expect(sharesProblem(over), contains('105%'));
    });

    test('uneven thirds must be made to total exactly 100%', () {
      expect(sharesProblem(const [
        Share(uid: 'a', bps: 3333),
        Share(uid: 'b', bps: 3333),
        Share(uid: 'c', bps: 3333),
      ]), isNotNull);
      expect(sharesProblem(const [
        Share(uid: 'a', bps: 3334),
        Share(uid: 'b', bps: 3333),
        Share(uid: 'c', bps: 3333),
      ]), isNull);
    });

    test('a zero share, a duplicate holder and too many holders are refused', () {
      expect(sharesProblem(const [Share(uid: 'a', bps: 10000), Share(uid: 'b', bps: 0)]), isNotNull);
      expect(
        sharesProblem(const [Share(uid: 'a', bps: 5000), Share(uid: 'a', bps: 5000)]),
        contains('two shares'),
      );
      expect(
        sharesProblem([for (var i = 0; i <= maxShareholders; i++) Share(uid: 'u$i', bps: 10000 ~/ (maxShareholders + 1))]),
        contains('at most'),
      );
    });

    test('a share must belong to an owner member when members are known', () {
      expect(sharesProblem(even(), members: owners()), isNull);
      expect(
        sharesProblem(even(), members: owners(role: MemberRole.finance)),
        contains('must be an owner'),
      );
      expect(
        sharesProblem(even(), members: owners(count: 4)),
        contains('not a member'),
      );
    });
  });

  group('splitting the net', () {
    test('five equal shares of a round net', () {
      final parts = splitNet(Money.birr(100000), even());
      expect(parts, hasLength(5));
      expect(parts.every((p) => p.amount == Money.birr(20000)), isTrue);
    });

    test('the parts always add up to the net exactly', () {
      // 100 birr over uneven thirds: 33.34 + 33.33 + 33.33 must be 100.00,
      // never 99.99 or 100.01.
      const thirds = [
        Share(uid: 'a', bps: 3334),
        Share(uid: 'b', bps: 3333),
        Share(uid: 'c', bps: 3333),
      ];
      for (final net in [1, 99, 100, 10000, 799880, 123457]) {
        final parts = splitNet(net, thirds);
        expect(parts.fold<int>(0, (s, p) => s + p.amount), net, reason: 'net $net');
      }
    });

    test('a negative net (a loss) splits too, and still reconciles', () {
      final parts = splitNet(-Money.birr(1234), even());
      expect(parts.fold<int>(0, (s, p) => s + p.amount), -Money.birr(1234));
    });

    test('broken shares split to nothing, so no screen shows a bad figure', () {
      final short = [...even()]..removeLast();
      expect(splitNet(Money.birr(100000), short), isEmpty);
      expect(splitNet(Money.birr(100000), const []), isEmpty);
    });
  });

  group('formatBps', () {
    test('writes basis points the way people write a percentage', () {
      expect(formatBps(10000), '100%');
      expect(formatBps(2000), '20%');
      expect(formatBps(3333), '33.33%');
      expect(formatBps(3350), '33.5%');
      expect(formatBps(0), '0%');
    });
  });
}
