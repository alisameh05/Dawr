import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/domain/join_block.dart';
import 'package:dawr/features/customer_ticket/presentation/rate_limit_notice.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_messages.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// One view for each state of the preview. Every view announces exactly one
// thing, and nothing that ticks.

/// Nothing was sent. While offline the banner speaks for the outage.
class UncheckedView extends StatelessWidget {
  const UncheckedView({
    required this.offline,
    required this.onCheckConnection,
    required this.onCheck,
    super.key,
  });

  final bool offline;
  final VoidCallback onCheckConnection;
  final VoidCallback onCheck;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    return TicketMessageState(
      icon: offline ? Icons.cloud_off_outlined : Icons.sync,
      title: offline ? messages.joinOfflineTitle : messages.joinUncheckedTitle,
      body: offline ? messages.joinOfflineBody : messages.joinUncheckedBody,
      announce: !offline,
      actions: [
        if (offline)
          DawrSecondaryButton(
            label: messages.joinCheckConnection,
            onPressed: onCheckConnection,
          )
        else
          DawrPrimaryButton(
            label: messages.joinCheckAvailability,
            onPressed: onCheck,
          ),
      ],
    );
  }
}

class LookupFailedView extends StatelessWidget {
  const LookupFailedView({
    required this.error,
    required this.onRetry,
    super.key,
  });

  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    return TicketMessageState(
      icon: Icons.error_outline,
      title: messages.joinLoadFailedTitle,
      body: ticketErrorMessage(context, error),
      actions: [
        DawrPrimaryButton(label: messages.ticketRetry, onPressed: onRetry),
      ],
    );
  }
}

class LookupLimitedView extends StatelessWidget {
  const LookupLimitedView({
    required this.wait,
    required this.onRetry,
    super.key,
  });

  final Duration wait;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final format = PaperPassFormat(messages.localeName);
    final waiting = wait > Duration.zero;
    return TicketMessageState(
      icon: Icons.hourglass_top_rounded,
      // The title is what is announced, so it is what changes at zero.
      title: waiting ? messages.joinRateLimitTitle : messages.joinRetryNow,
      body: waiting
          ? messages.joinRetryIn(format.isolatedCountdown(wait))
          : null,
      actions: [
        DawrPrimaryButton(
          label: messages.ticketRetry,
          onPressed: waiting ? null : onRetry,
        ),
      ],
    );
  }
}

class CodeNotRecognizedView extends StatelessWidget {
  const CodeNotRecognizedView({
    required this.noTicketIssued,
    required this.onEditCode,
    this.onRetryScan,
    super.key,
  });

  /// The join was what found out.
  final bool noTicketIssued;
  final VoidCallback onEditCode;

  /// When opened from the QR scanner, offers Retry scan first and Enter code
  /// second.
  final VoidCallback? onRetryScan;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final retryScan = onRetryScan;
    return TicketMessageState(
      icon: Icons.link_off,
      title: messages.joinCodeInvalidTitle,
      body: messages.errorQueueCodeInvalid,
      actions: [
        if (noTicketIssued)
          Text(messages.joinNoTicketIssued, textAlign: TextAlign.center),
        if (retryScan != null) ...[
          DawrPrimaryButton(
            label: messages.scanRetryAction,
            onPressed: retryScan,
          ),
          DawrSecondaryButton(
            label: messages.enterCodeAction,
            onPressed: onEditCode,
          ),
        ] else
          DawrPrimaryButton(
            label: messages.joinEditCode,
            onPressed: onEditCode,
          ),
      ],
    );
  }
}

/// The preview with its Join button.
class ReadyView extends ConsumerWidget {
  const ReadyView({
    required this.preview,
    required this.joining,
    required this.joinWait,
    required this.onJoin,
    required this.onViewTickets,
    this.failure,
    super.key,
  });

  final QueuePreview preview;
  final bool joining;
  final ApiFailure? failure;

