import 'package:flutter/material.dart';

/// Widths the screens switch at. A phone is smaller than [compact]; a tablet
/// or a laptop sits between [compact] and [wide]; the sidebar only appears at
/// [wide]. These match the shell's own 900 breakpoint.
const double kCompact = 600;
const double kWide = 900;

/// True on a phone. Screens stack, shrink their padding and turn button rows
/// into icon buttons or a menu.
bool isCompact(BuildContext context) => MediaQuery.sizeOf(context).width < kCompact;

/// True where the sidebar is shown instead of the bottom bar.
bool isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= kWide;

/// The horizontal page gutter: 16 on a phone, 24 above it.
double gutter(BuildContext context) => isCompact(context) ? 16 : 24;

/// The standard scroll padding for a screen's body. Keeps the last row clear
/// of the phone's home indicator.
EdgeInsets pageCritical(BuildContext context, {double top = 12, double bottom = 40}) =>
    EdgeInsets.fromLTRB(gutter(context), top, gutter(context), bottom + MediaQuery.paddingOf(context).bottom);

/// A screen's action buttons: a plain row where there is room, and a single
/// menu button on a phone, so a large app bar title can never push a button
/// off the screen.
class AdaptiveActions extends StatelessWidget {
  const AdaptiveActions({super.key, required this.actions});

  /// Each action needs a label for the menu, and the button to show when wide.
  final List<AdaptiveAction> actions;

  @override
  Widget build(BuildContext context) {
    // A menu button that opens nothing reads as broken.
    if (actions.isEmpty) return const SizedBox.shrink();
    if (!isCompact(context)) {
      return Row(mainAxisSize: MainAxisSize.min, children: [
        for (final a in actions) ...[
          const SizedBox(width: 8),
          a.wide,
        ],
        const SizedBox(width: 8),
      ]);
    }
    return PopupMenuButton<int>(
      tooltip: MaterialLocalizations.of(context).showMenuTooltip,
      onSelected: (i) => actions[i].onSelected(),
      itemBuilder: (context) => [
        for (final (i, a) in actions.indexed)
          PopupMenuItem<int>(value: i, child: Text(a.label)),
      ],
    );
  }
}

/// One entry of [AdaptiveActions].
class AdaptiveAction {
  const AdaptiveAction({
    required this.label,
    required this.wide,
    required this.onSelected,
  });

  final String label;
  final Widget wide;
  final VoidCallback onSelected;
}
