import 'package:flutter_test/flutter_test.dart';
import 'package:mystic_ledger_estates/theme/motion.dart';

void main() {
  group('Motion', () {
    test('an exit reads 20% shorter than its entrance (rule 15)', () {
      expect(
        Motion.overlayExitDuration,
        Duration(milliseconds: (Motion.overlayEnterDuration.inMilliseconds * Motion.exitDurationFactor).round()),
      );
    });

    test('the dropdown-range duration (rule 2) is within 150-250ms', () {
      expect(Motion.overlayEnterDuration.inMilliseconds, inInclusiveRange(150, 250));
    });

    test('a press reads at 97% scale, snapping down and easing back up (rules 4, 14)', () {
      expect(Motion.pressScale, 0.97);
      expect(Motion.pressDownDuration, Duration.zero, reason: 'the held state itself never tweens');
      expect(Motion.pressReleaseDuration, greaterThan(Duration.zero));
    });

    test('a popover starts smaller and grows in (rule 10)', () {
      expect(Motion.popoverStartScale, lessThan(1.0));
    });

    test('a pulse grows and settles back (rule 8)', () {
      expect(Motion.pulseScale, greaterThan(1.0));
      expect(Motion.pulseDuration, greaterThan(Duration.zero));
    });

    test('a knob stretch is defined, even though nothing uses it yet', () {
      expect(Motion.knobStretch, greaterThan(1.0));
    });

    test('a long list staggers only its first few rows, so the rest never queue seconds behind', () {
      expect(Motion.maxStaggerIndex, greaterThan(0));
      expect(Motion.rowStagger * Motion.maxStaggerIndex, lessThan(const Duration(seconds: 1)));
    });
  });
}
