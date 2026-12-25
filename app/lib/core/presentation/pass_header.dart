import 'package:dawr/core/presentation/theme/paper_pass_colors.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:dawr/core/presentation/ticket_number.dart';
import 'package:flutter/material.dart';

/// What every full pass starts with (DESIGN.md §9): whose Ticket it is, its
/// status [badge], its [number] and a [note] on it.
class PassHeader extends StatelessWidget {
  const PassHeader({
    required this.venue,
    required this.queue,
    required this.number,
    this.badge,
    this.note,
    super.key,
  });

  final String venue;
  final String queue;
  final String number;
  final Widget? badge;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = Theme.of(context).extension<PaperPassColors>()!;
    return Column(
      children: [
        Text(
          venue,
          textAlign: TextAlign.center,
          style: text.bodySmall?.copyWith(color: colors.passMuted),
        ),
        const SizedBox(height: PaperPassMetrics.xs),
        Text(
          queue,
          textAlign: TextAlign.center,
          style: text.headlineLarge?.copyWith(color: colors.onPass),
        ),
        if (badge case final badge?) ...[
          const SizedBox(height: PaperPassMetrics.md),
          badge,
        ],
        const SizedBox(height: PaperPassMetrics.sm),
        TicketNumber(number),
        if (note case final note?) ...[
          const SizedBox(height: PaperPassMetrics.xs),
          Text(
            note,
            textAlign: TextAlign.center,
            style: text.labelLarge?.copyWith(color: colors.onPass),
          ),
        ],
      ],
    );
  }
}
