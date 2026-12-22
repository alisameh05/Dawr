import 'package:dawr/core/presentation/theme/paper_pass_colors.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:dawr/core/presentation/theme/paper_pass_typography.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// Displays the countdown to the desk without announcing each tick.
class TicketGraceIndicator extends StatelessWidget {
  const TicketGraceIndicator({
    required this.remaining,
    required this.window,
    this.announceCall = true,
    super.key,
  });

  final Duration remaining;
  final Duration window;
  final bool announceCall;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    final label = AppLocalizations.of(context)!.ticketGraceRemaining;
    final microseconds = remaining.isNegative ? 0 : remaining.inMicroseconds;
    final seconds =
        (microseconds + Duration.microsecondsPerSecond - 1) ~/
        Duration.microsecondsPerSecond;
    final minutesText = (seconds ~/ 60).toString().padLeft(2, '0');
    final secondsText = (seconds % 60).toString().padLeft(2, '0');
    final time = '$minutesText:$secondsText';
    final fraction = window.inMicroseconds > 0
        ? (microseconds / window.inMicroseconds).clamp(0.0, 1.0)
        : 0.0;
    final largeText = MediaQuery.textScalerOf(context).scale(16) >= 24;
    final timer = Text(
      time,
      textDirection: TextDirection.ltr,
      style: PaperPassTypography.identifier.copyWith(color: colors.onPass),
    );
    final caption = Text(
      label,
      textAlign: TextAlign.center,
      style: theme.textTheme.bodySmall?.copyWith(color: colors.passMuted),
    );

    // Only the stable instruction is live. TalkBack can query the current
    // remaining time without announcing a new value every second.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TicketCallInstruction(announce: announceCall),
        const SizedBox(height: PaperPassMetrics.md),
        Semantics(
          label: label,
          value: time,
          liveRegion: false,
          excludeSemantics: true,
          child: Column(
            children: [
              if (largeText) ...[
                caption,
                const SizedBox(height: PaperPassMetrics.xs),
                timer,
                const SizedBox(height: PaperPassMetrics.sm),
                LinearProgressIndicator(
                  value: fraction,
                  color: theme.colorScheme.primary,
                  backgroundColor: colors.passDivider,
                  minHeight: PaperPassMetrics.sm,
                  borderRadius: BorderRadius.circular(
                    PaperPassMetrics.fullRadius,
                  ),
                ),
              ] else ...[
                SizedBox.square(
                  dimension: 88,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CircularProgressIndicator(
                        value: fraction,
                        color: theme.colorScheme.primary,
                        backgroundColor: colors.passDivider,
                        strokeWidth: 6,
                        strokeCap: StrokeCap.round,
                      ),
                      Center(child: timer),
                    ],
                  ),
                ),
                const SizedBox(height: PaperPassMetrics.sm),
                caption,
              ],
            ],
          ),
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
