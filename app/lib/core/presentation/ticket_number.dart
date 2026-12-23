import 'package:dawr/core/presentation/theme/paper_pass_typography.dart';
import 'package:flutter/material.dart';

/// A Ticket's coral identifier. It shrinks to its space instead of wrapping, so
/// it stays on one line at large text.
class TicketNumber extends StatelessWidget {
  const TicketNumber(this.number, {this.compact = false, super.key});

  final String number;
  final bool compact;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(
      number,
      textDirection: TextDirection.ltr,
      maxLines: 1,
      style:
          (compact
                  ? PaperPassTypography.displayTicketCompact
                  : PaperPassTypography.displayTicket)
              .copyWith(color: Theme.of(context).colorScheme.primary),
    ),
  );
}
