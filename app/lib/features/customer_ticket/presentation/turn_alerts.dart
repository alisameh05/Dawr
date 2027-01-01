import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/domain/leave_status.dart';
import 'package:dawr/features/customer_ticket/domain/turn_alert_engine.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_providers.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_session.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Keeps the Customer's alert feed active across tabs and detail routes.
class CustomerAlerts extends ConsumerWidget {
  const CustomerAlerts({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(customerTicketRepositoryProvider);
    return _AlertDisplay(repo: repo, child: child);
  }
}

final _turnAlertsProvider = StreamProvider.autoDispose
    .family<TurnAlert, CustomerTicketRepository>(
      (ref, repo) => ref.watch(ticketSessionProvider(repo).notifier).alerts,
    );

class _AlertDisplay extends ConsumerStatefulWidget {
  const _AlertDisplay({required this.repo, required this.child});

  final CustomerTicketRepository? repo;
  final Widget child;

  @override
  ConsumerState<_AlertDisplay> createState() => _AlertDisplayState();
}

class _AlertDisplayState extends ConsumerState<_AlertDisplay> {
  final _visible = <TurnAlert, Timer>{};

  void _show(TurnAlert alert) {
    final timer = Timer(const Duration(seconds: 5), () {
      setState(() => _visible.remove(alert));
    });
    setState(() {
      _visible.removeWhere((previous, timer) {
        if (previous.ticket.ticketId != alert.ticket.ticketId) return false;
        timer.cancel();
        return true;
      });
      _visible[alert] = timer;
    });
    unawaited(_play(alert.id));
  }

  Future<void> _play(String eventId) async {
    try {
      await ref.read(chimePlayerProvider).play(eventId);
    } catch (_) {
      // Visual and spoken text remain available if the device cannot play sound.
    }
  }

  /// Tells of a leave confirmed after its Live Ticket was left, as there is no
  /// receipt to see and the Ticket just goes from Home.
  void _tellOfLeave(Ticket ticket) {
    final messages = AppLocalizations.of(context)!;
    final format = PaperPassFormat(messages.localeName);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          messages.ticketLeaveConfirmed(
            format.identifier(ticket.ticketNumber),
            format.durationMinutes(queueRejoinCooldown.inMinutes),
          ),
        ),
      ),
    );
  }

  @override
  void didUpdateWidget(_AlertDisplay oldWidget) {
    super.didUpdateWidget(oldWidget);
    // One Customer's alerts must never show to the next.
    if (!identical(oldWidget.repo, widget.repo)) _clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  void _clear() {
    for (final timer in _visible.values) {
      timer.cancel();
    }
    _visible.clear();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.repo case final repo?) {
      ref.listen(_turnAlertsProvider(repo), (_, next) {
        final alert = next.value;
        if (next is! AsyncData<TurnAlert> || alert == null) return;
        _show(alert);
      });
      final session = ticketSessionProvider(repo);
      ref.listen(session.select((session) => session.leaves), (before, now) {
        // Signing out ends this only with the next frame.
        if (!identical(ref.read(customerTicketRepositoryProvider), repo)) {
          return;
        }
        final isShowing = ref.read(session.notifier).isShowing;
        for (final MapEntry(key: ticketId, value: leave) in now.entries) {
          if (leave is LeftQueue &&
              before?[ticketId] is! LeftQueue &&
              !(isShowing?.call(ticketId) ?? false)) {
            _tellOfLeave(leave.ticket);
          }
        }
      });
    }
    return BannerStack(
      banner: _visible.isEmpty
          ? null
          : Column(
              children: [
                for (final alert in _visible.keys.toList().reversed)
                  _banner(alert),
              ],
            ),
      maxHeightFactor: .32,
      child: widget.child,
    );
  }

  Widget _banner(TurnAlert alert) {
    final m = AppLocalizations.of(context)!;
    final ticket = alert.ticket;
    final locale = Localizations.localeOf(context).languageCode;
    final format = PaperPassFormat(locale);
    final queue = BilingualName(
      arabic: ticket.queueNameAr,
      english: ticket.queueNameEn,
    ).resolve(locale, unnamed: m.unnamedPlaceholder);
    final number = format.identifier(ticket.ticketNumber);
    final calledAt = ticket.calledAt;
    final expiresAt = ticket.graceExpiresAt;
    final (message, icon, warning) = switch (alert.kind) {
      TurnAlertKind.approaching => (
        m.alertApproaching(queue, number),
        Icons.schedule,
        false,
      ),
      TurnAlertKind.called => (
        calledAt == null || expiresAt == null
            ? m.alertCalledNoTimer(queue, number)
            : !expiresAt.isAfter(ref.read(clockProvider).now())
            ? m.alertCalledExpired(queue, number)
            : m.alertCalled(
                queue,
                number,
                format.durationMinutes(
                  alert.id.startsWith('push:')
                      ? ((expiresAt.difference(calledAt).inMilliseconds +
                                    59999) ~/
                                60000)
                            .clamp(1, 1 << 30)
                      : expiresAt.difference(calledAt).inMinutes,
                ),
              ),
        Icons.notifications_active_outlined,
        false,
      ),
      TurnAlertKind.missed => (
        m.alertMissed(queue, number),
        Icons.event_busy_outlined,
        true,
      ),
      TurnAlertKind.paused => (
        m.alertPaused(queue, number),
        Icons.pause_circle_outline,
        true,
      ),
      TurnAlertKind.closed => (
        m.alertClosed(queue, number),
        Icons.cancel_outlined,
        true,
      ),
    };
    return StatusBanner(
      key: ValueKey(alert.id),
      message: message,
      icon: icon,
      warning: warning,
      ringing: alert.kind == TurnAlertKind.called,
    );
  }
}
