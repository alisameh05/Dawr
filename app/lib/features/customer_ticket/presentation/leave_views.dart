import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/domain/leave_status.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_messages.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_providers.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_session.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The Live Ticket while the Customer is leaving or has left. Each view keeps
/// one live region, on what changed last.
class LeaveView extends ConsumerWidget {
  const LeaveView({
    required this.repo,
    required this.leave,
    required this.onHome,
    required this.onHistory,
    super.key,
  });

  final CustomerTicketRepository repo;
  final LeaveStatus leave;
  final VoidCallback onHome;
  final VoidCallback onHistory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ticketId = leave.ticket.ticketId;
    final session = ref.read(ticketSessionProvider(repo).notifier);
    return switch (leave) {
      Leaving(:final ticket) => _LeavingPass(ticket),
      final LeaveUnconfirmed leave => _Unconfirmed(
        leave: leave,
        onCheck: () => session.checkLeave(ticketId),
      ),
      ServiceStartedFirst() => ServiceStartedMessage(
        onReturn: () => session.acknowledgeLeave(ticketId),
      ),
      final LeftQueue left => _Receipt(
        left: left,
        onHome: onHome,
        onHistory: onHistory,
      ),
      // LeaveNotice shows these with the Ticket.
      StillInQueue() || LeaveRefused() => const SizedBox.shrink(),
    };
  }
}

/// Why the Customer is still in the Queue after trying to leave.
class LeaveNotice extends StatefulWidget {
  const LeaveNotice(this.leave, {super.key});

  final LeaveStatus leave;

  @override
  State<LeaveNotice> createState() => _LeaveNoticeState();
}

class _LeaveNoticeState extends State<LeaveNotice> {
  @override
  void initState() {
    super.initState();
    // It answers what the Customer just did, below a pass that can fill the
    // screen at large text.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        Scrollable.ensureVisible(
          context,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => switch (widget.leave) {
    StillInQueue() => InlineStatus(
      text: AppLocalizations.of(context)!.ticketLeaveStillInQueue,
      isAlert: false,
    ),
    LeaveRefused(:final failure) => InlineStatus(
      text: ticketErrorMessage(context, failure),
      isAlert: true,
    ),
    _ => const SizedBox.shrink(),
  };
}

/// Too late to leave: the Customer is at the desk.
class ServiceStartedMessage extends StatelessWidget {
  const ServiceStartedMessage({required this.onReturn, super.key});

  final VoidCallback onReturn;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    return TicketMessageState(
      icon: Icons.support_agent_outlined,
      title: messages.ticketLeaveServingTitle,
      body: messages.ticketLeaveServingBody,
      actions: [
        DawrPrimaryButton(
          label: messages.ticketLeaveReturn,
          onPressed: onReturn,
        ),
      ],
    );
  }
}

class _LeavingPass extends StatelessWidget {
  const _LeavingPass(this.ticket);

  final Ticket ticket;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        _LeavePass(ticket: ticket, stub: _PassText(messages.ticketLeaveWait)),
        _LockedButton(messages.ticketLeaving),
      ],
    );
  }
}

class _Unconfirmed extends ConsumerWidget {
  const _Unconfirmed({required this.leave, required this.onCheck});

  final LeaveUnconfirmed leave;
  final VoidCallback onCheck;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final offline = ref.watch(
      offlineGuardProvider.select((status) => status.isOffline),
    );
    final LeaveUnconfirmed(:ticket, :checking, :failure) = leave;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        _LeavePass(
          ticket: ticket,
          stub: Semantics(
            liveRegion: !checking && failure == null,
            child: InfoNote(
              icon: Icons.warning_amber_rounded,
              text: messages.ticketLeaveUnconfirmedTitle,
              warning: true,
            ),
          ),
        ),
        Text(messages.ticketLeaveUnconfirmedBody),
        if (failure != null)
          InlineStatus(
            text: ticketErrorMessage(context, failure),
            isAlert: true,
          ),
        if (checking)
          _LockedButton(messages.ticketLeaveChecking)
        else
          DawrPrimaryButton(
            label: messages.ticketLeaveCheck,
            onPressed: offline ? null : onCheck,
          ),
      ],
    );
  }
}

