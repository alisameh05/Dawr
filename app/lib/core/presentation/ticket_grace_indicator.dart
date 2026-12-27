import 'package:dawr/core/domain/paper_pass_format.dart';
import 'package:dawr/core/presentation/dawr_buttons.dart';
import 'package:dawr/core/presentation/theme/paper_pass_colors.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:dawr/core/presentation/theme/paper_pass_typography.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// Displays the countdown to the desk without announcing each tick.
///
/// At zero the call is not yet missed: only the server says so.
class TicketGraceIndicator extends StatelessWidget {
  const TicketGraceIndicator({
    required this.remaining,
    required this.window,
    this.announceCall = true,
    this.onRefresh,
    super.key,
  });

  final Duration remaining;
  final Duration window;
  final bool announceCall;

  /// Set while offline, when only asking again can tell what happened at zero.
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    final label = AppLocalizations.of(context)!.ticketGraceRemaining;
    final microseconds = remaining.isNegative ? 0 : remaining.inMicroseconds;
    final time = PaperPassFormat(Localizations.localeOf(context).languageCode)
        .countdown(remaining);
    final fraction = window.inMicroseconds > 0
        ? (microseconds / window.inMicroseconds).clamp(0.0, 1.0)
        : 0.0;
    final largeText = MediaQuery.textScalerOf(context).scale(16) >= 24;

    // Only the stable instruction is live. TalkBack can query the current
    // remaining time without announcing a new value every second.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (remaining > Duration.zero)
          TicketCallInstruction(announce: announceCall)
        else
          _TimeUp(onRefresh: onRefresh),
        const SizedBox(height: PaperPassMetrics.md),
        GraceTimerGauge(
          label: label,
          timeText: time,
          fraction: fraction,
          foreground: colors.onPass,
          muted: colors.passMuted,
          trackColor: colors.passDivider,
          largeText: largeText,
        ),
      ],
    );
  }
}

/// Shared Grace Time countdown gauge (DESIGN.md §9, C2): a circular ring at
/// normal text size and a labeled linear progress bar at large text. Never
/// announces individual ticks.
class GraceTimerGauge extends StatelessWidget {
  const GraceTimerGauge({
    required this.label,
    required this.timeText,
    required this.fraction,
    required this.foreground,
    required this.muted,
    required this.trackColor,
    this.largeText,
    this.timerKey,
    this.ringSize = 88,
    this.strokeWidth = 6,
    this.showTimeInsideRing = true,
    super.key,
  });

  final String label;
  final String timeText;
  final double fraction;
  final Color foreground;
  final Color muted;
  final Color trackColor;
  final bool? largeText;
  final Key? timerKey;
  final double ringSize;
  final double strokeWidth;
  final bool showTimeInsideRing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLarge =
        largeText ?? MediaQuery.textScalerOf(context).scale(16) >= 24;
    final timer = Text(
      timeText,
      key: timerKey,
      textDirection: TextDirection.ltr,
      style: PaperPassTypography.identifier.copyWith(color: foreground),
    );
    final caption = Text(
      label,
      textAlign: showTimeInsideRing && !isLarge
          ? TextAlign.center
          : TextAlign.start,
      style: theme.textTheme.bodySmall?.copyWith(color: muted),
    );

    return Semantics(
      container: true,
      label: label,
      value: timeText,
      liveRegion: false,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: showTimeInsideRing && !isLarge
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          if (isLarge) ...[
            caption,
            const SizedBox(height: PaperPassMetrics.xs),
            timer,
            const SizedBox(height: PaperPassMetrics.sm),
            LinearProgressIndicator(
              value: fraction,
              color: theme.colorScheme.primary,
              backgroundColor: trackColor,
              minHeight: PaperPassMetrics.sm,
              borderRadius: BorderRadius.circular(PaperPassMetrics.fullRadius),
            ),
          ] else if (showTimeInsideRing) ...[
            SizedBox.square(
              dimension: ringSize,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CircularProgressIndicator(
                    value: fraction,
                    color: theme.colorScheme.primary,
                    backgroundColor: trackColor,
                    strokeWidth: strokeWidth,
                    strokeCap: StrokeCap.round,
                  ),
                  Center(child: timer),
                ],
              ),
            ),
            const SizedBox(height: PaperPassMetrics.sm),
            caption,
          ] else
            Row(
              spacing: PaperPassMetrics.md,
              children: [
                SizedBox.square(
                  dimension: ringSize,
                  child: CircularProgressIndicator(
                    value: fraction,
                    color: theme.colorScheme.primary,
                    backgroundColor: trackColor,
                    strokeWidth: strokeWidth,
                    strokeCap: StrokeCap.round,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [caption, timer],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Takes the desk instruction's place once the time has run out.
class _TimeUp extends StatelessWidget {
  const _TimeUp({required this.onRefresh});

  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final messages = AppLocalizations.of(context)!;
    final onRefresh = this.onRefresh;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        // A stable label, so it is spoken once and not on every tick.
        Semantics(
          container: true,
          liveRegion: true,
          child: Text(
            onRefresh == null
                ? messages.ticketGraceChecking
                : messages.ticketGraceRefresh,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.extension<PaperPassColors>()!.onPass,
            ),
          ),
        ),
        if (onRefresh != null)
          DawrSecondaryButton(
            label: messages.ticketRefresh,
            onPressed: onRefresh,
          ),
      ],
    );
  }
}

class TicketCallInstruction extends StatelessWidget {
  const TicketCallInstruction({this.announce = true, super.key});

  final bool announce;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      liveRegion: announce,
      child: Text(
        AppLocalizations.of(context)!.ticketCallInstruction,
        textAlign: TextAlign.center,
        style: theme.textTheme.titleMedium?.copyWith(
          color: theme.extension<PaperPassColors>()!.onPass,
        ),
      ),
    );
  }
}
