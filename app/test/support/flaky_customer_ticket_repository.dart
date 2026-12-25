import 'dart:async';

import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';

/// Wraps a [CustomerTicketRepository] so that a test can hold a call, refuse it
/// or lose its reply: a lost command is applied and then throws, as when a
/// reply never arrives. It records what it was sent.
final class FlakyCustomerTicketRepository implements CustomerTicketRepository {
  FlakyCustomerTicketRepository(this._inner);

  final CustomerTicketRepository _inner;

  /// Errors thrown, one per command, after the command was applied.
  final lostResponses = <Object>[];

  /// Errors thrown, one per command, before the command is applied.
  final rejections = <Object>[];

  /// Errors thrown, one per lookup.
  final lookupFailures = <Object>[];

  /// Makes every read of a public Queue fail while set.
  Object? queueReadFailure;

  /// Served instead of the public Queue while set, to whoever reads it first.
  Stream<LiveSnapshot<PublicQueueProjection>>? queueReads;

  /// Lookups and commands wait for these while set.
  Future<void>? lookupGate;
  Future<void>? commandGate;

  /// A command that was applied waits for this before it answers.
  Future<void>? replyGate;

  /// What was sent, in order: codes, codes and Ticket IDs.
  final lookups = <String>[];
  final joins = <String>[];
  final cancels = <String>[];

  Future<T> _command<T>(Future<T> Function() send) async {
    await commandGate;
    if (rejections.isNotEmpty) throw rejections.removeAt(0);
    final result = await send();
    await replyGate;
    if (lostResponses.isNotEmpty) throw lostResponses.removeAt(0);
    return result;
  }

  @override
  Future<QueuePreview> lookupQueue(String codeOrUrl) async {
    lookups.add(codeOrUrl);
    await lookupGate;
    if (lookupFailures.isNotEmpty) throw lookupFailures.removeAt(0);
    return _inner.lookupQueue(codeOrUrl);
  }

  @override
  Future<Ticket> joinQueue(String codeOrUrl) {
    joins.add(codeOrUrl);
    return _command(() => _inner.joinQueue(codeOrUrl));
  }

  @override
  Future<CancelTicketResult> cancelTicket(String ticketId) {
    cancels.add(ticketId);
    return _command(() => _inner.cancelTicket(ticketId));
  }

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchCustomerActiveTickets() =>
      _inner.watchCustomerActiveTickets();

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) {
    final failure = queueReadFailure;
    if (failure == null) {
      return queueReads ?? _inner.watchPublicQueueProjection(queueId);
    }
    // A cancel future from this zone: the built-in one never completes under
    // the test's fake async.
    final reply = StreamController<LiveSnapshot<PublicQueueProjection>>(
      onCancel: () => Future<void>.value(),
    )..addError(failure);
    return reply.stream;
  }

  @override
  Future<int> readAlertThreshold(String queueId) =>
      _inner.readAlertThreshold(queueId);

  @override
  Future<TicketHistoryPage> listCustomerTicketHistory({
    int pageSize = 20,
    TicketHistoryCursor? startAfterCursor,
  }) => _inner.listCustomerTicketHistory(
    pageSize: pageSize,
    startAfterCursor: startAfterCursor,
  );
}
