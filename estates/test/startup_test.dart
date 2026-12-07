import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/session/session.dart';

void main() {
  group('opening the sample building', () {
    test('a demo somebody asked for carries no reason', () {
      final session = BuildingSession.demo();
      expect(session.controls.demoBecause, isNull);
      expect(session.repository.isDemo, isTrue);
    });

    test('a demo nobody asked for carries why, so the banner can say so', () {
      // What main() does when Firebase was meant to start and threw. Without
      // this the two cases are indistinguishable on screen, and the only
      // other signal is a debugPrint that says nothing in release.
      final session = BuildingSession.demo(
        because: 'UnsupportedError: Firebase is not configured for Estates yet',
      );
      expect(session.controls.demoBecause, contains('not configured'));
    });

    test('the sample door hands back a way out', () {
      var exited = false;
      final session = BuildingSession.demo(onExit: () => exited = true);
      expect(session.controls.exitDemo, isNotNull);
      session.controls.exitDemo!();
      expect(exited, isTrue, reason: 'sign-in has to be reachable again');
    });
  });
}
