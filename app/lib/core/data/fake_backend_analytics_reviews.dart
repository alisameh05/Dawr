part of 'fake_backend.dart';

/// Analytics (API-29) and private Review (API-18, API-30) operations over the
/// shared fake Organization, Staff, Queue, and Ticket state.
extension FakeBackendAnalyticsReviews on FakeBackend {
  /// Returns Queue configs belonging to [orgId] for display labels.
  List<QueueConfig> queuesForOrganization(
    String orgId, {
    bool includeArchived = false,
  }) => List.unmodifiable([
    for (final queue in _queues.values)
      if (queue.config.orgId == orgId &&
          (includeArchived || !queue.config.archived))
        queue.config,
  ]);

  /// Simulates manual Staff Skip (`called` -> `missed`, no auto-call next).
  Ticket skip(String queueId) {
    final queue = _queueById(queueId);
    final ticket = _requireSlot(queue, TicketStatus.called);
    final missed = ticket.copyWith(
      status: TicketStatus.missed,
      finalizedAt: _now,
    );
    _finishSlot(queue, missed);
    return missed;
  }

  /// Simulates EV-02 hourly auto-close of a stuck `serving` Ticket (excluded
  /// from valid service durations and completion rate per PRD R-13, R-19).
  Ticket autoCloseServing(String queueId) {
    final queue = _queueById(queueId);
    final ticket = _requireSlot(queue, TicketStatus.serving);
    final now = _now;
    final autoClosed = ticket.copyWith(
      status: TicketStatus.completedAutoClosed,
      completedAt: now,
      finalizedAt: now,
    );
    _finishSlot(queue, autoClosed);
    return autoClosed;
  }

  void _recordValidServiceDuration(
    _QueueState queue,
    String ticketId,
    int serviceSeconds,
  ) {
    if (serviceSeconds < 15 || serviceSeconds > 7200) return;
    final window = queue.rollingValidServiceSeconds;
    if (window.length >= 3 &&
        serviceSeconds > 3 * queue.config.effectiveAvgServiceMinutes * 60) {
      return;
    }
    _validServiceTicketIds.add(ticketId);
    window.add(serviceSeconds);
    if (window.length > 20) {
      window.removeAt(0);
    }
    if (window.length >= 3) {
      final meanSeconds = window.reduce((a, b) => a + b) / window.length;
      queue.config = _configWith(
        queue.config,
        effectiveAvgServiceMinutes: meanSeconds / 60,
      );
    }
  }

