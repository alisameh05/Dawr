import 'package:dawr/core/presentation/dawr_buttons.dart';
import 'package:dawr/core/presentation/dawr_logo.dart';
import 'package:dawr/core/presentation/theme/paper_pass_metrics.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

class TicketSkeleton extends StatelessWidget {
  const TicketSkeleton({this.label, super.key});

  /// What is being loaded, when it is more than the Ticket.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text(label ?? AppLocalizations.of(context)!.ticketLoading),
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
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: PaperPassMetrics.xl),
        const Center(child: DawrLogo(size: 72)),
        const SizedBox(height: PaperPassMetrics.md),
        Semantics(
          header: true,
          child: Text(
            messages.ticketEmptyTitle,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineLarge,
          ),
        ),
        const SizedBox(height: PaperPassMetrics.xs),
        Text(
          messages.ticketEmpty,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: PaperPassMetrics.lg),
        action,
      ],
    );
  }
}

/// A whole-screen Ticket state: what happened and what to do about it.
class TicketMessageState extends StatelessWidget {
  const TicketMessageState({
    required this.icon,
    required this.title,
    this.body,
    this.actions = const [],
    this.announce = true,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? body;
  final List<Widget> actions;

  /// False when something else already speaks this state.
  final bool announce;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: PaperPassMetrics.xl),
        Icon(icon, size: 72, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(height: PaperPassMetrics.md),
        Semantics(
          header: true,
          liveRegion: announce,
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineLarge,
          ),
        ),
        if (body case final body?) ...[
          const SizedBox(height: PaperPassMetrics.xs),
          Text(
            body,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        for (final action in actions) ...[
          const SizedBox(height: PaperPassMetrics.md),
          action,
        ],
      ],
    );
  }
}
