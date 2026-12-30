import 'dart:async';
import 'dart:math';

import 'package:dawr/core/domain/analytics_review_models.dart';
import 'package:dawr/core/domain/app_identity.dart';
import 'package:dawr/core/domain/cairo_time.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/device_services.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/domain/request_id.dart';
import 'package:dawr/core/domain/ticket_models.dart';

part 'fake_backend_accounts.dart';
part 'fake_backend_analytics_reviews.dart';
part 'fake_backend_organization.dart';
part 'fake_backend_queue_ops.dart';

/// In-memory state shared by the fake Customer, Queue, Analytics and Review
/// repositories, and changed by a fake account deletion.
final class FakeBackend {
  FakeBackend({required this._clock, bool seedHistory = true}) {
    final now = _now;
    for (final (orgId, nameAr, nameEn, category, queueCount) in const [
      (
        'org_university',
        'شؤون الطلاب - كلية الهندسة',
        'Engineering Student Affairs Office',
        OrganizationCategory.universityOffice,
        1,
      ),
      (
        'org_registrar',
        'الإدارة المركزية لشؤون التعليم والطلاب للمعاهد والبرامج الدولية',
        'Central Office for Student Affairs, International Programs and Institutes',
        OrganizationCategory.universityOffice,
        1,
      ),
      ('org_clinic', 'عيادة النيل', null, OrganizationCategory.clinic, 1),
      (
        'org_services',
        null,
        'City Services',
        OrganizationCategory.serviceCenter,
        1,
      ),
    ]) {
      _organizations[orgId] = Organization(
        orgId: orgId,
        nameAr: nameAr,
        nameEn: nameEn,
        category: category,
        adminUid: 'admin_$orgId',
        activeQueueCount: queueCount,
        staffCount: 0,
        createdAt: now,
        updatedAt: now,
      );
    }
    _seedQueue(
      queueId: primaryQueueId,
      orgId: 'org_university',
      nameAr: 'شباك الشهادات',
      nameEn: 'Certificates Window',
      prefix: 'A',
      code: primaryCode,
      capacityCap: 100,
    );
    _seedQueue(
      queueId: 'que_registrar',
      orgId: 'org_registrar',
      nameAr: 'شباك القيد وتسجيل المقررات وإصدار الإفادات للطلاب',
      nameEn: 'Enrollment, Course Registration and Student Records',
      prefix: 'B',
      code: longNameCode,
    );
    _seedQueue(
      queueId: 'que_clinic',
      orgId: 'org_clinic',
      nameAr: 'شباك الاستقبال',
      nameEn: null,
      prefix: 'C',
      code: arabicOnlyCode,
      capacityCap: 10,
    );
    _seedQueue(
      queueId: 'que_service',
      orgId: 'org_services',
      nameAr: null,
      nameEn: 'Customer Service Desk',
      prefix: 'D',
      code: englishOnlyCode,
    );
    if (seedHistory) {
      _seedDemoVenue();
      _seedPrimaryHistory();
    }
  }

  static const primaryOrgId = 'org_university';
  static const primaryAdminUid = 'admin_org_university';
  static const demoCustomerUid = 'dev_customer';
  static const demoStaffUid = 'dev_staff';
  static const demoInviteId = 'inv_seed_0001';
  static const demoInviteCode = 'L4M7P9Q2';
  static const primaryCode = 'K7M4P9';
  static const primaryQueueId = 'que_certificates';
  static const secondaryQueueId = 'que_transcripts';
  static const secondaryCode = 'R3W8Y5';
  static const archivedQueueId = 'que_archive';
  static const archivedCode = 'G6N2X7';
  static const longNameCode = 'N8R5T2';
  static const arabicOnlyCode = 'C4H7W2';
  static const englishOnlyCode = 'B8S5Y3';
  static const _hostingOrigin = AppIdentity.hostingOrigin;
  static const _stuckServingThreshold = Duration(hours: 4);

  final Clock _clock;
  final _organizations = <String, Organization>{};
  final _queues = <String, _QueueState>{};
  final _tickets = <String, Ticket>{};
  final _reviews = <String, Review>{};
  final _validServiceTicketIds = <String>{};
  final _closedTicketIds = <String>{};
  final _cooldowns = <(String, String), DateTime>{};
  final _attemptWindows =
      <(String, _QueueCommand), ({DateTime expiresAt, int count})>{};
  final _activeChanges =
      StreamController<
        ({String uid, List<Ticket> active, List<Ticket> finalized})
      >.broadcast();
  final _projectionChanges =
      StreamController<PublicQueueProjection>.broadcast();
  int _nextTicketNumber = 0;
  int _nextReviewNumber = 0;
  int _nextSessionNumber = 1;
  final _directory = _Directory();

