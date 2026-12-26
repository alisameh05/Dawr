import 'package:dawr/core/core.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// Single "not available" state shown for any unknown, archived or unassigned
/// Queue detail route. Never names the Queue or reveals why it is missing.
class QueueUnavailableView extends StatelessWidget {
  const QueueUnavailableView({this.onBack, super.key});

  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    return SingleChildScrollView(
      key: const Key('queue_unavailable_state'),
      padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
      child: TicketMessageState(
        icon: Icons.lock_outline_rounded,
        title: messages.queueUnavailableTitle,
        body: messages.queueUnavailableBody,
        announce: false,
        actions: [
          if (onBack != null)
            DawrSecondaryButton(
              key: const Key('queue_unavailable_back'),
              label: messages.queueUnavailableBack,
              onPressed: onBack,
            ),
        ],
      ),
    );
  }
}
