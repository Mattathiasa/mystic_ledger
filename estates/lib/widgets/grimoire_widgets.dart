import 'package:flutter/material.dart';

import '../models/invoice.dart';
import '../models/money.dart';
import '../models/unit.dart';
import '../l10n/l10n.dart';
import '../theme/estates_theme.dart';
import '../theme/motion.dart';

/// A small icon for what a unit is — a tile, a floor bar and its legend all
/// use the same one, so the three read as one system rather than three.
/// Lives here, not on [UnitType] itself: the data layer stays Flutter-free,
/// the same reason `shortDate`/`monthName` live in this file and not in a
/// model.
IconData unitTypeIcon(UnitType type) => switch (type) {
      UnitType.office => Icons.business_center_outlined,
      UnitType.apartment => Icons.apartment_outlined,
      UnitType.penthouse => Icons.villa_outlined,
      UnitType.terrace => Icons.deck_outlined,
      UnitType.parking => Icons.local_parking_outlined,
      UnitType.storage => Icons.inventory_2_outlined,
    };

/// A paper slip: tonal card, no border, optional slight tilt.
///
/// Tilt is for summary cards only — never put a table or a list of figures in
/// a tilted card; slanted rows of numbers are easy to misread.
class Slip extends StatelessWidget {
  const Slip({
    super.key,
    required this.child,
    this.color = Grimoire.slipLow,
    this.tiltDegrees = 0,
    this.padding = const EdgeInsets.all(20),
    this.raised = false,
    this.squircle = false,
  });

  final Widget child;
  final Color color;
  final double tiltDegrees;
  final EdgeInsetsGeometry padding;
  final bool raised;

  /// iOS's continuous corner curvature instead of a plain circular radius —
  /// reads rounder at the same number, so the radius drops a little to
  /// match today's apparent roundedness. Opt-in: every call site that
  /// doesn't pass this is pixel-identical to before.
  final bool squircle;

  @override
  Widget build(BuildContext context) {
    final card = Container(
      padding: padding,
      decoration: squircle
          ? ShapeDecoration(
              color: color,
              shape: const ContinuousRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(16))),
              shadows: raised ? Grimoire.shadow : null,
            )
          : BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(20),
              boxShadow: raised ? Grimoire.shadow : null,
            ),
      child: child,
    );
    return tiltDegrees == 0 ? card : Transform.rotate(angle: Grimoire.tilt(tiltDegrees), child: card);
  }
}

/// Lifts [child] 2px and swaps in a stronger shadow while the pointer is
/// over it — nothing on a touch device, which never fires enter/exit, so it
/// just shows the resting [Grimoire.tileShadow] always.
class HoverLift extends StatefulWidget {
  const HoverLift({super.key, required this.child, this.radius = 10});
  final Widget child;
  final double radius;

  @override
  State<HoverLift> createState() => _HoverLiftState();
}

class _HoverLiftState extends State<HoverLift> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => setState(() => _hovering = true),
        onExit: (_) => setState(() => _hovering = false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          transform: Matrix4.translationValues(0, _hovering ? -2 : 0, 0),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            boxShadow: _hovering ? Grimoire.tileShadowHover : Grimoire.tileShadow,
          ),
          child: widget.child,
        ),
      );
}

/// The gold swash behind a headline figure.
class GoldFigure extends StatelessWidget {
  const GoldFigure({
    super.key,
    required this.amount,
    this.caption,
    this.size = 34,
    this.wash = Grimoire.goldWash,
    this.ink = Grimoire.ink,
  });

  final Santim amount;
  final String? caption;
  final double size;
  final Color wash;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: Grimoire.tilt(-1),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        decoration: BoxDecoration(
          color: wash,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(14),
            topRight: Radius.circular(6),
            bottomRight: Radius.circular(16),
            bottomLeft: Radius.circular(8),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (caption != null) Text(caption!, style: Grimoire.label(color: ink)),
            Text.rich(
              TextSpan(children: [
                TextSpan(text: 'ETB ', style: Grimoire.figure(size * 0.8, color: Grimoire.gold)),
                TextSpan(text: Money.format(amount), style: Grimoire.figure(size, color: ink)),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

/// Italic "observation" with the gold rule on its left.
class Observation extends StatelessWidget {
  const Observation(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.only(left: 14),
      decoration: const BoxDecoration(border: Border(left: BorderSide(color: Grimoire.goldLeaf, width: 2))),
      child: Text(
        '"${tr(text)}"',
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              fontStyle: FontStyle.italic,
              color: Grimoire.inkSoft,
              height: 1.45,
            ),
      ),
    );
  }
}

/// Screen header: tracked label above an Epilogue title, actions on the right.
class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.eyebrow, required this.title, this.actions = const []});
  final String eyebrow;
  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 700;
    return Wrap(
      spacing: 16,
      runSpacing: 12,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr(eyebrow).toUpperCase(), style: Grimoire.label(size: 11)),
            const SizedBox(height: 4),
            Text(tr(title), style: Grimoire.display(wide ? 42 : 32)),
          ],
        ),
        if (actions.isNotEmpty) Wrap(spacing: 8, runSpacing: 8, children: actions),
      ],
    );
  }
}

