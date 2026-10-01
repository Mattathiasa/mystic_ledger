import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger/services/first_run_scan.dart';

void main() {
  group('boundedFirstScan', () {
    test('returns the scan result when it finishes in time', () async {
      expect(await boundedFirstScan(() async => 7), 7);
    });

    test('passes through 0 (nothing found) and -1 (no inbox access)', () async {
      expect(await boundedFirstScan(() async => 0), 0);
      expect(await boundedFirstScan(() async => -1), -1);
    });

    test('a throwing scan resolves to -1 instead of failing onboarding',
        () async {
      expect(await boundedFirstScan(() async => throw StateError('boom')), -1);
    });

    test('a scan that never finishes is abandoned after the timeout', () async {
      final never = Completer<int>();
      final result = await boundedFirstScan(
        () => never.future,
        timeout: const Duration(milliseconds: 20),
      );
      expect(result, -1);
    });

    test('a late result after the timeout does not throw', () async {
      final late = Completer<int>();
      final result = await boundedFirstScan(
        () => late.future,
        timeout: const Duration(milliseconds: 20),
      );
      expect(result, -1);
      late.complete(3); // the background scan finishing later is harmless
      await Future<void>.delayed(Duration.zero);
    });
  });
}