  /// What is left of a join rate limit, zero once it is over, or null without
  /// one.
  final Duration? joinWait;
  final VoidCallback onJoin;
  final VoidCallback onViewTickets;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final (:isOffline, :canMutate, :readFailed, lastSyncedAt: _) = ref.watch(
      offlineGuardProvider,
    );
    // A Ticket read failed, which the offline banner does not speak for.
    final locked = readFailed && !isOffline && !joining;
    final checking = !canMutate && !readFailed && !isOffline && !joining;
    final joinWait = this.joinWait;
    final limited = joinWait != null && joinWait > Duration.zero;
    final failure = this.failure;
    final join = joining || limited || !canMutate ? null : onJoin;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        _QueueSummary(
          preview,
          status: preview.status,
          showCounts: true,
          showEstimate: true,
        ),
        // Speaks for the loaded preview, unless something newer does.
        Semantics(
          container: true,
          liveRegion:
              !joining &&
              !isOffline &&
              !locked &&
              joinWait == null &&
              failure == null,
          child: Text(messages.joinPreviewNote, textAlign: TextAlign.center),
        ),
        if (failure != null)
          InlineStatus(
            text: ticketErrorMessage(context, failure),
            isAlert: true,
            isAnnounced: !joining && !locked,
          ),
        if (joinWait != null)
          RateLimitNotice(
            wait: joinWait,
            announce: !joining && !isOffline && !locked,
          ),
        if (isOffline) Text(messages.joinOffline, textAlign: TextAlign.center),
        if (checking)
          Text(messages.joinCheckingTickets, textAlign: TextAlign.center),
        if (locked) InlineStatus(text: messages.joinLocked, isAlert: false),
        // Announces that the join is on its way, with the button's own label.
        MergeSemantics(
          child: Semantics(
            liveRegion: joining,
            // Merged nodes are read by their own flags.
            enabled: join != null,
            child: DawrPrimaryButton(
              label: joining ? messages.joinInProgress : messages.ticketJoin,
              onPressed: join,
            ),
          ),
        ),
        if (locked)
          DawrSecondaryButton(
            label: messages.joinViewTickets,
            onPressed: onViewTickets,
          ),
      ],
    );
  }
}

/// A preview that cannot be joined: why, and the one useful next step.
class BlockedView extends StatelessWidget {
  const BlockedView({
    required this.preview,
    required this.block,
    required this.atJoin,
    required this.existingNumber,
    required this.onRecheck,
    required this.onOpenTicket,
    required this.onViewTickets,
    super.key,
  });

  final QueuePreview preview;
  final QueueBlock block;
  final bool atJoin;

  /// The number of the Ticket already held, when it is known.
  final String? existingNumber;
  final VoidCallback? onRecheck;
  final ValueChanged<String> onOpenTicket;
  final VoidCallback onViewTickets;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final changed = atJoin ? messages.joinChanged : null;
    final recheck = DawrSecondaryButton(
      label: messages.joinRecheck,
      onPressed: onRecheck,
    );
    final viewTickets = DawrPrimaryButton(
      label: messages.joinViewTickets,
      onPressed: onViewTickets,
    );
    final (status, reason, actions) = switch (block) {
      AlreadyInQueue(:final ticketId) => (
        preview.status,
        [messages.errorAlreadyInQueue],
        [
          if (existingNumber case final number?) ...[
            Text(messages.joinExistingTicket, textAlign: TextAlign.center),
            Center(child: TicketNumber(number, compact: true)),
          ],
          if (ticketId != null)
            DawrPrimaryButton(
              label: messages.joinOpenTicket,
              onPressed: () => onOpenTicket(ticketId),
            )
          else
            viewTickets,
        ],
      ),
      QueueNotOpen(:final status) => (
        status,
        [
          ?changed,
          status == QueueStatus.paused
              ? messages.errorQueuePaused
              : messages.errorQueueClosed,
          if (status == QueueStatus.draining) messages.joinDraining,
        ],
        [recheck],
      ),
      QueueFull() => (
        preview.status,
        [?changed, messages.errorQueueCapacityReached],
        [recheck],
      ),
      TicketLimitReached() => (
        preview.status,
        [messages.errorActiveTicketLimitReached],
        [viewTickets],
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        _QueueSummary(
          preview,
          status: status,
          showCounts: !atJoin,
          // Joining is off the table, except once a pause ends.
          showEstimate: !atJoin && status == QueueStatus.paused,
        ),
        InlineStatus(text: reason.join('\n'), isAlert: true),
        ...actions,
      ],
    );
  }
}

class CooldownView extends StatelessWidget {
  const CooldownView({
    required this.wait,
    required this.onBack,
    required this.onRecheck,
    super.key,
  });