/// A section's caption sitting above its card rather than inside it — iOS's
/// grouped-list convention (Settings, Mail): small and muted, never the big
/// headline a card carries internally. [SectionTitle] is untouched and still
/// used everywhere else; this is the externalized counterpart for screens
/// that opt into the iOS-style layout.
class GroupHeading extends StatelessWidget {
  const GroupHeading(this.title, {super.key, this.subtitle, this.action, this.onAction});
  final String title;

  /// A second, muted line under the title — for the cards that used to
  /// carry a title+subtitle pair inside themselves (Admin's numbered
  /// sections, Members & Audit's cards). Omitted entirely when null.
  final String? subtitle;

  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: Text(tr(title).toUpperCase(), style: Grimoire.label(size: 11))),
                if (action != null)
                  TextButton(
                    onPressed: onAction,
                    child: Text(tr(action!).toUpperCase(), style: Grimoire.label(size: 11, color: Grimoire.gold)),
                  ),
              ],
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 2),
              Text(tr(subtitle!).toUpperCase(), style: Grimoire.label(size: 9)),
            ],
          ],
        ),
      );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(child: Text(tr(title), style: Grimoire.display(22))),
        if (action != null)
          TextButton(
            onPressed: onAction,
            child: Text(tr(action!).toUpperCase(), style: Grimoire.label(size: 11, color: Grimoire.gold)),
          ),
      ],
    );
  }
}

/// Small stamped label: PAID / DUE / OVERDUE …
class Stamp extends StatelessWidget {
  const Stamp(this.text, {super.key, required this.background, required this.foreground});

  factory Stamp.forStatus(InvoiceStatus s, {String? text}) => switch (s) {
        InvoiceStatus.paid => Stamp(text ?? 'PAID', background: Grimoire.forestWash, foreground: Grimoire.onForestWash),
        InvoiceStatus.partial => Stamp(text ?? 'PARTIAL', background: Grimoire.goldWash, foreground: Grimoire.onGoldWash),
        InvoiceStatus.due => Stamp(text ?? 'DUE', background: Grimoire.goldWash, foreground: Grimoire.onGoldWash),
        InvoiceStatus.overdue => Stamp(text ?? 'OVERDUE', background: Grimoire.oxbloodWash, foreground: Grimoire.oxblood),
        InvoiceStatus.voided => Stamp(text ?? 'VOID', background: Grimoire.slipHighest, foreground: Grimoire.inkSoft),
      };

  final String text;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(6)),
      child: Text(tr(text).toUpperCase(), style: Grimoire.label(size: 10, color: foreground)),
    );
  }
}

/// KPI slip used on the Overview.
class FigureSlip extends StatelessWidget {
  const FigureSlip({
    super.key,
    required this.label,
    required this.amount,
    required this.footnote,
    this.color = Grimoire.ink,
    this.tone,
    this.tiltDegrees = 0,
    this.background = Grimoire.slipLow,
    this.squircle = false,
  });

  final String label;
  final Santim amount;
  final String footnote;
  final Color color;

  /// When given, takes over from [color] and renders through [Amount] —
  /// optional so the other screens this card is used on (Payroll, Reports)
  /// keep compiling unchanged; [tone] is the newer, meaning-based way in.
  final AmountTone? tone;

  final double tiltDegrees;
  final Color background;

  /// Forwarded to the inner [Slip] — see [Slip.squircle].
  final bool squircle;

