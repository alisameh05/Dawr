part of 'fake_backend.dart';

const _walkInLabelMaxLength = 40;

/// Staff and Admin desk commands (API-19, API-20, API-21) and the session
/// Ticket read (API-27) over the shared fake Queue and Ticket state.
///
/// Walk-ins share the app Tickets' counter, so numbering, capacity and the
/// single active turn per Queue behave exactly as for Customers.
extension FakeBackendQueueOps on FakeBackend {
  /// API-19 `addWalkInTicket`.
  Ticket addWalkInTicket(
    CallerIdentity caller, {
    required String requestId,
    required String orgId,
    required String queueId,
    String? walkInLabel,
  }) {
    _requireProvider(caller);
    final id = _requestId(requestId);
    final target = _resource(orgId, 'orgId');
    final targetQueue = _resource(queueId, 'queueId');
    final label = _walkInLabel(walkInLabel);
    final queue = _requireOperator(caller, target, targetQueue);
    final replay = _replayed<Ticket>(
      caller,
      id,
      'addWalkInTicket',
      '$target/$targetQueue',
    );
    if (replay != null) return replay;
    switch (queue.status) {
      case QueueStatus.paused:
        throw const ApiFailure(errorCode: 'queue_paused');
      case QueueStatus.draining || QueueStatus.closed:
        throw const ApiFailure(errorCode: 'queue_closed');
      case QueueStatus.open:
        break;
    }
    final cap = queue.config.capacityCap;
    if (cap != null && queue.countedSessionTickets >= cap) {
      throw const ApiFailure(errorCode: 'queue_capacity_reached');
    }
    final config = queue.config;
    final organization = _organizations[config.orgId]!;
    final sequence = ++queue.lastSequenceNumber;
    final ticket = Ticket(
      ticketId: 'tkt_${(++_nextTicketNumber).toString().padLeft(10, '0')}',
      queueId: config.queueId,
      orgId: config.orgId,
      sessionId: queue.sessionId!,
      orgNameAr: organization.nameAr,
      orgNameEn: organization.nameEn,
      queueNameAr: config.nameAr,
      queueNameEn: config.nameEn,
      ticketNumber: '${config.prefix}-${sequence.toString().padLeft(3, '0')}',
      sequenceNumber: sequence,
      isWalkIn: true,
      customerUid: null,
      displayLabel: label,
      status: TicketStatus.waiting,
      joinedAt: _now,
    );
    queue.countedSessionTickets++;
    queue.waitingTicketIds.add(ticket.ticketId);
    _saveTicket(queue, ticket);
    _remember(caller, id, 'addWalkInTicket', '$target/$targetQueue', ticket);
    return ticket;
  }

  /// API-20 `transitionQueueStatus`.
  QueueTransitionResult transitionQueueStatus(
    CallerIdentity caller, {
    required String orgId,
    required String queueId,
    required QueueTransitionAction action,
  }) {
    _requireProvider(caller);
    final target = _resource(orgId, 'orgId');
    final targetQueue = _resource(queueId, 'queueId');
    final queue = _requireOperator(caller, target, targetQueue);
    final current = queue.status;
    final isEmpty =
        queue.activeTicketId == null && queue.waitingTicketIds.isEmpty;
    final allowed = switch (action) {
      QueueTransitionAction.open => current == QueueStatus.closed,
      QueueTransitionAction.pause => current == QueueStatus.open,
      QueueTransitionAction.resume => current == QueueStatus.paused,
      QueueTransitionAction.closeDrain =>
        current == QueueStatus.open || current == QueueStatus.paused,
      QueueTransitionAction.closeCancel =>
        current == QueueStatus.open ||
            current == QueueStatus.paused ||
            current == QueueStatus.draining,
    };
    if (!allowed) throw const ApiFailure(errorCode: 'invalid_queue_transition');
    var canceled = 0;
    switch (action) {
      case QueueTransitionAction.open || QueueTransitionAction.resume:
        setQueueStatus(targetQueue, QueueStatus.open);
      case QueueTransitionAction.pause:
        setQueueStatus(targetQueue, QueueStatus.paused);
      case QueueTransitionAction.closeDrain:
        setQueueStatus(
          targetQueue,
          isEmpty ? QueueStatus.closed : QueueStatus.draining,
        );
      case QueueTransitionAction.closeCancel:
        canceled =
            queue.waitingTicketIds.length +
            (queue.activeTicketId == null ? 0 : 1);
        setQueueStatus(targetQueue, QueueStatus.closed);
    }
    return QueueTransitionResult(
      queueId: targetQueue,
      status: queue.status,
      sessionId: queue.sessionId,
      canceledTicketCount: canceled,
      updatedAt: queue.updatedAt,
    );
  }