  final Duration wait;
  final VoidCallback onBack;
  final VoidCallback? onRecheck;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final format = PaperPassFormat(messages.localeName);
    final timer = format.countdown(wait);
    final back = DawrSecondaryButton(
      label: messages.joinBack,
      onPressed: onBack,
    );
    if (wait == Duration.zero) {
      return TicketMessageState(
        icon: Icons.check_circle_outline,
        title: messages.joinCooldownOverTitle,
        body: messages.joinCooldownOverBody,
        actions: [
          DawrPrimaryButton(label: messages.joinRecheck, onPressed: onRecheck),
          back,
        ],
      );
    }
    return TicketMessageState(
      icon: Icons.hourglass_top_rounded,
      title: messages.joinCooldownTitle,
      body: messages.errorRejoinCooldownTime(format.isolatedCountdown(wait)),
      actions: [
        // The sentence above already reads it out. Not the display style, which
        // is the Ticket number's alone.
        ExcludeSemantics(
          child: Text(
            timer,
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
            style: Theme.of(context).textTheme.headlineLarge?.copyWith(
              fontFamily: PaperPassTypography.identifier.fontFamily,
              fontFeatures: PaperPassTypography.identifier.fontFeatures,
            ),
          ),
        ),
        Text(messages.joinCooldownNoAuto, textAlign: TextAlign.center),
        back,
      ],
    );
  }
}

class UnconfirmedView extends StatelessWidget {
  const UnconfirmedView({
    required this.checking,
    required this.failed,
    required this.limitWait,
    required this.onViewTickets,
    required this.onRecheck,
    super.key,
  });

  /// A recheck is on its way.
  final bool checking;

  /// The last recheck failed.
  final bool failed;

  /// What is left of the rate limit that stopped it, or null without one.
  final Duration? limitWait;
  final VoidCallback onViewTickets;
  final VoidCallback? onRecheck;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final limitWait = this.limitWait;
    final limited = limitWait != null && limitWait > Duration.zero;
    return TicketMessageState(
      icon: Icons.help_outline,
      title: messages.joinUnconfirmedTitle,
      body: messages.joinUnconfirmedBody,
      // Once said, news of a recheck is what speaks.
      announce: !checking && !failed && limitWait == null,
      actions: [
        DawrPrimaryButton(
          label: messages.joinViewTickets,
          onPressed: onViewTickets,
        ),
        if (checking) InlineStatus(text: messages.joinLoading, isAlert: false),
        if (failed)
          InlineStatus(text: messages.joinLoadFailedTitle, isAlert: true),
        if (limitWait != null) RateLimitNotice(wait: limitWait),
        DawrSecondaryButton(
          label: messages.joinRecheck,
          onPressed: checking || limited ? null : onRecheck,
        ),
      ],
    );
  }
}

/// The Queue as the last lookup found it. Deliberately not a pass: there is no
/// Ticket yet.
class _QueueSummary extends StatelessWidget {
  const _QueueSummary(
    this.preview, {
    required this.status,
    required this.showCounts,
    required this.showEstimate,
  });

  final QueuePreview preview;

  /// Newer than the preview's when a join was refused.
  final QueueStatus status;
  final bool showCounts;
  final bool showEstimate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final messages = AppLocalizations.of(context)!;
    final format = PaperPassFormat(messages.localeName);
    final estimate = previewEstimate(preview);
    final venue = BilingualName(
      arabic: preview.orgNameAr,
      english: preview.orgNameEn,
    ).resolveLocalized(messages);
    final queue = BilingualName(
      arabic: preview.queueNameAr,
      english: preview.queueNameEn,
    ).resolveLocalized(messages);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        // The message below is what announces a change.
        QueueStatusRibbon(status, expand: true, announce: false),
        Column(
          children: [
            Text(
              venue,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            Semantics(
              header: true,
              child: Text(
                queue,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineLarge,
              ),
            ),
          ],
        ),
        if (showCounts) ...[
          _Fact(
            Icons.groups_outlined,
            messages.joinWaiting(
              preview.waitingCount,
              format.count(preview.waitingCount),
            ),
          ),
          _Fact(
            Icons.person_outline,
            preview.hasActiveTicket
                ? messages.estimateDeskBusy
                : messages.estimateDeskFree,
          ),
        ],
        if (showEstimate) ...[
          _Fact(
            estimate.paused ? Icons.pause_circle_outline : Icons.schedule,
            switch (estimate.minutes) {
              _ when estimate.paused => messages.ticketEstimatePaused,
              final minutes? => messages.joinEstimate(
                format.durationMinutes(minutes),
              ),
              null => messages.joinNextUp,
            },
          ),
          if (estimate.nextUp)
            Text(messages.ticketWaitForCall, textAlign: TextAlign.center),
        ],
      ],
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      spacing: PaperPassMetrics.sm,
      children: [
        Icon(icon, size: 20, color: theme.colorScheme.onSurfaceVariant),
        Expanded(child: Text(text, style: theme.textTheme.labelLarge)),
      ],
    );
  }
}