  @override
  Widget build(BuildContext context) {
    return Slip(
      color: background,
      tiltDegrees: tiltDegrees,
      raised: true,
      squircle: squircle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr(label).toUpperCase(), style: Grimoire.label()),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: tone != null
                ? Amount(amount, tone: tone!, size: 24)
                : Text(Money.format(amount), style: Grimoire.figure(24, color: color)),
          ),
          const SizedBox(height: 10),
          Text(tr(footnote).toUpperCase(), style: Grimoire.label(size: 10, weight: FontWeight.w500)),
        ],
      ),
    );
  }
}

/// What an [Amount] means, which is what decides its colour: collected or
/// paid is positive (forest), overdue or outstanding is negative (oxblood),
/// everything else is neutral (ink) — the same three colours this app
/// already used, now named instead of picked by hand at each call site.
enum AmountTone { neutral, positive, negative }

/// Every rent, balance and total goes through this (or should), so the same
/// kind of number looks the same wherever it appears — tabular figures via
/// [Grimoire.figure], and a colour that says what the number means rather
/// than a bare styled [Text].
class Amount extends StatelessWidget {
  const Amount(
    this.santim, {
    super.key,
    this.tone = AmountTone.neutral,
    this.size = 14,
    this.weight = FontWeight.w700,
    this.exact = false,
    this.signed = false,
  });

  final Santim santim;
  final AmountTone tone;
  final double size;
  final FontWeight weight;

  /// Cents as well as the whole figure — "95,450.00" rather than "95,450".
  final bool exact;

  /// A leading +/− — for a payment, where the sign is the point.
  final bool signed;

  @override
  Widget build(BuildContext context) {
    final text = signed ? Money.signed(santim) : exact ? Money.exact(santim) : Money.format(santim);
    final color = switch (tone) {
      AmountTone.positive => Grimoire.forest,
      AmountTone.negative => Grimoire.oxblood,
      AmountTone.neutral => Grimoire.ink,
    };
    return Text(text, style: Grimoire.figure(size, color: color, weight: weight));
  }
}

/// A row inside a slip, on the parchment tone.
class LedgerRow extends StatefulWidget {
  const LedgerRow({super.key, required this.child, this.onTap, this.color = Grimoire.parchment});
  final Widget child;
  final VoidCallback? onTap;
  final Color color;

  @override
  State<LedgerRow> createState() => _LedgerRowState();
}

class _LedgerRowState extends State<LedgerRow> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: widget.color,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: widget.onTap,
        // The scale below carries "pressed" now, not a grey overlay.
        highlightColor: Colors.transparent,
        // Routes through InkWell's own gesture arena — the same one that
        // already cancels correctly on an incipient scroll drag — rather
        // than a second GestureDetector that could compete with it.
        onHighlightChanged: widget.onTap == null ? null : (held) => setState(() => _pressed = held),
        child: AnimatedScale(
          scale: _pressed ? Motion.pressScale : 1.0,
          // Rule 14, read literally: entering the pressed state is an
          // instant snap (no tween at all going down); only the release
          // eases back up. The held state itself never animates.
          duration: _pressed ? Motion.pressDownDuration : Motion.pressReleaseDuration,
          curve: Motion.exitCurve,
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12), child: widget.child),
        ),
      ),
    );
  }
}

/// Lays children in [columns] equal columns when wide, one column when narrow.
class ResponsiveGrid extends StatelessWidget {
  const ResponsiveGrid({super.key, required this.children, this.columns = 2, this.minItemWidth = 340, this.gap = 20});
  final List<Widget> children;
  final int columns;
  final double minItemWidth;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      var cols = columns;
      while (cols > 1 && (c.maxWidth - gap * (cols - 1)) / cols < minItemWidth) {
        cols--;
      }
      final w = (c.maxWidth - gap * (cols - 1)) / cols;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (final child in children) SizedBox(width: w, child: child)],
      );
    });
  }
}

String monthName(int m) => const [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December',
    ][m - 1];

String shortDate(DateTime d) => '${monthName(d.month).substring(0, 3)} ${d.day}';

/// What an invoice charges for, in a few words: a month's rent, a run of days,
/// or what was owed before the building used Estates.
String invoiceLabel(Invoice i) {
  if (i.isOpening) return tr('Opening balance');
  if (!i.isDaily) return '${monthName(i.month)} rent';
  final n = '${i.days} ${i.days == 1 ? tr('day') : tr('days')}';
  return i.days == 1 ? '${shortDate(i.from!)} · $n' : '${shortDate(i.from!)} – ${shortDate(i.to!)} · $n';
}

