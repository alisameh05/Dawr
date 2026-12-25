part of 'fake_backend.dart';

/// What API-03 `deleteAccount` changes outside the account itself.
extension FakeBackendAccounts on FakeBackend {
  /// Cancels the account's Waiting and Called Tickets, takes the name off every
  /// Ticket it ever had and ends its Staff membership. Returns the canceled
  /// Ticket IDs, oldest first.
  ///
  /// Throws `org_must_be_deleted` before changing anything while the account
  /// owns an Organization.
  List<String> eraseAccount(String uid) {
    final membership = _directory.staff[uid];
    if (membership == null && _membershipOrg(uid) != null) {
      throw const ApiFailure(errorCode: 'org_must_be_deleted');
    }
    final canceled = <String>[];
    final changedQueues = <_QueueState>{};
    final own = _tickets.values
        .where((ticket) => ticket.customerUid == uid)
        .toList();
    for (var ticket in own) {
      final queue = _queueById(ticket.queueId);
      // A desk still lists the Tickets of its current session.
      if (ticket.sessionId == queue.sessionId) changedQueues.add(queue);
      if (ticket.status.canBeCanceled) {
        final at = _ticketTransitionTime(ticket.calledAt);
        ticket = _cancelInQueue(queue, ticket, at);
        canceled.add(ticket.ticketId);
      }
      _tickets[ticket.ticketId] = ticket.copyWith(
        status: ticket.status,
        customerUid: const FieldPatch.set(null),
        displayLabel: const FieldPatch.set('Deleted User'),
      );
    }
    // Only now, so that no snapshot carries the name. Nothing is reported as
    // finalized: the person asked for this and needs no alert about it.
    changedQueues.forEach(_publishProjection);
    if (own.isNotEmpty) _publishActiveTickets(uid, finalized: const []);
    if (membership != null) {
      _directory.staff.remove(uid);
      _directory.orgChanges.add(membership.orgId);
    }
    return canceled;
  }
}
