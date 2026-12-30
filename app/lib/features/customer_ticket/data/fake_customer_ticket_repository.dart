import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';

final class FakeCustomerTicketRepository implements CustomerTicketRepository {
  FakeCustomerTicketRepository({
    required this._backend,
    required this._customerUid,
    required this._displayLabel,
  });

  final FakeBackend _backend;
  final String _customerUid;
  final String Function() _displayLabel;

  @override
  Future<Ticket> joinQueue(String codeOrUrl) async =>
      _backend.joinQueue(_customerUid, _displayLabel(), codeOrUrl);

  @override
  Future<QueuePreview> lookupQueue(String codeOrUrl) async =>
      _backend.lookupQueue(_customerUid, codeOrUrl);

  @override
  Future<CancelTicketResult> cancelTicket(String ticketId) async {
    final canceled = _backend.cancelTicket(_customerUid, ticketId);
    return CancelTicketResult(
      ticket: canceled.ticket,
      cooldownUntil: canceled.cooldownUntil,
    );
  }

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchCustomerActiveTickets() => _backend
      .watchCustomerActiveTickets(_customerUid)
      .map(
        (update) => CustomerTicketSnapshot.server(update.active, [
          for (final ticket in update.finalized)
            (
              ticket: ticket,
              canceledByClosure: _backend.wasCanceledByClosure(ticket.ticketId),
            ),
        ]),
      );

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) => _backend.watchPublicQueueProjection(queueId).map(LiveSnapshot.server);

  @override
  Future<int> readAlertThreshold(String queueId) async =>
      (await watchPublicQueueProjection(queueId).first).data.alertThreshold;

  @override
  Future<TicketHistoryPage> listCustomerTicketHistory({
    int pageSize = 20,
    TicketHistoryCursor? startAfterCursor,
  }) async {
    if (pageSize < 1 || pageSize > 20) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'pageSize'},
      );
    }
    final cursor = startAfterCursor;
    if (cursor != null &&
        (cursor is! _FakeHistoryCursor ||
            cursor.backend != _backend ||
            cursor.customerUid != _customerUid)) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'startAfterCursor'},
      );
    }
    final after = cursor is _FakeHistoryCursor
        ? (finalizedAt: cursor.finalizedAt, ticketId: cursor.ticketId)
        : null;
    final page = _backend.listCustomerTicketHistory(
      _customerUid,
      pageSize: pageSize,
      after: after,
    );
    return TicketHistoryPage(
      items: page.items,
      hasMore: page.hasMore,
      closedTicketIds: {
        for (final ticket in page.items)
          if (_backend.wasCanceledByClosure(ticket.ticketId)) ticket.ticketId,
      },
      nextCursor: page.hasMore
          ? _FakeHistoryCursor(_backend, _customerUid, page.items.last)
          : null,
    );
  }
}

final class _FakeHistoryCursor implements TicketHistoryCursor {
  _FakeHistoryCursor(this.backend, this.customerUid, Ticket ticket)
    : finalizedAt = ticket.finalizedAt!,
      ticketId = ticket.ticketId;

  final FakeBackend backend;
  final String customerUid;
  final DateTime finalizedAt;
  final String ticketId;
}
