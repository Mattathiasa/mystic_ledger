import 'package:flutter/material.dart';

import '../models/invoice.dart';
import '../models/money.dart';
import '../l10n/l10n.dart';
import '../theme/estates_theme.dart';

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
  });

  final Widget child;
  final Color color;
  final double tiltDegrees;
  final EdgeInsetsGeometry padding;
  final bool raised;

  @override
  Widget build(BuildContext context) {
    final card = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(20),
        boxShadow: raised ? Grimoire.shadow : null,
      ),
      child: child,
    );
    return tiltDegrees == 0 ? card : Transform.rotate(angle: Grimoire.tilt(tiltDegrees), child: card);
  }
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
    this.tiltDegrees = 0,
    this.background = Grimoire.slipLow,
  });

  final String label;
  final Santim amount;
  final String footnote;
  final Color color;
  final double tiltDegrees;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Slip(
      color: background,
      tiltDegrees: tiltDegrees,
      raised: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr(label).toUpperCase(), style: Grimoire.label()),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(Money.format(amount), style: Grimoire.figure(24, color: color)),
          ),
          const SizedBox(height: 10),
          Text(tr(footnote).toUpperCase(), style: Grimoire.label(size: 10, weight: FontWeight.w500)),
        ],
      ),
    );
  }
}

/// A row inside a slip, on the parchment tone.
class LedgerRow extends StatelessWidget {
  const LedgerRow({super.key, required this.child, this.onTap, this.color = Grimoire.parchment});
  final Widget child;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12), child: child),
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

void showResult(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}
