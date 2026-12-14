import 'package:flutter/material.dart';

/// The Archivist's Grimoire motion language — one named constant per rule
/// in the house style, so nothing gets silently skipped. Several are
/// deliberately unused today: defined here with the reason, not invented a
/// widget just to exercise them, and not quietly dropped either.
///
/// Two curves could read as overlapping, so the line is drawn here: an
/// *entrance* ([enterCurve]) is new content appearing from nothing — a
/// sheet or dialog that didn't exist a moment ago. A *move* ([moveCurve])
/// is something already on screen changing state or position — a route
/// push/pop, a future Hero flight, a future knob stretch. Neither rule
/// names an exit curve; [exitCurve] is the honest inverse of the entrance
/// curve, not literal rule text. Rule 13 ("no bounce") isn't a value here
/// — it's a constraint kept by never giving anything in this file an
/// overshoot curve.
class Motion {
  Motion._();

  static const enterCurve = Curves.easeOut; // rule 1: entrances
  static const moveCurve = Curves.easeInOut; // rule 9: moves
  static const exitCurve = Curves.easeIn; // inferred inverse of rule 1

  /// Rule 2 is the only millisecond figure given at all ("dropdowns at
  /// 150-250ms"); treated as the general contract for any short overlay
  /// entrance — sheets and dialogs — not literally restricted to a
  /// dropdown. `DropdownButtonFormField` itself keeps Flutter's own
  /// hardcoded 300ms: there is no public override, and forking the widget
  /// to change it is disproportionate here.
  static const overlayEnterDuration = Duration(milliseconds: 220);

  /// Rule 15: exits read 20% shorter than their entrance.
  static const exitDurationFactor = 0.8;
  static const overlayExitDuration = Duration(milliseconds: 176); // 220 * 0.8

  /// Rules 3/6: stagger list rows, and settle their details, 30ms apart.
  /// Wired through [StaggeredEntrance].
  static const rowStagger = Duration(milliseconds: 30);

  /// A list of hundreds of rows staggered at 30ms each would take seconds to
  /// finish settling — rows beyond this index all start together instead of
  /// queuing further back.
  static const maxStaggerIndex = 10;

  /// Rule 4: a pressed row or button reads at 97% scale.
  static const pressScale = 0.97;

  /// Rule 14, read literally: the pressed state itself never tweens.
  /// Going down is an instant snap (zero lag between finger-down and the
  /// visual response); only the release, back to full scale, eases.
  static const pressDownDuration = Duration.zero;
  static const pressReleaseDuration = Duration(milliseconds: 120);

  /// Rule 5: a dragged knob stretches 12% along its direction of travel.
  /// Not wired anywhere yet — there is no draggable knob or slider
  /// anywhere in this app today, and none is being invented just to carry
  /// this constant.
  static const knobStretch = 1.12;

  /// Rule 8: a brief pulse confirms success. Wired through [showSuccess] —
  /// which specific confirmations earn one is a deliberate, per-call-site
  /// choice, not a blanket sweep of every `showResult` (many of those are
  /// validation errors or thrown-exception text, not a success at all).
  static const pulseScale = 1.08;
  static const pulseDuration = Duration(milliseconds: 260);

  /// Rule 10: a popover (here, a dialog) starts at 95% scale and grows
  /// in. A sliding sheet has no "scale" to start at — it starts off
  /// screen, which is its own honest equivalent — so this is wired on
  /// dialogs only.
  static const popoverStartScale = 0.95;

  // Rule 7 (arcs for object movement) and rule 20 (reuse the same layout
  // id across shared objects) have no constant of their own: both map
  // directly onto Flutter's `Hero`, which already defaults to
  // `MaterialRectArcTween` for its flight path — adopting Hero (now done at
  // a handful of row-to-sheet flows) satisfies both rules for free.
  //
  // Rule 11/12 (transition in/out from the trigger) has no constant
  // either: true position-anchoring needs a Rect captured per call site,
  // not a shared value. See showGrimoireDialog's doc comment.
  //
  // Rule 16 (overlap old and new states) comes free from staying on
  // ModalRoute-based APIs (showDialog, showModalBottomSheet,
  // Navigator.push) — Flutter already keeps the old route mounted while
  // the new one animates on top. Nothing to define.
  //
  // Rule 17 (masks for reveals/colour) and rule 18 (crossfade icons and
  // blur) are deferred: no reveal, colour-mode, or icon-toggle moment
  // exists anywhere in this app today to attach either to.
}

/// Rule 19: scrolling past an edge stretches and springs back everywhere
/// in the app, including on web/Android where Material's own default
/// doesn't bounce.
class GrimoireScrollBehavior extends MaterialScrollBehavior {
  const GrimoireScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => const BouncingScrollPhysics();
}

/// A `MaterialPageRoute` replacement carrying the house entrance/exit
/// timing (rules 1, 9, 13, 15) — `PageTransitionsTheme` can set the curve
/// for routes like this, but duration lives on the route itself and
/// Flutter's own `MaterialPageRoute` hardcodes it with no override.
class GrimoireRoute<T> extends PageRouteBuilder<T> {
  GrimoireRoute({required WidgetBuilder builder, super.fullscreenDialog = false})
      : super(
          transitionDuration: Motion.overlayEnterDuration,
          reverseTransitionDuration: Motion.overlayExitDuration,
          pageBuilder: (context, _, __) => builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) => FadeTransition(
            opacity: CurvedAnimation(parent: animation, curve: Motion.moveCurve, reverseCurve: Motion.exitCurve),
            child: child,
          ),
        );
}
