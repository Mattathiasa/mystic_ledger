import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/session/session.dart';
import 'package:mystic_ledger_estates/theme/estates_theme.dart';

/// `main.dart` opens the sample building directly when Firebase will not
/// start, with no auth gate around it. The shell asks for the platform flag
/// on every build, so the session itself must provide it — this shipped
/// broken once as "Provider not found" in the console.
void main() {
  testWidgets('a session opened without the auth gate finds every provider', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: Grimoire.theme(),
      home: BuildingSession.demo(),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });
}
