import 'package:dawr/core/presentation/dawr_buttons.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

class TicketSkeleton extends StatelessWidget {
  const TicketSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text(AppLocalizations.of(context)!.ticketLoading),
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                spacing: 16,
                children: [
                  for (final width in [0.6, 0.9, 0.4])
                    FractionallySizedBox(
                      widthFactor: width,
                      child: ColoredBox(
                        color: scheme.outlineVariant,
                        child: const SizedBox(height: 16),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class TicketRetry extends StatelessWidget {
  const TicketRetry({required this.message, required this.retry, super.key});
  final String message;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      Semantics(
        liveRegion: true,
        child: Text(
          message,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ),
      DawrSecondaryButton(
        label: AppLocalizations.of(context)!.ticketRetry,
        onPressed: retry,
      ),
    ],
  );
}

class EmptyTickets extends StatelessWidget {
  const EmptyTickets({required this.action, super.key});
  final Widget action;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 16,
    children: [Text(AppLocalizations.of(context)!.ticketEmpty), action],
  );
}
