import 'dart:math' as math;

import 'package:dawr/core/domain/cairo_time.dart';
import 'package:dawr/core/domain/paper_pass_format.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:dawr/core/presentation/theme/paper_pass_theme.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Shared C8 Hourly Bars primitive per DESIGN.md §9.
///
/// Always renders all 24 `Africa/Cairo` hours (`00`–`23`), including zeros.
/// Tapping or focusing any bar exposes its Cairo hour and served count in the
/// active locale's digits (Arabic-Indic in Arabic, Latin in English).
class DawrHourlyBars extends StatefulWidget {
  const DawrHourlyBars({
    required this.hourlyCounts,
    this.initialSelectedHour,
    super.key,
  });

  /// Map keyed by zero-padded Cairo hour (`"00"`–`"23"`). Missing hours default to `0`.
  final Map<String, int> hourlyCounts;

  /// Optional hour (`0`–`23`) selected initially; defaults to peak hour if non-zero.
  final int? initialSelectedHour;

  @override
  State<DawrHourlyBars> createState() => _DawrHourlyBarsState();
}

class _DawrHourlyBarsState extends State<DawrHourlyBars> {
  static const _chartHeight = 112.0;
  static const _minBarHeight = 4.0;

  late final List<FocusNode> _focusNodes;
  int? _selectedHour;

  List<int> get _normalizedCounts => [
    for (final key in CairoTime.allHourKeys)
      math.max(0, widget.hourlyCounts[key] ?? 0),
  ];

  @override
  void initState() {
    super.initState();
    _focusNodes = [
      for (var hour = 0; hour < 24; hour++)
        FocusNode(debugLabel: 'hourly_bar_$hour'),
    ];
    _selectedHour = widget.initialSelectedHour ?? _peakHour(_normalizedCounts);
  }

  @override
  void didUpdateWidget(covariant DawrHourlyBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    _selectedHour ??=
        widget.initialSelectedHour ?? _peakHour(_normalizedCounts);
  }

  @override
  void dispose() {
    for (final node in _focusNodes) {
      node.dispose();
    }
    super.dispose();
  }

  int? _peakHour(List<int> counts) {
    var maxValue = 0;
    int? peak;
    for (var hour = 0; hour < counts.length; hour++) {
      if (counts[hour] > maxValue) {
        maxValue = counts[hour];
        peak = hour;
      }
    }
    return peak;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final messages = AppLocalizations.of(context)!;
    final format = PaperPassFormat(
      Localizations.localeOf(context).toLanguageTag(),
    );
    final counts = _normalizedCounts;
    final maxCount = counts.fold(0, math.max);
    final activeHour = _selectedHour;
    final readoutText = activeHour == null
        ? messages.hourlyBarsHint
        : messages.hourlyBarsReadout(
            format.cairoHour(activeHour),
            counts[activeHour],
            format.count(counts[activeHour]),
          );

    return Container(
      padding: const EdgeInsets.all(PaperPassMetrics.md),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: const BorderRadius.all(
          Radius.circular(PaperPassMetrics.largeRadius),
        ),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(messages.hourlyBarsTitle, style: theme.textTheme.titleMedium),
          const SizedBox(height: PaperPassMetrics.xs),
          Semantics(
            liveRegion: true,
            child: Text(
              readoutText,
              key: const Key('hourly_bars_readout'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: activeHour == null
                    ? scheme.onSurfaceVariant
                    : scheme.onSurface,
                fontWeight: activeHour == null
                    ? FontWeight.w400
                    : FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: PaperPassMetrics.md),
          SizedBox(
            height: _chartHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var hour = 0; hour < 24; hour++)
                  Expanded(
                    child: _HourBar(
                      key: Key('hourly_bar_${hour.toString().padLeft(2, '0')}'),
                      hour: hour,
                      count: counts[hour],
                      maxCount: maxCount,
                      selected: activeHour == hour,
                      focusNode: _focusNodes[hour],
                      chartHeight: _chartHeight,
                      minBarHeight: _minBarHeight,
                      surfaceColor: scheme.surfaceContainer,
                      barColor: activeHour == hour
                          ? scheme.primary
                          : (counts[hour] > 0
                                ? scheme.onSurface
                                : scheme.outline),
                      semanticLabel: messages.hourlyBarsReadout(
                        format.cairoHour(hour),
                        counts[hour],
                        format.count(counts[hour]),
                      ),
                      onActivate: () => setState(() => _selectedHour = hour),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: PaperPassMetrics.xs),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final tick in const [0, 6, 12, 18, 23])
                Text(
                  format.cairoHourShort(tick),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HourBar extends StatefulWidget {
  const _HourBar({
    required this.hour,
    required this.count,
    required this.maxCount,
    required this.selected,
    required this.focusNode,
    required this.chartHeight,
    required this.minBarHeight,
    required this.surfaceColor,
    required this.barColor,
    required this.semanticLabel,
    required this.onActivate,
    super.key,
  });

  final int hour;
  final int count;
  final int maxCount;
  final bool selected;
  final FocusNode focusNode;
  final double chartHeight;
  final double minBarHeight;
  final Color surfaceColor;
  final Color barColor;
  final String semanticLabel;
  final VoidCallback onActivate;

  @override
  State<_HourBar> createState() => _HourBarState();
}

class _HourBarState extends State<_HourBar> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final available = widget.chartHeight - widget.minBarHeight - 8;
    final barHeight = widget.count <= 0 || widget.maxCount <= 0
        ? widget.minBarHeight
        : math.max(
            widget.minBarHeight + 6,
            (widget.count / widget.maxCount) * available + widget.minBarHeight,
          );

    return Focus(
      focusNode: widget.focusNode,
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (focused) widget.onActivate();
      },
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.space)) {
          widget.onActivate();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Semantics(
        button: true,
        selected: widget.selected,
        label: widget.semanticLabel,
        onTap: widget.onActivate,
        child: ExcludeSemantics(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              widget.focusNode.requestFocus();
              widget.onActivate();
            },
            child: SizedBox.expand(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1.5),
                  child: PaperPassTheme.focusRing(
                    widget.surfaceColor,
                    AnimatedContainer(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : PaperPassMetrics.stateChange,
                      curve: PaperPassMetrics.stateChangeCurve,
                      width: double.infinity,
                      height: barHeight,
                      decoration: BoxDecoration(
                        color: widget.barColor,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(PaperPassMetrics.smallRadius),
                        ),
                      ),
                    ),
                    focused: _focused,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