  /// API-21 `advanceTicket`.
  AdvanceTicketResult advanceTicket(
    CallerIdentity caller, {
    required String orgId,
    required String queueId,
    required AdvanceAction action,
    String? requestId,
    String? ticketId,
  }) {
    _requireProvider(caller);
    final target = _resource(orgId, 'orgId');
    final targetQueue = _resource(queueId, 'queueId');
    final callRequest = action == AdvanceAction.callNext
        ? _requestId(requestId ?? '')
        : null;
    final targetTicket = action == AdvanceAction.callNext
        ? null
        : _resource(ticketId ?? '', 'ticketId');
    final queue = _requireOperator(caller, target, targetQueue);
    if (callRequest != null) {
      final replay = _replayed<AdvanceTicketResult>(
        caller,
        callRequest,
        'callNext',
        '$target/$targetQueue',
      );
      if (replay != null) return replay;
    }
    // A command may arrive after the Grace Timer but before the next tick.
    tick();
    final ticket = switch (action) {
      AdvanceAction.callNext => _callNext(queue),
      AdvanceAction.startServing => _startServing(queue, targetTicket!),
      AdvanceAction.complete => _completeServing(queue, targetTicket!),
      AdvanceAction.skip => _skipCalled(queue, targetTicket!),
      AdvanceAction.recall => _recallMissed(queue, targetTicket!),
    };
    final result = AdvanceTicketResult(
      ticket: ticket,
      queueStatus: queue.status,
      effectiveAvgServiceMinutes: queue.config.effectiveAvgServiceMinutes,
    );
    if (callRequest != null) {
      _remember(
        caller,
        callRequest,
        'callNext',
        '$target/$targetQueue',
        result,
      );
    }
    return result;
  }

  /// API-27 `watchActiveSessionTickets`.
  Stream<List<Ticket>> watchActiveSessionTickets(
    CallerIdentity caller, {
    required String orgId,
    required String queueId,
    required String sessionId,
    required Set<TicketStatus> statuses,
  }) => _watchLive(
    orgId: orgId,
    queueId: queueId,
    read: () {
      _requireProvider(caller);
      final target = _resource(orgId, 'orgId');
      final targetQueue = _resource(queueId, 'queueId');
      final session = _resource(sessionId, 'sessionId');
      _requireOperator(caller, target, targetQueue);
      const allowed = {
        TicketStatus.waiting,
        TicketStatus.called,
        TicketStatus.serving,
        TicketStatus.missed,
      };
      if (statuses.isEmpty || !allowed.containsAll(statuses)) {
        throw _invalid('statuses');
      }
      final tickets = [
        for (final ticket in _tickets.values)
          if (ticket.queueId == targetQueue &&
              ticket.sessionId == session &&
              statuses.contains(ticket.status))
            ticket,
      ]..sort((a, b) => a.sequenceNumber.compareTo(b.sequenceNumber));
      return List<Ticket>.unmodifiable(tickets);
    },
  );

  /// Live role and assignment check on every call (AD-05, R-04).
  _QueueState _requireOperator(
    CallerIdentity caller,
    String orgId,
    String queueId,
  ) {
    final organization = _liveOrg(orgId);
    final isAdmin = organization.adminUid == caller.uid;
    final member = _directory.staff[caller.uid];
    if (!isAdmin && member?.orgId != orgId) {
      throw const ApiFailure(errorCode: 'forbidden_org_access');
    }
    final queue = _orgQueue(orgId, queueId);
    if (!isAdmin && !member!.assignedQueueIds.contains(queueId)) {
      throw const ApiFailure(errorCode: 'forbidden_org_access');
    }
    return queue;
  }