  DateTime get _now => _clock.now().toUtc();

  void _seedQueue({
    required String queueId,
    required String orgId,
    required String? nameAr,
    required String? nameEn,
    required String prefix,
    required String code,
    int? capacityCap,
    QueueStatus status = QueueStatus.open,
    bool archived = false,
  }) {
    final now = _now;
    _queues[queueId] = _QueueState(
      QueueConfig(
        queueId: queueId,
        orgId: orgId,
        nameAr: nameAr,
        nameEn: nameEn,
        prefix: prefix,
        fallbackCode: code,
        qrUrl: '$_hostingOrigin/q/$code',
        status: status,
        archived: archived,
        defaultServiceMinutes: 5,
        alertThreshold: 2,
        graceTimerMinutes: 3,
        capacityCap: capacityCap,
        effectiveAvgServiceMinutes: 5,
        currentSessionId: status == QueueStatus.closed
            ? null
            : 'ses_${queueId}_1',
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  void _seedDemoVenue() {
    final now = _now;
    _seedQueue(
      queueId: secondaryQueueId,
      orgId: primaryOrgId,
      nameAr: 'شباك البيانات',
      nameEn: 'Transcripts Window',
      prefix: 'T',
      code: secondaryCode,
      capacityCap: 80,
    );
    _seedQueue(
      queueId: archivedQueueId,
      orgId: primaryOrgId,
      nameAr: 'شباك قديم',
      nameEn: 'Legacy Desk',
      prefix: 'H',
      code: archivedCode,
      status: QueueStatus.closed,
      archived: true,
    );
    _directory.staff[demoStaffUid] = _StaffRecord(
      uid: demoStaffUid,
      displayName: 'Demo staff',
      orgId: primaryOrgId,
      assignedQueueIds: const [primaryQueueId, secondaryQueueId],
      joinedAt: now,
    );
    _directory.invites[demoInviteId] = StaffInvite(
      inviteId: demoInviteId,
      orgId: primaryOrgId,
      inviteCode: demoInviteCode,
      email: null,
      assignedQueueIds: const [primaryQueueId],
      status: StaffInviteStatus.pending,
      expiresAt: now.add(_inviteLifetime),
      createdAt: now,
    );
    final org = _organizations[primaryOrgId]!;
    _organizations[primaryOrgId] = Organization(
      orgId: org.orgId,
      nameAr: org.nameAr,
      nameEn: org.nameEn,
      category: org.category,
      adminUid: org.adminUid,
      activeQueueCount: 2,
      staffCount: 1,
      createdAt: org.createdAt,
      updatedAt: org.updatedAt,
    );
  }

  QueuePreview lookupQueue(String customerUid, String codeOrUrl) {
    final queue = _beginAttempt(customerUid, codeOrUrl, _QueueCommand.lookup);
    final projection = _projection(queue);
    return QueuePreview(
      queueId: projection.queueId,
      orgId: projection.orgId,
      orgNameAr: projection.orgNameAr,
      orgNameEn: projection.orgNameEn,
      queueNameAr: projection.queueNameAr,
      queueNameEn: projection.queueNameEn,
      status: projection.status,
      waitingCount: projection.waitingTicketIds.length,
      hasActiveTicket: projection.activeTicketStatus != null,
      effectiveAvgServiceMinutes: projection.effectiveAvgServiceMinutes,
      capacityCap: projection.capacityCap,
      countedSessionTickets: projection.countedSessionTickets,
      existingTicketId: _existingTicketId(
        _activeTickets(customerUid),
        projection.queueId,
      ),
    );
  }

  Ticket joinQueue(String customerUid, String displayLabel, String codeOrUrl) {
    final queue = _beginAttempt(customerUid, codeOrUrl, _QueueCommand.join);
    final config = queue.config;
    final activeTickets = _activeTickets(customerUid);
    final existingTicketId = _existingTicketId(activeTickets, config.queueId);
    if (existingTicketId != null) {
      throw ApiFailure(
        errorCode: 'already_in_queue',
        params: {'existingTicketId': existingTicketId},
      );
    }
    switch (queue.status) {
      case QueueStatus.paused:
        throw const ApiFailure(errorCode: 'queue_paused');
      case QueueStatus.draining || QueueStatus.closed:
        throw const ApiFailure(errorCode: 'queue_closed');
      case QueueStatus.open:
        break;
    }
    final now = _now;
    final cooldown = _cooldowns[(customerUid, config.queueId)];
    if (cooldown != null && cooldown.isAfter(now)) {
      throw ApiFailure(
        errorCode: 'rejoin_cooldown_active',
        params: {'retryAfterSeconds': _remainingSeconds(cooldown, now)},
      );
    }
    if (activeTickets.length >= activeTicketLimit) {
      throw const ApiFailure(errorCode: 'active_ticket_limit_reached');
    }
    final cap = config.capacityCap;
    if (cap != null && queue.countedSessionTickets >= cap) {
      throw const ApiFailure(errorCode: 'queue_capacity_reached');
    }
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
      isWalkIn: false,
      customerUid: customerUid,
      displayLabel: displayLabel,
      status: TicketStatus.waiting,
      joinedAt: now,
    );
    queue.countedSessionTickets++;
    queue.waitingTicketIds.add(ticket.ticketId);
    _saveTicket(queue, ticket);
    return ticket;
  }

  ({Ticket ticket, DateTime cooldownUntil}) cancelTicket(
    String customerUid,
    String ticketId,
  ) {
    if (!RegExp(r'^[^\s/]{1,128}$').hasMatch(ticketId)) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'ticketId'},
      );
    }
    final ticket = _tickets[ticketId];
    if (ticket == null ||
        ticket.customerUid != customerUid ||
        ticket.isWalkIn) {
      throw const ApiFailure(errorCode: 'not_found');
    }
    if (ticket.status == TicketStatus.serving) {
      throw const ApiFailure(errorCode: 'ticket_already_serving');
    }
    if (!ticket.status.canBeCanceled) {
      throw const ApiFailure(errorCode: 'invalid_ticket_state');
    }
    final queue = _queueById(ticket.queueId);
    final now = _now;
    final cooldownUntil = now.add(queueRejoinCooldown);
    _cooldowns[(customerUid, ticket.queueId)] = cooldownUntil;
    final canceled = _cancelInQueue(
      queue,
      ticket,
      _ticketTransitionTime(ticket.calledAt),
    );
    _saveTicket(queue, canceled);
    return (ticket: canceled, cooldownUntil: cooldownUntil);
  }

  Stream<({List<Ticket> active, List<Ticket> finalized})>
  watchCustomerActiveTickets(String customerUid) => Stream.multi((controller) {
    final subscription = _activeChanges.stream
        .where((event) => event.uid == customerUid)
        .listen(
          (event) => controller.add((
            active: event.active,
            finalized: event.finalized,
          )),
          onDone: controller.close,
        );
    controller.onCancel = subscription.cancel;
    controller.add((active: _activeTickets(customerUid), finalized: const []));
  }, isBroadcast: true);

  Stream<PublicQueueProjection> watchPublicQueueProjection(String queueId) =>
      Stream.multi((controller) {
        final queue = _queues[queueId];
        if (queue == null) {
          controller.addError(const ApiFailure(errorCode: 'not_found'));
          controller.close();
          return;
        }
        final subscription = _projectionChanges.stream
            .where((projection) => projection.queueId == queueId)
            .listen(controller.add, onDone: controller.close);
        controller.onCancel = subscription.cancel;
        controller.add(_projection(queue));
      }, isBroadcast: true);

  List<Ticket> _activeTickets(String uid) {
    final tickets = _tickets.values
        .where((ticket) => ticket.customerUid == uid && ticket.status.isActive)
        .toList();
    tickets.sort((a, b) {
      final byDate = a.joinedAt.compareTo(b.joinedAt);
      return byDate != 0 ? byDate : a.ticketId.compareTo(b.ticketId);
    });
    return List.unmodifiable(tickets);
  }

  PublicQueueProjection _projection(_QueueState queue) {
    final config = queue.config;
    final organization = _organizations[config.orgId]!;
    final slot = _activeSlot(queue);
    return PublicQueueProjection(
      queueId: config.queueId,
      orgId: config.orgId,
      orgNameAr: organization.nameAr,
      orgNameEn: organization.nameEn,
      queueNameAr: config.nameAr,
      queueNameEn: config.nameEn,
      status: queue.status,
      sessionId: queue.sessionId,
      effectiveAvgServiceMinutes: config.effectiveAvgServiceMinutes,
      alertThreshold: config.alertThreshold,
      capacityCap: config.capacityCap,
      countedSessionTickets: queue.countedSessionTickets,
      waitingTicketIds: queue.waitingTicketIds,
      nowServingNumber: slot?.ticketNumber,
      activeTicketStatus: switch (slot?.status) {
        TicketStatus.called => ActiveTicketStatus.called,
        TicketStatus.serving => ActiveTicketStatus.serving,
        _ => null,
      },
      updatedAt: queue.updatedAt,
    );
  }

  int readAlertThreshold(String queueId) =>
      _projection(_queueById(queueId)).alertThreshold;

  Ticket? _activeSlot(_QueueState queue) => _tickets[queue.activeTicketId];

  _QueueState _queueById(String queueId) =>
      _queues[queueId] ?? (throw const ApiFailure(errorCode: 'not_found'));

  /// Simulates a Staff Call Next in the shared fake state.
  Ticket callNext(String queueId) {
    final queue = _queueById(queueId);
    if (queue.status != QueueStatus.open &&
        queue.status != QueueStatus.draining) {
      throw const ApiFailure(errorCode: 'invalid_queue_transition');
    }
    if (queue.activeTicketId != null) {
      throw const ApiFailure(errorCode: 'active_slot_occupied');
    }
    if (queue.waitingTicketIds.isEmpty) {
      throw const ApiFailure(errorCode: 'queue_empty');
    }
    return _callTicket(queue, _tickets[queue.waitingTicketIds.removeAt(0)]!);
  }

  /// Simulates a Staff Recall of a missed Ticket in the current session.
  Ticket recall(String ticketId) {
    final ticket = _tickets[ticketId];
    if (ticket == null) throw const ApiFailure(errorCode: 'not_found');
    final queue = _queueById(ticket.queueId);
    if ((queue.status != QueueStatus.open &&
            queue.status != QueueStatus.draining) ||
        queue.sessionId != ticket.sessionId) {
      throw const ApiFailure(errorCode: 'recall_session_closed');
    }
    if (queue.activeTicketId != null) {
      throw const ApiFailure(errorCode: 'active_slot_occupied');
    }
    if (ticket.status != TicketStatus.missed) {
      throw const ApiFailure(errorCode: 'invalid_ticket_state');
    }
    return _callTicket(queue, ticket);
  }

  Ticket _callTicket(_QueueState queue, Ticket ticket) {
    // A recall represents a new call even when the fake clock stays fixed.
    final now = _ticketTransitionTime(
      ticket.finalizedAt?.add(const Duration(microseconds: 1)),
    );
    final called = ticket.copyWith(
      status: TicketStatus.called,
      calledAt: now,
      graceExpiresAt: now.add(
        Duration(minutes: queue.config.graceTimerMinutes),
      ),
    );
    queue.activeTicketId = called.ticketId;
    _saveTicket(queue, called);
    return called;
  }

  DateTime _ticketTransitionTime(DateTime? earliest) {
    final now = _now;
    return earliest != null && now.isBefore(earliest) ? earliest : now;
  }

  void _saveTicket(_QueueState queue, Ticket ticket) {
    _tickets[ticket.ticketId] = ticket;
    _publishActiveTickets(
      ticket.customerUid,
      finalized: ticket.status.isActive ? const [] : [ticket],
    );
    _publishProjection(queue);
  }

  void _publishActiveTickets(String? uid, {required List<Ticket> finalized}) {
    if (uid != null) {
      _activeChanges.add((
        uid: uid,
        active: _activeTickets(uid),
        finalized: finalized,
      ));
    }
  }

  void _publishProjection(_QueueState queue, {DateTime? updatedAt}) {
    queue.updatedAt = updatedAt ?? _nextProjectionTime(queue);
    _projectionChanges.add(_projection(queue));
  }

  DateTime _nextProjectionTime(_QueueState queue) {
    final now = _now;
    return now.isAfter(queue.updatedAt)
        ? now
        : queue.updatedAt.add(const Duration(microseconds: 1));
  }

  String? _existingTicketId(List<Ticket> activeTickets, String queueId) {
    for (final ticket in activeTickets) {
      if (ticket.queueId == queueId) return ticket.ticketId;
    }
    return null;
  }

  _QueueState _beginAttempt(
    String customerUid,
    String codeOrUrl,
    _QueueCommand command,
  ) {
    final input = codeOrUrl.trim();
    if (input.length > 256) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'codeOrUrl'},
      );
    }
    final key = (customerUid, command);
    final now = _now;
    final window = _attemptWindows[key];
    if (window == null || !window.expiresAt.isAfter(now)) {
      _attemptWindows[key] = (
        expiresAt: now.add(const Duration(minutes: 1)),
        count: 1,
      );
    } else {
      if (window.count >= command.attemptLimit) {
        throw ApiFailure(
          errorCode: 'rate_limited',
          params: {
            'retryAfterSeconds': _remainingSeconds(window.expiresAt, now),
          },
        );
      }
      _attemptWindows[key] = (
        expiresAt: window.expiresAt,
        count: window.count + 1,
      );
    }
    return _lookupQueue(input);
  }

  int _remainingSeconds(DateTime future, DateTime now) =>
      (future.difference(now).inMicroseconds / Duration.microsecondsPerSecond)
          .ceil();

  _QueueState _lookupQueue(String input) {
    var code = input.toUpperCase();
    final uri = Uri.tryParse(input);
    if (uri != null &&
        uri.scheme == 'https' &&
        uri.hasAuthority &&
        uri.origin == _hostingOrigin &&
        uri.userInfo.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment) {
      final match = RegExp(r'^/q/([a-zA-Z0-9]{6})/?$').firstMatch(uri.path);
      code = match?.group(1)?.toUpperCase() ?? '';
    }
    for (final queue in _queues.values) {
      if (!queue.config.archived && queue.config.fallbackCode == code) {
        return queue;
      }
    }
    throw const ApiFailure(errorCode: 'queue_code_invalid');
  }

  /// Simulates the clock-driven Auto-Skip and EV-02 maintenance workers.
  void tick() {
    final now = _now;
    final todayCairo = CairoTime.dateString(now);
    _expireGraceTimers(now);
    for (final queue in _queues.values) {
      if (queue.config.archived) continue;
      final lastReset = queue.lastMidnightResetDateCairo;
      if (lastReset != null && todayCairo.compareTo(lastReset) > 0) {
        _resetQueueForDailyReset(queue, dateCairo: todayCairo);
        continue;
      }
      // Auto-close Serving visits stuck for 4 hours or more (EV-02, R-13).
      final ticket = _activeSlot(queue);
      if (ticket?.status == TicketStatus.serving &&
          !ticket!.servingStartedAt!.add(_stuckServingThreshold).isAfter(now)) {
        _autoCloseSlot(queue, ticket, now);
      }
    }
  }

  /// Expires overdue Grace Timers without running EV-02 maintenance sweeps.
  void _expireGraceTimers([DateTime? instant]) {
    final now = instant ?? _now;
    for (final queue in _queues.values) {
      final ticket = _activeSlot(queue);
      if (ticket?.status == TicketStatus.called &&
          !ticket!.graceExpiresAt!.isAfter(now)) {
        _finishSlot(
          queue,
          ticket.copyWith(status: TicketStatus.missed, finalizedAt: now),
        );
      }
    }
  }

  /// Simulates the Cairo-midnight daily reset (EV-02, TR-05): cancels Waiting
  /// and Called Tickets, auto-closes a Serving Ticket, closes each open,
  /// paused or draining Queue and restarts numbering for the next session.
  void runDailyReset() {
    final todayCairo = CairoTime.dateString(_now);
    for (final queue in _queues.values) {
      if (queue.config.archived) continue;
      _resetQueueForDailyReset(queue, dateCairo: todayCairo);
    }
  }

  void _resetQueueForDailyReset(
    _QueueState queue, {
    required String dateCairo,
  }) {
    queue.lastMidnightResetDateCairo = dateCairo;
    final slot = _activeSlot(queue);
    if (queue.status == QueueStatus.closed &&
        slot == null &&
        queue.waitingTicketIds.isEmpty) {
      return;
    }
    final updatedAt = _nextProjectionTime(queue);
    final affectedByUid = <String, List<Ticket>>{};
    void recordFinalized(Ticket ticket) {
      final uid = ticket.customerUid;
      if (uid != null) {
        (affectedByUid[uid] ??= []).add(ticket);
      }
    }

    if (slot != null) {
      if (slot.status == TicketStatus.serving) {
        final autoClosed = _buildAutoClosed(slot, updatedAt);
        _tickets[autoClosed.ticketId] = autoClosed;
        queue.activeTicketId = null;
        recordFinalized(autoClosed);
      } else {
        _closedTicketIds.add(slot.ticketId);
        recordFinalized(_cancelInQueue(queue, slot, updatedAt));
      }
    }
    final waiting = [for (final id in queue.waitingTicketIds) _tickets[id]!];
    for (final ticket in waiting) {
      _closedTicketIds.add(ticket.ticketId);
      recordFinalized(_cancelInQueue(queue, ticket, updatedAt));
    }
    queue.status = QueueStatus.closed;
    queue.lastSequenceNumber = 0;
    queue.countedSessionTickets = 0;
    for (final entry in affectedByUid.entries) {
      _publishActiveTickets(entry.key, finalized: entry.value);
    }
    _publishProjection(queue, updatedAt: updatedAt);
  }

  Ticket _buildAutoClosed(Ticket ticket, DateTime at) => ticket.copyWith(
    status: TicketStatus.completedAutoClosed,
    completedAt: at,
    finalizedAt: at,
  );

  Ticket _autoCloseSlot(_QueueState queue, Ticket ticket, DateTime at) {
    final autoClosed = _buildAutoClosed(ticket, at);
    _finishSlot(queue, autoClosed);
    return autoClosed;
  }

  Ticket startServing(String queueId) {
    // A command can arrive after the deadline but before the periodic tick.
    _expireGraceTimers();
    final queue = _queueById(queueId);
    final ticket = _requireSlot(queue, TicketStatus.called);
    final now = _ticketTransitionTime(ticket.calledAt);
    final serving = ticket.copyWith(
      status: TicketStatus.serving,
      servingStartedAt: now,
      waitDurationSeconds: now.difference(ticket.joinedAt).inSeconds,
    );
    _saveTicket(queue, serving);
    return serving;
  }

  /// Marks the called Ticket missed, freeing the desk without a next call.
  Ticket skip(String queueId) {
    final queue = _queueById(queueId);
    final ticket = _requireSlot(queue, TicketStatus.called);
    final missed = ticket.copyWith(
      status: TicketStatus.missed,
      finalizedAt: _ticketTransitionTime(ticket.calledAt),
    );
    _finishSlot(queue, missed);
    return missed;
  }

  Ticket complete(String queueId) {
    final queue = _queueById(queueId);
    final ticket = _requireSlot(queue, TicketStatus.serving);
    final now = _ticketTransitionTime(ticket.servingStartedAt);
    final serviceSeconds = now.difference(ticket.servingStartedAt!).inSeconds;
    final completed = ticket.copyWith(
      status: TicketStatus.completed,
      completedAt: now,
      finalizedAt: now,
      serviceDurationSeconds: serviceSeconds,
    );
    _recordValidServiceDuration(queue, ticket.ticketId, serviceSeconds);
    _finishSlot(queue, completed);
    return completed;
  }

  Ticket _requireSlot(_QueueState queue, TicketStatus status) {
    final ticket = _activeSlot(queue);
    if (ticket == null || ticket.status != status) {
      throw const ApiFailure(errorCode: 'invalid_ticket_state');
    }
    return ticket;
  }

  void _finishSlot(_QueueState queue, Ticket ticket) {
    queue.activeTicketId = null;
    _closeIfDrained(queue);
    _saveTicket(queue, ticket);
  }

  /// Cancels a Waiting or Called Ticket and gives up its place. Publishes
  /// nothing.
  Ticket _cancelInQueue(_QueueState queue, Ticket ticket, DateTime at) {
    final canceled = ticket.copyWith(
      status: TicketStatus.canceled,
      finalizedAt: at,
    );
    _tickets[ticket.ticketId] = canceled;
    queue.countedSessionTickets--;
    queue.waitingTicketIds.remove(ticket.ticketId);
    if (queue.activeTicketId == ticket.ticketId) queue.activeTicketId = null;
    _closeIfDrained(queue);
    return canceled;
  }

  void _closeIfDrained(_QueueState queue) {
    if (queue.status == QueueStatus.draining &&
        queue.activeTicketId == null &&
        queue.waitingTicketIds.isEmpty) {
      queue.status = QueueStatus.closed;
    }
  }

  /// Simulates Staff opening, pausing, resuming or closing a Queue.
  void setQueueStatus(String queueId, QueueStatus status) {
    final queue = _queueById(queueId);
    final previous = queue.status;
    if (previous == status) return;
    final updatedAt = _nextProjectionTime(queue);
    switch ((previous, status)) {
      case (QueueStatus.closed, QueueStatus.open):
        queue.sessionId = 'ses_${queueId}_${++_nextSessionNumber}';
        queue.lastSequenceNumber = 0;
        queue.countedSessionTickets = 0;
        queue.lastMidnightResetDateCairo = CairoTime.dateString(_now);
      case (QueueStatus.open, QueueStatus.paused):
      case (QueueStatus.paused, QueueStatus.open):
      case (QueueStatus.open || QueueStatus.paused, QueueStatus.draining):
        break;
      case (_, QueueStatus.closed):
        _cancelRemaining(queue, updatedAt);
      default:
        throw const ApiFailure(errorCode: 'invalid_queue_transition');
    }
    queue.status = status;
    _closeIfDrained(queue);
    _publishProjection(queue, updatedAt: updatedAt);
  }

  bool wasCanceledByClosure(String ticketId) =>
      _closedTicketIds.contains(ticketId);

  void _cancelRemaining(_QueueState queue, DateTime updatedAt) {
    final slot = _activeSlot(queue);
    if (slot?.status == TicketStatus.serving) {
      throw const ApiFailure(errorCode: 'serving_ticket_active');
    }
    final remaining = [
      for (final id in queue.waitingTicketIds) _tickets[id]!,
      ?slot,
    ];
    for (final ticket in remaining) {
      _closedTicketIds.add(ticket.ticketId);
      _cancelInQueue(queue, ticket, updatedAt);
    }
    for (final uid in remaining.map((ticket) => ticket.customerUid).toSet()) {
      _publishActiveTickets(
        uid,
        finalized: [
          for (final ticket in remaining)
            if (ticket.customerUid == uid) _tickets[ticket.ticketId]!,
        ],
      );
    }
  }

  /// Returns finalized Tickets with a stable date and Ticket ID boundary.
  ({List<Ticket> items, bool hasMore}) listCustomerTicketHistory(
    String customerUid, {
    required int pageSize,
    ({DateTime finalizedAt, String ticketId})? after,
  }) {
    final cutoff = _now.subtract(const Duration(days: 365));
    final items =
        _tickets.values.where((ticket) {
          final finalizedAt = ticket.finalizedAt;
          if (ticket.customerUid != customerUid ||
              finalizedAt == null ||
              !finalizedAt.isAfter(cutoff)) {
            return false;
          }
          return after == null ||
              _compareHistory(
                    finalizedAt,
                    ticket.ticketId,
                    after.finalizedAt,
                    after.ticketId,
                  ) >
                  0;
        }).toList()..sort(
          (a, b) => _compareHistory(
            a.finalizedAt!,
            a.ticketId,
            b.finalizedAt!,
            b.ticketId,
          ),
        );
    return (
      items: items.take(pageSize).toList(),
      hasMore: items.length > pageSize,
    );
  }

  int _compareHistory(
    DateTime firstAt,
    String firstId,
    DateTime secondAt,
    String secondId,
  ) {
    final byDate = secondAt.compareTo(firstAt);
    return byDate != 0 ? byDate : secondId.compareTo(firstId);
  }

  Future<void> close() async {
    await Future.wait([
      _activeChanges.close(),
      _projectionChanges.close(),
      _directory.close(),
    ]);
  }
}

enum _QueueCommand {
  lookup(10),
  join(5);

  const _QueueCommand(this.attemptLimit);

  final int attemptLimit;
}

final class _QueueState {
  _QueueState(this.config)
    : status = config.status,
      sessionId = config.currentSessionId,
      updatedAt = config.updatedAt,
      lastMidnightResetDateCairo = CairoTime.dateString(config.updatedAt);

  QueueConfig config;
  QueueStatus status;
  String? sessionId;
  DateTime updatedAt;
  String? lastMidnightResetDateCairo;
  final waitingTicketIds = <String>[];
  final rollingValidServiceSeconds = <int>[];
  String? activeTicketId;
  int lastSequenceNumber = 0;
  int countedSessionTickets = 0;
}
