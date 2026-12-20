import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:dawr/core/presentation/theme/paper_pass_theme.dart';
import 'package:flutter/material.dart';

/// Destination descriptor for [DawrNavigationBar].
final class DawrNavDestination {
  const DawrNavDestination({
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// Paper Pass role bottom navigation bar (DESIGN.md §10).
///
/// The active tab combines a coral top marker, a filled icon, an `onSurface`
/// label, and `selected` semantics so selection never depends on color alone.
class DawrNavigationBar extends StatelessWidget {
  const DawrNavigationBar({
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
    this.semanticLabel,
    super.key,
  });

  final List<DawrNavDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final useTwoRows =
        MediaQuery.textScalerOf(context).scale(1) >= 1.5 &&
        destinations.length > 3;

    Widget buildRow(int start, int end) => IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = start; i < end; i++)
            Expanded(
              child: _DawrNavTab(
                index: i,
                destination: destinations[i],
                selected: i == selectedIndex,
                onTap: () => onDestinationSelected(i),
              ),
            ),
        ],
      ),
    );

    final content = useTwoRows
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              buildRow(0, (destinations.length / 2).ceil()),
              Divider(height: 1, color: scheme.outlineVariant),
              buildRow((destinations.length / 2).ceil(), destinations.length),
            ],
          )
        : buildRow(0, destinations.length);

    return Semantics(
      label: semanticLabel,
      container: true,
      explicitChildNodes: true,
      child: Material(
        key: const Key('dawr_bottom_nav'),
        color: scheme.surface,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: scheme.outlineVariant)),
          ),
          child: SafeArea(top: false, child: content),
        ),
      ),
    );
  }
}

class _DawrNavTab extends StatefulWidget {
  const _DawrNavTab({
    required this.index,
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final int index;
  final DawrNavDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_DawrNavTab> createState() => _DawrNavTabState();
}

class _DawrNavTabState extends State<_DawrNavTab> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selected = widget.selected;
    final labelStyle = theme.textTheme.labelSmall?.copyWith(
      color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
    );

    final tab = InkWell(
      key: Key('dawr_nav_tab_${widget.index}'),
      onTap: widget.onTap,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.only(
            left: PaperPassMetrics.xs,
            right: PaperPassMetrics.xs,
            bottom: PaperPassMetrics.xs,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.start,
            children: [
              if (selected)
                Container(
                  key: Key('dawr_nav_marker_${widget.index}'),
                  width: 28,
                  height: PaperPassMetrics.xs,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: const BorderRadius.all(
                      Radius.circular(PaperPassMetrics.fullRadius),
                    ),
                  ),
                )
              else
                const SizedBox(height: PaperPassMetrics.xs),
              const SizedBox(height: PaperPassMetrics.sm),
              ExcludeSemantics(
                child: Icon(
                  selected
                      ? widget.destination.selectedIcon
                      : widget.destination.icon,
                  size: 22,
                  color: selected ? scheme.primary : scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: PaperPassMetrics.xs),
              ExcludeSemantics(
                child: Text(
                  widget.destination.label,
                  style: labelStyle,
                  textAlign: TextAlign.center,
                  softWrap: true,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Semantics(
      selected: selected,
      button: true,
      label: widget.destination.label,
      child: PaperPassTheme.focusRing(scheme.surface, tab, focused: _focused),
    );
  }
}