void showResult(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

/// Rule 8: confirms a successful action with a snackbar whose check mark
/// gives one brief pulse. Deliberately separate from [showResult], which
/// also carries validation messages and thrown-exception text — neither of
/// those is a success to confirm, so this is a per-call-site choice at a
/// handful of the clearest confirmations, not a sweep of all of them.
void showSuccess(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Row(mainAxisSize: MainAxisSize.min, children: [
      const _Pulse(child: Icon(Icons.check_circle, size: 18, color: Grimoire.forestWash)),
      const SizedBox(width: 10),
      Flexible(child: Text(message)),
    ]),
  ));
}

class _Pulse extends StatefulWidget {
  const _Pulse({required this.child});
  final Widget child;

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: Motion.pulseDuration)
    ..forward();
  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 1.0, end: Motion.pulseScale), weight: 1),
    TweenSequenceItem(tween: Tween(begin: Motion.pulseScale, end: 1.0), weight: 1),
  ]).animate(CurvedAnimation(parent: _controller, curve: Motion.moveCurve));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(scale: _scale, child: widget.child);
}

/// Rules 3/6: a list's rows fade and settle in [Motion.rowStagger] apart as
/// the screen first appears, rather than all at once. [index] is the row's
/// position in its own list — pass it straight from a `for`-loop's index,
/// uncapped; this clamps internally so a list of hundreds doesn't queue its
/// last rows seconds behind its first.
class StaggeredEntrance extends StatefulWidget {
  const StaggeredEntrance({super.key, required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  State<StaggeredEntrance> createState() => _StaggeredEntranceState();
}

class _StaggeredEntranceState extends State<StaggeredEntrance> with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: Motion.overlayEnterDuration);
  late final Animation<double> _fade = CurvedAnimation(parent: _controller, curve: Motion.enterCurve);
  late final Animation<Offset> _slide =
      Tween(begin: const Offset(0, 0.06), end: Offset.zero).animate(_fade);

  @override
  void initState() {
    super.initState();
    final delay = Motion.rowStagger * widget.index.clamp(0, Motion.maxStaggerIndex);
    Future.delayed(delay, () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _fade,
        child: SlideTransition(position: _slide, child: widget.child),
      );
}

/// Every sheet in the app goes through here instead of calling
/// `showModalBottomSheet` directly, so the house entrance/exit timing
/// (rules 1, 2, 15) lives in one place rather than repeated at each of the
/// seven call sites that used to build it by hand.
Future<R?> showGrimoireSheet<R>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isDismissible = true,
  bool enableDrag = true,
}) =>
    showModalBottomSheet<R>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Grimoire.parchment,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      sheetAnimationStyle: const AnimationStyle(
        duration: Motion.overlayEnterDuration,
        reverseDuration: Motion.overlayExitDuration,
        curve: Motion.enterCurve,
        reverseCurve: Motion.exitCurve,
      ),
      builder: builder,
    );

/// Every dialog in the app goes through here instead of calling
/// `showDialog` directly, same reason as [showGrimoireSheet]. `DialogRoute`
/// only fades by default — no scale — so rule 10 (a popover starts at 95%
/// scale and grows in) is added by wrapping the content in
/// [_GrimoireScaleIn], which rides the same `AnimationController` the
/// route's own fade already uses.
///
/// Rules 11/12 ("transition in/out from the trigger") are not implemented
/// here: a true position-anchored transition needs a `Rect` captured from
/// the specific tapped widget at each call site, not a shared default. A
/// future `Rect Function()? originRect` parameter could add that without
/// breaking any existing call site; today every dialog scales from centre.
Future<R?> showGrimoireDialog<R>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) =>
    showDialog<R>(
      context: context,
      barrierDismissible: barrierDismissible,
      animationStyle: const AnimationStyle(
        duration: Motion.overlayEnterDuration,
        reverseDuration: Motion.overlayExitDuration,
        curve: Motion.enterCurve,
        reverseCurve: Motion.exitCurve,
      ),
      builder: (c) => _GrimoireScaleIn(builder: builder),
    );

class _GrimoireScaleIn extends StatelessWidget {
  const _GrimoireScaleIn({required this.builder});
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    final animation = ModalRoute.of(context)!.animation!;
    return ScaleTransition(
      scale: Tween(begin: Motion.popoverStartScale, end: 1.0).animate(
        CurvedAnimation(parent: animation, curve: Motion.enterCurve, reverseCurve: Motion.exitCurve),
      ),
      child: Builder(builder: builder),
    );
  }
}
