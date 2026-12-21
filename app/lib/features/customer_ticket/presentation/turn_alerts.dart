import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/domain/turn_alert_engine.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_providers.dart';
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
    .family<TurnAlert, CustomerTicketRepository>((ref, repo) {
      final events = StreamController<TurnAlert>();
      final feed = _AlertFeed(ref, repo, events.add);
      ref.listen(activeTicketsProvider(repo), (_, next) {
        final snapshot = next.value;
        if (snapshot != null && !snapshot.isFromCache) {
          feed.update(snapshot.data);
        }
      }, fireImmediately: true);
      ref.onDispose(() => unawaited(events.close()));
      return events.stream;
    });

class _AlertFeed {
  _AlertFeed(this.ref, this.repository, this.emit);

  final Ref ref;
  final CustomerTicketRepository repository;
  final void Function(TurnAlert) emit;
  final _engine = TurnAlertEngine();
  final _active = <String, Ticket>{};
  final _departed = <String, Ticket>{};
  final _reading = <String>{};
  final _subscriptions =
      <
        String,
        ProviderSubscription<AsyncValue<LiveSnapshot<PublicQueueProjection>>>
      >{};

  void update(List<Ticket> tickets) {
    final ids = tickets.map((ticket) => ticket.ticketId).toSet();
    for (final ticket in _active.values) {
      if (!ids.contains(ticket.ticketId)) _departed[ticket.ticketId] = ticket;
    }
    _active.clear();
    for (final ticket in tickets) {
      _engine.observeTicket(ticket).forEach(emit);
      final current = _engine.activeTicket(ticket.ticketId);
      if (current == null) continue;
      _active[ticket.ticketId] = current;
      _departed.remove(ticket.ticketId);
    }
    _syncSubscriptions();
    for (final ticket in _departed.values) {
      if (_reading.add(ticket.ticketId)) {
        unawaited(_readTerminal(ticket.ticketId));
      }
    }
  }

  Future<void> _readTerminal(String ticketId) async {
    try {
      final result = await findFinalizedTicket(repository, ticketId);
      if (!ref.mounted || !_departed.containsKey(ticketId) || result == null) {
        return;
      }
      _departed.remove(ticketId);
      _engine
          .observeTicket(
            result.ticket,
            canceledByClosure: result.canceledByClosure,
          )
          .forEach(emit);
    } on Exception {
      // A later fresh active snapshot retries the read. Do not infer which
      // terminal status was reached from a missing Ticket.
    } finally {
      _reading.remove(ticketId);
    }
  }

  void _syncSubscriptions() {
    final queueIds = _active.values.map((ticket) => ticket.queueId).toSet();
    for (final queueId in queueIds) {
      if (_subscriptions.containsKey(queueId)) continue;
      final key = (repository: repository, queueId: queueId);
      _subscriptions[queueId] = ref.listen(projectionProvider(key), (_, next) {
        final snapshot = next.value;
        if (snapshot != null && !snapshot.isFromCache) {
          _engine.observeProjection(snapshot.data).forEach(emit);
        }
      }, fireImmediately: true);
      unawaited(_readThreshold(queueId));
    }
    for (final queueId in _subscriptions.keys.toList()) {
      if (!queueIds.contains(queueId)) {
        _subscriptions.remove(queueId)!.close();
      }
    }
  }

  Future<void> _readThreshold(String queueId) async {
    try {
      final threshold = await repository.readAlertThreshold(queueId);
      if (ref.mounted) {
        _engine.observeThreshold(queueId, threshold).forEach(emit);
      }
    } on Exception {
      // Other alert types remain available if the threshold is unavailable.
    }
  }
}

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
    final (message, icon) = switch (alert.kind) {
      TurnAlertKind.approaching => (
        m.alertApproaching(queue, number),
        Icons.schedule,
      ),
      TurnAlertKind.called => (
        calledAt == null || expiresAt == null
            ? m.alertCalledNoTimer(queue, number)
            : m.alertCalled(
                queue,
                number,
                format.durationMinutes(
                  expiresAt.difference(calledAt).inMinutes,
                ),
              ),
        Icons.notifications_active_outlined,
      ),
      TurnAlertKind.missed => (
        m.alertMissed(queue, number),
        Icons.event_busy_outlined,
      ),
      TurnAlertKind.paused => (
        m.alertPaused(queue, number),
        Icons.pause_circle_outline,
      ),
      TurnAlertKind.closed => (
        m.alertClosed(queue, number),
        Icons.cancel_outlined,
      ),
    };
    return StatusBanner(
      key: ValueKey(alert.id),
      message: message,
      icon: icon,
      warning: switch (alert.kind) {
        TurnAlertKind.missed ||
        TurnAlertKind.paused ||
        TurnAlertKind.closed => true,
        _ => false,
      },
    );
  }
}