  void _seedPrimaryHistory() {
    final todayCairo = CairoTime.dateString(_now);
    final twoDaysAgo = CairoTime.addDays(todayCairo, -2);
    final sixDaysAgo = CairoTime.addDays(todayCairo, -6);

    DateTime cairoWall(String dateCairo, int hour, int minute) {
      final startOfDay = CairoTime.staffReadableUntil(
        CairoTime.addDays(dateCairo, -1),
      );
      return startOfDay.add(Duration(hours: hour, minutes: minute));
    }

    var seedSeq = 0;
    Ticket addSeedTicket({
      required String dateCairo,
      required int hour,
      required int minute,
      required TicketStatus status,
      int waitMinutes = 6,
      int serviceMinutes = 4,
    }) {
      seedSeq++;
      final id = 'tkt_seed_${seedSeq.toString().padLeft(4, '0')}';
      final number = 'A-${(800 + seedSeq).toString().padLeft(3, '0')}';
      final servingStart = cairoWall(dateCairo, hour, minute);
      final joinedAt = servingStart.subtract(Duration(minutes: waitMinutes));
      final completedAt = servingStart.add(Duration(minutes: serviceMinutes));
      final queue = _queues[FakeBackend.primaryQueueId]!;
      final org = _organizations[FakeBackend.primaryOrgId]!;
      final isServed =
          status == TicketStatus.completed ||
          status == TicketStatus.completedAutoClosed;
      final isManualComplete = status == TicketStatus.completed;
      final ticket = Ticket(
        ticketId: id,
        queueId: FakeBackend.primaryQueueId,
        orgId: FakeBackend.primaryOrgId,
        sessionId: 'ses_${FakeBackend.primaryQueueId}_seed',
        orgNameAr: org.nameAr,
        orgNameEn: org.nameEn,
        queueNameAr: queue.config.nameAr,
        queueNameEn: queue.config.nameEn,
        ticketNumber: number,
        sequenceNumber: 800 + seedSeq,
        isWalkIn: false,
        customerUid: 'seed_customer_$seedSeq',
        displayLabel: 'Seed Visitor $seedSeq',
        status: status,
        joinedAt: joinedAt,
        calledAt: isServed ? joinedAt.add(const Duration(minutes: 4)) : null,
        servingStartedAt: isServed ? servingStart : null,
        completedAt: isServed ? completedAt : null,
        finalizedAt: isServed
            ? completedAt
            : joinedAt.add(const Duration(minutes: 3)),
        waitDurationSeconds: isServed ? waitMinutes * 60 : null,
        serviceDurationSeconds: isManualComplete ? serviceMinutes * 60 : null,
      );
      _tickets[id] = ticket;
      if (isManualComplete) {
        _validServiceTicketIds.add(id);
      }
      return ticket;
    }

    // Today's seeded activity (spread across Cairo hours 09, 10, 11, 14).
    final r1 = addSeedTicket(
      dateCairo: todayCairo,
      hour: 9,
      minute: 10,
      status: TicketStatus.completed,
      waitMinutes: 5,
      serviceMinutes: 4,
    );
    final r2 = addSeedTicket(
      dateCairo: todayCairo,
      hour: 9,
      minute: 35,
      status: TicketStatus.completed,
      waitMinutes: 7,
      serviceMinutes: 5,
    );
    addSeedTicket(
      dateCairo: todayCairo,
      hour: 10,
      minute: 5,
      status: TicketStatus.completed,
      waitMinutes: 8,
      serviceMinutes: 4,
    );
    addSeedTicket(
      dateCairo: todayCairo,
      hour: 10,
      minute: 30,
      status: TicketStatus.completedAutoClosed,
      waitMinutes: 6,
    );
    addSeedTicket(
      dateCairo: todayCairo,
      hour: 11,
      minute: 15,
      status: TicketStatus.completed,
      waitMinutes: 4,
      serviceMinutes: 3,
    );
    addSeedTicket(
      dateCairo: todayCairo,
      hour: 14,
      minute: 20,
      status: TicketStatus.completed,
      waitMinutes: 6,
      serviceMinutes: 4,
    );
    addSeedTicket(
      dateCairo: todayCairo,
      hour: 14,
      minute: 45,
      status: TicketStatus.missed,
    );
    addSeedTicket(
      dateCairo: todayCairo,
      hour: 15,
      minute: 0,
      status: TicketStatus.canceled,
    );

    // Earlier days in Last 7 Days range.
    final r3 = addSeedTicket(
      dateCairo: twoDaysAgo,
      hour: 10,
      minute: 0,
      status: TicketStatus.completed,
      waitMinutes: 9,
      serviceMinutes: 5,
    );
    addSeedTicket(
      dateCairo: twoDaysAgo,
      hour: 11,
      minute: 0,
      status: TicketStatus.completed,
      waitMinutes: 5,
      serviceMinutes: 4,
    );
    addSeedTicket(
      dateCairo: twoDaysAgo,
      hour: 13,
      minute: 30,
      status: TicketStatus.completed,
      waitMinutes: 6,
      serviceMinutes: 4,
    );
    addSeedTicket(
      dateCairo: sixDaysAgo,
      hour: 9,
      minute: 15,
      status: TicketStatus.completed,
      waitMinutes: 4,
      serviceMinutes: 3,
    );
    addSeedTicket(
      dateCairo: sixDaysAgo,
      hour: 12,
      minute: 0,
      status: TicketStatus.completed,
      waitMinutes: 7,
      serviceMinutes: 5,
    );

    void addSeedReview(
      Ticket ticket, {
      required int rating,
      required String? comment,
      required Duration delayAfterCompletion,
    }) {
      final reviewId =
          'rev_${(++_nextReviewNumber).toString().padLeft(10, '0')}';
      _reviews[reviewId] = Review(
        reviewId: reviewId,
        orgId: ticket.orgId,
        queueId: ticket.queueId,
        ticketId: ticket.ticketId,
        ticketNumber: ticket.ticketNumber,
        rating: rating,
        comment: comment,
        createdAt: ticket.completedAt!.add(delayAfterCompletion),
      );
      _tickets[ticket.ticketId] = ticket.copyWith(
        status: ticket.status,
        reviewed: true,
      );
    }

    addSeedReview(
      r1,
      rating: 5,
      comment: 'خدمة سريعة ومنظمة جدًا عند الشباك.',
      delayAfterCompletion: const Duration(minutes: 10),
    );
    addSeedReview(
      r2,
      rating: 4,
      comment: 'Clear waiting updates and friendly desk staff.',
      delayAfterCompletion: const Duration(minutes: 15),
    );
    addSeedReview(
      r3,
      rating: 3,
      comment: null,
      delayAfterCompletion: const Duration(minutes: 25),
    );
  }