class _Receipt extends ConsumerWidget {
  const _Receipt({
    required this.left,
    required this.onHome,
    required this.onHistory,
  });

  final LeftQueue left;
  final VoidCallback onHome;
  final VoidCallback onHistory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final remaining = left.cooldownUntil.difference(
      ref.read(clockProvider).now(),
    );
    final cooling = remaining > Duration.zero;
    if (cooling) ref.watch(ticketClockProvider);
    return Column(
      key: const Key('leave_receipt'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        _LeavePass(
          ticket: left.ticket,
          badge: TicketStatusBadge(left.ticket.status, announce: cooling),
          note: messages.ticketLeaveReleased,
          stub: cooling
              ? _Cooldown(remaining)
              : Semantics(
                  liveRegion: true,
                  child: _PassText(
                    messages.ticketLeaveRejoinNow,
                    emphasized: true,
                  ),
                ),
        ),
        DawrPrimaryButton(label: messages.navCustomerHome, onPressed: onHome),
        DawrSecondaryButton(
          label: messages.navCustomerHistory,
          onPressed: onHistory,
        ),
      ],
    );
  }
}

/// The time left, for TalkBack to query rather than hear every second.
class _Cooldown extends StatelessWidget {
  const _Cooldown(this.remaining);

  final Duration remaining;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final time = PaperPassFormat(messages.localeName).countdown(remaining);
    return Semantics(
      label: messages.ticketLeaveUntilRejoin,
      value: time,
      excludeSemantics: true,
      child: Column(
        spacing: PaperPassMetrics.xs,
        children: [
          Text(
            time,
            textDirection: TextDirection.ltr,
            style: PaperPassTypography.identifier.copyWith(
              color: Theme.of(context).extension<PaperPassColors>()!.onPass,
            ),
          ),
          _PassText(messages.ticketLeaveUntilRejoin),
        ],
      ),
    );
  }
}

/// The Ticket's names and number without the Queue's figures, which no longer
/// say anything about it.
class _LeavePass extends StatelessWidget {
  const _LeavePass({
    required this.ticket,
    required this.stub,
    this.badge,
    this.note,
  });

  final Ticket ticket;
  final Widget stub;
  final Widget? badge;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    final messages = AppLocalizations.of(context)!;
    return PassSurface(
      stub: stub,
      child: Column(
        children: [
          Text(
            ticket.venueName.resolveLocalized(messages),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: colors.passMuted),
          ),
          const SizedBox(height: PaperPassMetrics.xs),
          Text(
            ticket.queueName.resolveLocalized(messages),
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineLarge?.copyWith(
              color: colors.onPass,
            ),
          ),
          if (badge case final badge?) ...[
            const SizedBox(height: PaperPassMetrics.md),
            badge,
          ],
          const SizedBox(height: PaperPassMetrics.sm),
          TicketNumber(ticket.ticketNumber),
          if (note case final note?) ...[
            const SizedBox(height: PaperPassMetrics.xs),
            _PassText(note, emphasized: true),
          ],
        ],
      ),
    );
  }
}

class _PassText extends StatelessWidget {
  const _PassText(this.text, {this.emphasized = false});

  final String text;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    return Text(
      text,
      textAlign: TextAlign.center,
      style: emphasized
          ? theme.textTheme.labelLarge?.copyWith(color: colors.onPass)
          : theme.textTheme.bodySmall?.copyWith(color: colors.passMuted),
    );
  }
}

/// A primary action already under way, announced as it starts.
class _LockedButton extends StatelessWidget {
  const _LockedButton(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: true,
    button: true,
    enabled: false,
    label: label,
    excludeSemantics: true,
    child: DawrPrimaryButton(label: label, onPressed: null),
  );
}
