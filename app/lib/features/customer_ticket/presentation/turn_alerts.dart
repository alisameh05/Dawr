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
  const CustomerAlerts({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(customerTicketRepositoryProvider);
    return _AlertDisplay(repo: repo, child: child);
  }
}

final _turnAlertsProvider = StreamProvider.autoDispose
    .family<TurnAlert, CustomerTicketRepository>((ref, repo) {
      final events = StreamController<TurnAlert>();
      final feed = _AlertFeed(ref, repo, events.add);
      ref.listen(activeTicketsProvider(repo), (_, next) {
        if (next case AsyncData(:final value) when !value.isFromCache) {
          feed.update(value);
        }
      }, fireImmediately: true);
      ref.listen(offlineGuardProvider.select((status) => status.isOffline), (
        before,
        offline,
      ) {
        if (before == true && !offline) feed.refreshThresholds();
      });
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
  final _thresholdRequests = <String, ({DateTime updatedAt, Object token})>{};
  final _subscriptions =
      <
        String,
        ProviderSubscription<AsyncValue<LiveSnapshot<PublicQueueProjection>>>
      >{};

  void update(LiveSnapshot<List<Ticket>> snapshot) {
    final tickets = snapshot.data;
    final ids = tickets.map((ticket) => ticket.ticketId).toSet();
    for (final ticket in _active.values) {
      if (!ids.contains(ticket.ticketId)) _departed[ticket.ticketId] = ticket;
    }
    if (snapshot case CustomerTicketSnapshot(:final finalized)) {
      for (final event in finalized) {
        _departed.remove(event.ticket.ticketId);
        _engine
            .observeTicket(
              event.ticket,
              canceledByClosure: event.canceledByClosure,
            )
            .forEach(emit);
      }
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

  void refreshThresholds() {
    for (final subscription in _subscriptions.values) {
      final snapshot = subscription.read().value;
      if (snapshot != null && !snapshot.isFromCache) {
        unawaited(_readThreshold(snapshot.data));
      }
    }
  }

  void _syncSubscriptions() {
    final queueIds = _active.values.map((ticket) => ticket.queueId).toSet();
    for (final queueId in queueIds) {
      if (_subscriptions.containsKey(queueId)) continue;
      final key = (repository: repository, queueId: queueId);
      _subscriptions[queueId] = ref.listen(projectionProvider(key), (_, next) {
        if (next case AsyncData(:final value) when !value.isFromCache) {
          final queue = value.data;
          _engine.observeProjection(queue).forEach(emit);
          unawaited(_readThreshold(queue));
        }
      }, fireImmediately: true);
    }
    for (final queueId in _subscriptions.keys.toList()) {
      if (!queueIds.contains(queueId)) {
        _subscriptions.remove(queueId)!.close();
        _thresholdRequests.remove(queueId);
      }
    }
  }

  Future<void> _readThreshold(PublicQueueProjection queue) async {
    final queueId = queue.queueId;
    final existing = _thresholdRequests[queueId];
    if (existing != null && queue.updatedAt.isBefore(existing.updatedAt)) {
      return;
    }
    final token = Object();
    _thresholdRequests[queueId] = (updatedAt: queue.updatedAt, token: token);
    try {
      final threshold = await repository.readAlertThreshold(queueId);
      if (ref.mounted && _thresholdRequests[queueId]?.token == token) {
        _engine.observeThreshold(queue, threshold).forEach(emit);
      }
    } on Exception {
      // Other alert types remain available if the threshold is unavailable.
    }
  }
}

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
    );
  }
}