  /// Derives API-29 `DailyQueueStats` from finalized Tickets in the shared fake
  /// store, honoring `Africa/Cairo` day/hour boundaries and live role checks.
  List<DailyQueueStats> queryDailyQueueStats(
    String? callerUid, {
    required String orgId,
    String? queueId,
    required String startDateCairo,
    required String endDateCairo,
  }) {
    if (callerUid == null) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    if (!_resourceId.hasMatch(orgId)) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'orgId'},
      );
    }
    if (queueId != null && !_resourceId.hasMatch(queueId)) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'queueId'},
      );
    }
    final start = CairoTime.tryParseDate(startDateCairo);
    if (start == null) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'startDateCairo'},
      );
    }
    final end = CairoTime.tryParseDate(endDateCairo);
    if (end == null || end.isBefore(start)) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'endDateCairo'},
      );
    }

    final org = _organizations[orgId];
    if (org == null || _directory.deletedOrganizations.contains(orgId)) {
      throw const ApiFailure(errorCode: 'forbidden_org_access');
    }
    final isAdmin = org.adminUid == callerUid;
    if (!isAdmin) {
      final member = _directory.staff[callerUid];
      final todayCairo = CairoTime.dateString(_now);
      final targetQueue = queueId == null ? null : _queues[queueId];
      if (member == null ||
          member.orgId != orgId ||
          queueId == null ||
          !member.assignedQueueIds.contains(queueId) ||
          targetQueue == null ||
          targetQueue.config.orgId != orgId ||
          targetQueue.config.archived ||
          startDateCairo != todayCairo ||
          endDateCairo != todayCairo ||
          !_now.isBefore(CairoTime.staffReadableUntil(todayCairo))) {
        throw const ApiFailure(errorCode: 'forbidden_org_access');
      }
    }

    final buckets = <(String, String), _StatsAccumulator>{};
    for (final ticket in _tickets.values) {
      if (ticket.orgId != orgId) continue;
      if (queueId != null && ticket.queueId != queueId) continue;
      if (ticket.finalizedAt == null) continue;
      final dateCairo = CairoTime.dateString(ticket.joinedAt);
      if (dateCairo.compareTo(startDateCairo) < 0 ||
          dateCairo.compareTo(endDateCairo) > 0) {
        continue;
      }
      final acc = buckets.putIfAbsent(
        (dateCairo, ticket.queueId),
        () => _StatsAccumulator(
          orgId: orgId,
          queueId: ticket.queueId,
          dateCairo: dateCairo,
        ),
      );
      acc.add(
        ticket,
        isValidService: _validServiceTicketIds.contains(ticket.ticketId),
      );
    }

    final sortedKeys = buckets.keys.toList()
      ..sort((a, b) {
        final byDate = a.$1.compareTo(b.$1);
        return byDate != 0 ? byDate : a.$2.compareTo(b.$2);
      });
    return List.unmodifiable([
      for (final key in sortedKeys) buckets[key]!.toStats(),
    ]);
  }

  /// API-18: submits a one-time private Review for a Completed Ticket within 24h.
  Review submitReview(
    String customerUid, {
    required String ticketId,
    required int rating,
    String? comment,
  }) {
    if (!_resourceId.hasMatch(ticketId)) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'ticketId'},
      );
    }
    if (rating < 1 || rating > 5) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'rating'},
      );
    }
    String? trimmedComment;
    if (comment != null) {
      final trimmed = comment.trim();
      if (trimmed.isEmpty || trimmed.length > 300) {
        throw const ApiFailure(
          errorCode: 'invalid_input',
          params: {'field': 'comment'},
        );
      }
      trimmedComment = trimmed;
    }

    final ticket = _tickets[ticketId];
    if (ticket == null ||
        ticket.isWalkIn ||
        ticket.customerUid == null ||
        ticket.customerUid != customerUid) {
      throw const ApiFailure(errorCode: 'not_found');
    }
    if (ticket.status != TicketStatus.completed) {
      throw const ApiFailure(errorCode: 'invalid_ticket_state');
    }
    if (ticket.reviewed) {
      throw const ApiFailure(errorCode: 'review_already_submitted');
    }
    final completedAt = ticket.completedAt;
    if (completedAt == null) {
      throw const ApiFailure(errorCode: 'internal_error');
    }
    final now = _now;
    if (now.isAfter(completedAt.add(const Duration(hours: 24)))) {
      throw const ApiFailure(errorCode: 'review_window_expired');
    }

    final reviewId = 'rev_${(++_nextReviewNumber).toString().padLeft(10, '0')}';
    final review = Review(
      reviewId: reviewId,
      orgId: ticket.orgId,
      queueId: ticket.queueId,
      ticketId: ticket.ticketId,
      ticketNumber: ticket.ticketNumber,
      rating: rating,
      comment: trimmedComment,
      createdAt: now,
    );
    _reviews[reviewId] = review;
    _tickets[ticketId] = ticket.copyWith(status: ticket.status, reviewed: true);
    return review;
  }

  /// API-30: lists private Organization Reviews newest first (Admin only).
  ({List<Review> items, bool hasMore}) listOrganizationReviews(
    String? callerUid, {
    required String orgId,
    String? queueId,
    int? rating,
    required int pageSize,
    ({DateTime createdAt, String reviewId})? after,
  }) {
    if (callerUid == null) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    if (!_resourceId.hasMatch(orgId)) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'orgId'},
      );
    }
    if (queueId != null && !_resourceId.hasMatch(queueId)) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'queueId'},
      );
    }
    if (rating != null && (rating < 1 || rating > 5)) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'rating'},
      );
    }
    final org = _organizations[orgId];
    if (org == null ||
        _directory.deletedOrganizations.contains(orgId) ||
        org.adminUid != callerUid) {
      throw const ApiFailure(errorCode: 'forbidden_org_access');
    }

    final matching =
        _reviews.values.where((review) {
          if (review.orgId != orgId) return false;
          if (queueId != null && review.queueId != queueId) return false;
          if (rating != null && review.rating != rating) return false;
          return after == null ||
              _compareHistory(
                    review.createdAt,
                    review.reviewId,
                    after.createdAt,
                    after.reviewId,
                  ) >
                  0;
        }).toList()..sort(
          (a, b) =>
              _compareHistory(a.createdAt, a.reviewId, b.createdAt, b.reviewId),
        );

    return (
      items: List.unmodifiable(matching.take(pageSize)),
      hasMore: matching.length > pageSize,
    );
  }
}

