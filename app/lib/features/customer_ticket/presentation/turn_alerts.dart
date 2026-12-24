import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/domain/turn_alert_engine.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_providers.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_session.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Keeps the Customer's alert feed active across tabs and detail routes.
class CustomerAlerts extends ConsumerWidget {
  const CustomerAlerts({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(customerTicketRepositoryProvider);
    if (repo == null) return const SizedBox.shrink();
    return _AlertDisplay(key: ObjectKey(repo), repo: repo);
  }
}

final _turnAlertsProvider = StreamProvider.autoDispose
    .family<TurnAlert, CustomerTicketRepository>(
      (ref, repo) => ref.watch(ticketSessionProvider(repo).notifier).alerts,
    );

class _AlertDisplay extends ConsumerStatefulWidget {
  const _AlertDisplay({required this.repo, super.key});

  final CustomerTicketRepository repo;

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

  @override
  void dispose() {
    for (final timer in _visible.values) {
      timer.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(_turnAlertsProvider(widget.repo), (_, next) {
      final alert = next.value;
      if (next is! AsyncData<TurnAlert> || alert == null) return;
      _show(alert);
    });
    if (_visible.isEmpty) return const SizedBox.shrink();
    return SafeArea(
      bottom: false,
      top: !ref.watch(offlineGuardProvider).isOffline,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .32,
        ),
        child: SingleChildScrollView(
          primary: false,
          child: Column(
            children: [
              for (final alert in _visible.keys.toList().reversed)
                _banner(alert),
            ],
          ),
        ),
      ),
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
                  expiresAt.difference(calledAt).inMinutes,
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
