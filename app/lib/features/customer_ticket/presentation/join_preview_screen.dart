import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/domain/join_block.dart';
import 'package:dawr/features/customer_ticket/presentation/join_preview_state.dart';
import 'package:dawr/features/customer_ticket/presentation/join_preview_views.dart';
import 'package:dawr/features/customer_ticket/presentation/join_rate_limits.dart';
import 'package:dawr/features/customer_ticket/presentation/live_ticket_state.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_messages.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_providers.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_session.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What joining the Queue behind [codeOrUrl] would mean, before any Ticket is
/// issued. A scanned desk QR opens this same screen with its URL.
class JoinPreviewScreen extends ConsumerWidget {
  const JoinPreviewScreen({
    required this.codeOrUrl,
    required this.onBack,
    required this.onEditCode,
    required this.onOpenTicket,
    required this.onViewTickets,
    this.onRetryScan,
    super.key,
  });

  final String codeOrUrl;
  final VoidCallback onBack;
  final VoidCallback onEditCode;
  final ValueChanged<String> onOpenTicket;
  final VoidCallback onViewTickets;
  final VoidCallback? onRetryScan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(customerTicketRepositoryProvider);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) onBack();
      },
      child: Scaffold(
        key: const Key('join_preview_screen'),
        appBar: AppBar(
          leading: BackButton(onPressed: onBack),
          title: Text(AppLocalizations.of(context)!.joinPreviewTitle),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
            child: repo == null
                ? const SizedBox.shrink()
                : _PreviewBody(
                    key: ValueKey((repo, codeOrUrl)),
                    repo: repo,
                    screen: this,
                  ),
          ),
        ),
      ),
    );
  }
}

class _PreviewBody extends ConsumerWidget {
  const _PreviewBody({required this.repo, required this.screen, super.key});

  final CustomerTicketRepository repo;
  final JoinPreviewScreen screen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = joinPreviewProvider((
      repository: repo,
      codeOrUrl: screen.codeOrUrl,
    ));
    ref.listen(provider, (_, next) {
      if (next is! JoinConfirmed) return;
      // Not if the Customer is already on the way out.
      if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
      ref
          .read(ticketSessionProvider(repo).notifier)
          .prepareReveal(next.ticketId);
      screen.onOpenTicket(next.ticketId);
    });
    final state = ref.watch(provider);
    final notifier = ref.read(provider.notifier)
      ..isShowing = () =>
          context.mounted && (ModalRoute.of(context)?.isCurrent ?? true);
    final messages = AppLocalizations.of(context)!;
    // Kept from the tap: the answer may come once this screen is gone.
    final messenger = ScaffoldMessenger.of(context);
    void join() => unawaited(
      notifier.join(
        onUnseen: (ticket, failure) => messenger.showSnackBar(
          SnackBar(content: Text(_unseenJoin(messages, ticket, failure))),
        ),
      ),
    );
    final offline = ref.watch(
      offlineGuardProvider.select((status) => status.isOffline),
    );
    final limits = ref.watch(joinRateLimitsProvider(repo));
    final clock = ref.read(clockProvider);
    final lookupWait = timeLeft(limits.lookup, clock);
    // Null when no join has been limited since the last one sent.
    final joinWait = limits.join == null ? null : timeLeft(limits.join, clock);
    final rejoinWait = state is PreviewBlocked
        ? timeLeft(state.rejoinAt, clock)
        : Duration.zero;
    final counting = switch (state) {
      PreviewReady() => joinWait ?? Duration.zero,
      LookupLimited() || JoinUnconfirmed() => lookupWait,
      _ => rejoinWait,
    };
    if (counting > Duration.zero) ref.watch(ticketClockProvider);

    /// Null offline: nothing is sent, and nothing is queued to send later.
    final recheck = offline ? null : notifier.check;
    Widget codeNotRecognized({required bool atJoin}) => CodeNotRecognizedView(
      noTicketIssued: atJoin,
      onEditCode: screen.onEditCode,
      onRetryScan: screen.onRetryScan,
    );

    return switch (state) {
      PreviewUnchecked() => UncheckedView(
        offline: offline,
        onCheckConnection: ref.read(offlineGuardProvider.notifier).refresh,
        onCheck: notifier.check,
      ),
      CheckingQueue() => TicketSkeleton(label: messages.joinLoading),
      LookupFailed(:final error) when isSignedOut(error) =>
        const SessionExpiredState(),
      LookupFailed(error: ApiFailure(errorCode: 'queue_code_invalid')) =>
        codeNotRecognized(atJoin: false),
      LookupLimited() => LookupLimitedView(wait: lookupWait, onRetry: recheck),
      LookupFailed(:final error) => LookupFailedView(
        error: error,
        onRetry: recheck,
      ),
      PreviewReady() => ReadyView(
        preview: state.preview,
        joining: state.joining,
        failure: state.failure,
        joinWait: joinWait,
        onJoin: join,
        onViewTickets: screen.onViewTickets,
      ),
      JoinConfirmed(:final preview) => ReadyView(
        preview: preview,
        joining: true,
        joinWait: null,
        onJoin: join,
        onViewTickets: screen.onViewTickets,
      ),
      PreviewBlocked(block: CodeNotRecognized(), :final atJoin) =>
        codeNotRecognized(atJoin: atJoin),
      PreviewBlocked(block: RejoinCooldown()) => CooldownView(
        wait: rejoinWait,
        onBack: screen.onBack,
        onRecheck: recheck,
      ),
      PreviewBlocked(
        :final preview,
        block: final QueueBlock block,
        :final atJoin,
      ) =>
        BlockedView(
          preview: preview,
          block: block,
          atJoin: atJoin,
          existingNumber: switch (block) {
            AlreadyInQueue(:final ticketId) =>
              (ref
                          .watch(activeTicketsProvider(repo))
                          .value
                          ?.data
                          .where((ticket) => ticket.ticketId == ticketId)
                          .firstOrNull ??
                      // Just joined: the active list is behind.
                      ref.watch(ticketSessionProvider(repo)).joined[ticketId])
                  ?.ticketNumber,
            _ => null,
          },
          onRecheck: recheck,
          onOpenTicket: screen.onOpenTicket,
          onViewTickets: screen.onViewTickets,
        ),
      JoinUnconfirmed(:final checking, :final problem) => UnconfirmedView(
        checking: checking,
        failed: problem == RecheckProblem.failed,
        limitWait: problem == RecheckProblem.limited ? lookupWait : null,
        onViewTickets: screen.onViewTickets,
        onRecheck: recheck,
      ),
      JoinSignedOut() => const SessionExpiredState(),
    };
  }
}

/// What to say of a join answered after its preview was left.
String _unseenJoin(AppLocalizations messages, Ticket? ticket, Object? failure) {
  if (ticket != null) {
    return messages.joinLeftConfirmed(
      PaperPassFormat(messages.localeName).identifier(ticket.ticketNumber),
    );
  }
  return switch (failure) {
    // Not the presenter's copy, which names the Ticket by its opaque ID.
    ApiFailure(errorCode: 'already_in_queue') => messages.errorAlreadyInQueue,
    final failure? when !isUnconfirmed(failure) =>
      '${failureCopy(messages, failure)} ${messages.joinNoTicketIssued}',
    _ => messages.joinLeftUnconfirmed,
  };
}