final class _StatsAccumulator {
  _StatsAccumulator({
    required this.orgId,
    required this.queueId,
    required this.dateCairo,
  });

  final String orgId;
  final String queueId;
  final String dateCairo;
  int completedCount = 0;
  int autoClosedCount = 0;
  int missedCount = 0;
  int canceledCount = 0;
  int totalWaitSeconds = 0;
  int waitSampleCount = 0;
  int totalValidServiceSeconds = 0;
  int validServiceSampleCount = 0;
  final hourlyCounts = <String, int>{};
  DateTime updatedAt = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

  void add(Ticket ticket, {required bool isValidService}) {
    final finalizedAt = ticket.finalizedAt!;
    if (finalizedAt.isAfter(updatedAt)) {
      updatedAt = finalizedAt;
    }
    switch (ticket.status) {
      case TicketStatus.completed:
        completedCount++;
        final wait = ticket.waitDurationSeconds;
        if (wait != null) {
          totalWaitSeconds += wait;
          waitSampleCount++;
        }
        final service = ticket.serviceDurationSeconds;
        if (isValidService && service != null) {
          totalValidServiceSeconds += service;
          validServiceSampleCount++;
        }
        final servingStartedAt = ticket.servingStartedAt;
        if (servingStartedAt != null) {
          final key = CairoTime.hourKey(servingStartedAt);
          hourlyCounts[key] = (hourlyCounts[key] ?? 0) + 1;
        }
      case TicketStatus.completedAutoClosed:
        autoClosedCount++;
        final wait = ticket.waitDurationSeconds;
        if (wait != null) {
          totalWaitSeconds += wait;
          waitSampleCount++;
        }
        final servingStartedAt = ticket.servingStartedAt;
        if (servingStartedAt != null) {
          final key = CairoTime.hourKey(servingStartedAt);
          hourlyCounts[key] = (hourlyCounts[key] ?? 0) + 1;
        }
      case TicketStatus.missed:
        missedCount++;
      case TicketStatus.canceled:
        canceledCount++;
      case TicketStatus.waiting || TicketStatus.called || TicketStatus.serving:
        break;
    }
  }

  DailyQueueStats toStats() => DailyQueueStats(
    orgId: orgId,
    queueId: queueId,
    dateCairo: dateCairo,
    completedCount: completedCount,
    autoClosedCount: autoClosedCount,
    missedCount: missedCount,
    canceledCount: canceledCount,
    totalWaitSeconds: totalWaitSeconds,
    waitSampleCount: waitSampleCount,
    totalValidServiceSeconds: totalValidServiceSeconds,
    validServiceSampleCount: validServiceSampleCount,
    hourlyCounts: hourlyCounts,
    updatedAt: updatedAt,
  );
}