  Ticket _callNext(_QueueState queue) {
    if (queue.activeTicketId != null) {
      throw const ApiFailure(errorCode: 'active_slot_occupied');
    }
    if (queue.status == QueueStatus.closed || queue.waitingTicketIds.isEmpty) {
      throw const ApiFailure(errorCode: 'queue_empty');
    }
    final now = _now;
    final ticket = _tickets[queue.waitingTicketIds.removeAt(0)]!.copyWith(
      status: TicketStatus.called,
      calledAt: now,
      graceExpiresAt: now.add(
        Duration(minutes: queue.config.graceTimerMinutes),
      ),
    );
    queue.activeTicketId = ticket.ticketId;
    _saveTicket(queue, ticket);
    return ticket;
  }

  Ticket _startServing(_QueueState queue, String ticketId) {
    _requireTicket(queue, ticketId, TicketStatus.called);
    return startServing(queue.config.queueId);
  }

  Ticket _completeServing(_QueueState queue, String ticketId) {
    _requireTicket(queue, ticketId, TicketStatus.serving);
    return complete(queue.config.queueId);
  }

  Ticket _skipCalled(_QueueState queue, String ticketId) {
    final ticket = _requireTicket(queue, ticketId, TicketStatus.called);
    final missed = ticket.copyWith(
      status: TicketStatus.missed,
      finalizedAt: _now,
    );
    _finishSlot(queue, missed);
    return missed;
  }

  Ticket _recallMissed(_QueueState queue, String ticketId) {
    final ticket = _requireTicket(queue, ticketId, TicketStatus.missed);
    if (queue.status != QueueStatus.open &&
        queue.status != QueueStatus.draining) {
      throw const ApiFailure(errorCode: 'recall_session_closed');
    }
    if (ticket.sessionId != queue.sessionId) {
      throw const ApiFailure(errorCode: 'recall_session_closed');
    }
    if (queue.activeTicketId != null) {
      throw const ApiFailure(errorCode: 'active_slot_occupied');
    }
    final now = _now;
    // A recalled Ticket is no longer finalized, which `copyWith` cannot clear.
    final recalled = Ticket(
      ticketId: ticket.ticketId,
      queueId: ticket.queueId,
      orgId: ticket.orgId,
      sessionId: ticket.sessionId,
      orgNameAr: ticket.orgNameAr,
      orgNameEn: ticket.orgNameEn,
      queueNameAr: ticket.queueNameAr,
      queueNameEn: ticket.queueNameEn,
      ticketNumber: ticket.ticketNumber,
      sequenceNumber: ticket.sequenceNumber,
      isWalkIn: ticket.isWalkIn,
      customerUid: ticket.customerUid,
      displayLabel: ticket.displayLabel,
      status: TicketStatus.called,
      joinedAt: ticket.joinedAt,
      calledAt: now,
      graceExpiresAt: now.add(
        Duration(minutes: queue.config.graceTimerMinutes),
      ),
      reviewed: ticket.reviewed,
    );
    queue.activeTicketId = recalled.ticketId;
    _saveTicket(queue, recalled);
    return recalled;
  }

  /// A Ticket of this Queue in the expected [status], else the contracted
  /// `not_found` or `invalid_ticket_state` failure.
  Ticket _requireTicket(
    _QueueState queue,
    String ticketId,
    TicketStatus status,
  ) {
    final ticket = _tickets[ticketId];
    if (ticket == null || ticket.queueId != queue.config.queueId) {
      throw const ApiFailure(errorCode: 'not_found');
    }
    if (ticket.status != status) {
      throw const ApiFailure(errorCode: 'invalid_ticket_state');
    }
    return ticket;
  }

  String? _walkInLabel(String? raw) {
    if (raw == null) return null;
    if (_controlCharacter.hasMatch(raw)) throw _invalid('walkInLabel');
    final value = raw.trim();
    if (value.isEmpty) return null;
    if (value.length > _walkInLabelMaxLength) throw _invalid('walkInLabel');
    return value;
  }
}
