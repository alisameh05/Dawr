import 'package:dawr/core/domain/cairo_time.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'provider_fixture.dart';

/// Behavior every `QueueOpsRepository` must provide (API-19, API-20, API-21,
/// API-24, API-27). SPEC-4.1 runs this suite against the Firebase adapter.
void defineQueueOpsRepositoryContract({
  required String name,
  required Future<ProviderFixture> Function() createFixture,
  bool deniesForeignSessionRead = false,
  void Function(bool enabled)? onMidnightSweepChanged,
}) {
  group('$name QueueOpsRepository contract', () {
    late ProviderFixture fixture;
    var nextRequest = 1000;

    String freshRequest() => requestId(nextRequest++);

    setUp(() async {
      fixture = await createFixture();
      addTearDown(fixture.dispose);
    });

    /// An Organization with one Queue operated by an Admin and a Staff member.
    Future<
      ({
        ProviderSession admin,
        ProviderSession staff,
        String orgId,
        String queueId,
        String code,
      })
    >
    desk({
      int? capacityCap,
      bool open = true,
      int graceTimerMinutes = 3,
    }) async {
      final admin = await fixture.createProvider();
      final org = await admin.organization.createOrganization(
        requestId: freshRequest(),
        nameAr: 'شؤون الطلاب',
        nameEn: 'Student Affairs',
        category: OrganizationCategory.universityOffice,
      );
      final queue = await admin.organization.createQueue(
        requestId: freshRequest(),
        orgId: org.orgId,
        nameAr: 'شباك الشهادات',
        nameEn: 'Certificates',
        capacityCap: capacityCap,
        graceTimerMinutes: graceTimerMinutes,
      );
      if (open) {
        await admin.queueOps.transitionQueueStatus(
          orgId: org.orgId,
          queueId: queue.queueId,
          action: QueueTransitionAction.open,
        );
      }
      final invite = await admin.organization.createStaffInvite(
        requestId: freshRequest(),
        orgId: org.orgId,
        assignedQueueIds: [queue.queueId],
      );
      final staff = await fixture.createProvider();
      await staff.organization.redeemStaffInvite(invite.invite.inviteCode);
      return (
        admin: admin,
        staff: staff,
        orgId: org.orgId,
        queueId: queue.queueId,
        code: queue.fallbackCode,
      );
    }

    Future<Ticket> callNext(
      ProviderSession caller,
      String orgId,
      String queueId,
    ) async => (await caller.queueOps.advanceTicket(
      orgId: orgId,
      queueId: queueId,
      action: AdvanceAction.callNext,
      requestId: freshRequest(),
    )).ticket;

    Future<AdvanceTicketResult> advance(
      ProviderSession caller,
      String orgId,
      String queueId,
      AdvanceAction action,
      String ticketId,
    ) => caller.queueOps.advanceTicket(
      orgId: orgId,
      queueId: queueId,
      action: action,
      ticketId: ticketId,
    );

    Future<Ticket> walkIn(
      ProviderSession caller,
      String orgId,
      String queueId, [
      String? label,
    ]) => caller.queueOps.addWalkInTicket(
      requestId: freshRequest(),
      orgId: orgId,
      queueId: queueId,
      walkInLabel: label,
    );

    Future<CustomerTicketRepository> joined(String code) async {
      final customer = await fixture.createCustomer();
      await customer.joinQueue(code);
      return customer;
    }

    group('API-19 addWalkInTicket', () {
      test('numbers Walk-ins in the same sequence as app Tickets', () async {
        final d = await desk();
        final first = await (await fixture.createCustomer()).joinQueue(d.code);
        final walk = await d.staff.queueOps.addWalkInTicket(
          requestId: freshRequest(),
          orgId: d.orgId,
          queueId: d.queueId,
          walkInLabel: '  Karim - Transcript  ',
        );
        final last = await (await fixture.createCustomer()).joinQueue(d.code);
        expect([first, walk, last].map((t) => t.ticketNumber), [
          'A-001',
          'A-002',
          'A-003',
        ]);
        expect(walk.isWalkIn, isTrue);
        expect(walk.customerUid, isNull);
        expect(walk.displayLabel, 'Karim - Transcript');
        expect(walk.status, TicketStatus.waiting);
        expect(walk.queueId, d.queueId);
        expect(walk.orgId, d.orgId);
        expect(walk.sessionId, first.sessionId);
        expect(walk.sequenceNumber, 2);

        final projection =
            (await d.staff.queueOps.watchPublicQueueProjection(d.queueId).first)
                .data;
        expect(projection.waitingTicketIds, [
          first.ticketId,
          walk.ticketId,
          last.ticketId,
        ]);
        expect(projection.countedSessionTickets, 3);
      });

      test(
        'accepts a missing label and rejects over-long or blank-control ones',
        () async {
          final d = await desk();
          expect(
            (await walkIn(d.staff, d.orgId, d.queueId)).displayLabel,
            isNull,
          );
          expect(
            (await walkIn(d.staff, d.orgId, d.queueId, '   ')).displayLabel,
            isNull,
          );
          expect(
            (await walkIn(d.staff, d.orgId, d.queueId, 'x' * 40)).displayLabel,
            'x' * 40,
          );
          for (final bad in ['x' * 41, 'tab\there']) {
            await expectApiFailure(
              () => walkIn(d.staff, d.orgId, d.queueId, bad),
              'invalid_input',
              params: {'field': 'walkInLabel'},
            );
          }
        },
      );

      test(
        'requires a UUID v4 requestId and replays the original Ticket',
        () async {
          final d = await desk();
          await expectApiFailure(
            () => d.staff.queueOps.addWalkInTicket(
              requestId: 'abc',
              orgId: d.orgId,
              queueId: d.queueId,
            ),
            'invalid_input',
            params: {'field': 'requestId'},
          );
          final id = freshRequest();
          final first = await d.staff.queueOps.addWalkInTicket(
            requestId: id,
            orgId: d.orgId,
            queueId: d.queueId,
            walkInLabel: 'Karim',
          );
          final called = await callNext(d.staff, d.orgId, d.queueId);
          expect(called.ticketId, first.ticketId);
          final replay = await d.staff.queueOps.addWalkInTicket(
            requestId: id,
            orgId: d.orgId,
            queueId: d.queueId,
            walkInLabel: 'Karim',
          );
          expect(replay.ticketId, first.ticketId);
          expect(replay.status, TicketStatus.waiting);
          final projection =
              (await d.staff.queueOps
                      .watchPublicQueueProjection(d.queueId)
                      .first)
                  .data;
          expect(projection.countedSessionTickets, 1);
          final next = await walkIn(d.staff, d.orgId, d.queueId);
          expect(next.ticketNumber, 'A-002');
        },
      );

      test('is refused unless the Queue is open and below capacity', () async {
        final closed = await desk(open: false);
        await expectApiFailure(
          () => walkIn(closed.staff, closed.orgId, closed.queueId),
          'queue_closed',
        );
        final d = await desk(capacityCap: 10);
        await d.staff.queueOps.transitionQueueStatus(
          orgId: d.orgId,
          queueId: d.queueId,
          action: QueueTransitionAction.pause,
        );
        await expectApiFailure(
          () => walkIn(d.staff, d.orgId, d.queueId),
          'queue_paused',
        );
        await d.staff.queueOps.transitionQueueStatus(
          orgId: d.orgId,
          queueId: d.queueId,
          action: QueueTransitionAction.resume,
        );
        for (var i = 0; i < 10; i++) {
          await walkIn(d.staff, d.orgId, d.queueId);
        }
        await expectApiFailure(
          () => walkIn(d.staff, d.orgId, d.queueId),
          'queue_capacity_reached',
        );
        await d.staff.queueOps.transitionQueueStatus(
          orgId: d.orgId,
          queueId: d.queueId,
          action: QueueTransitionAction.closeDrain,
        );
        await expectApiFailure(
          () => walkIn(d.staff, d.orgId, d.queueId),
          'queue_closed',
        );
      });

      test('checks role and live Queue assignment', () async {
        final d = await desk();
        final customer = await fixture.createCustomerCaller();
        await expectApiFailure(
          () => walkIn(customer, d.orgId, d.queueId),
          'forbidden_role',
        );
        final stranger = await fixture.createProvider();
        await expectApiFailure(
          () => walkIn(stranger, d.orgId, d.queueId),
          'forbidden_org_access',
        );
        final other = await d.admin.organization.createQueue(
          requestId: freshRequest(),
          orgId: d.orgId,
          nameEn: 'Other desk',
          prefix: 'B',
        );
        await d.admin.queueOps.transitionQueueStatus(
          orgId: d.orgId,
          queueId: other.queueId,
          action: QueueTransitionAction.open,
        );
        await expectApiFailure(
          () => walkIn(d.staff, d.orgId, other.queueId),
          'forbidden_org_access',
        );
        // The Admin operates every Queue of the Organization.
        expect(
          (await walkIn(d.admin, d.orgId, other.queueId)).ticketNumber,
          'B-001',
        );
        await expectApiFailure(
          () => walkIn(d.admin, d.orgId, 'que_missing'),
          'not_found',
        );
      });
    });

    group('API-20 transitionQueueStatus', () {
      test('opening starts a numbered session and closing drains it', () async {
        final d = await desk(open: false);
        final closed = await d.admin.organization
            .watchOrganizationAndQueues(d.orgId)
            .map((snapshot) => snapshot.data)
            .first;
        expect(closed.queues.single.currentSessionId, isNull);

        final opened = await d.staff.queueOps.transitionQueueStatus(
          orgId: d.orgId,
          queueId: d.queueId,
          action: QueueTransitionAction.open,
        );
        expect(opened.status, QueueStatus.open);
        expect(opened.sessionId, isNotNull);
        expect(opened.canceledTicketCount, 0);
        final first = await walkIn(d.staff, d.orgId, d.queueId);
        expect(first.ticketNumber, 'A-001');
        expect(first.sessionId, opened.sessionId);

        final draining = await d.staff.queueOps.transitionQueueStatus(
          orgId: d.orgId,
          queueId: d.queueId,
          action: QueueTransitionAction.closeDrain,
        );
        expect(draining.status, QueueStatus.draining);
        await callNext(d.staff, d.orgId, d.queueId);
        await advance(
          d.staff,
          d.orgId,
          d.queueId,
          AdvanceAction.startServing,
          first.ticketId,
        );
        final completed = await advance(
          d.staff,
          d.orgId,
          d.queueId,
          AdvanceAction.complete,
          first.ticketId,
        );
        expect(completed.queueStatus, QueueStatus.closed);

        final reopened = await d.staff.queueOps.transitionQueueStatus(
          orgId: d.orgId,
          queueId: d.queueId,
          action: QueueTransitionAction.open,
        );
        expect(reopened.sessionId, isNot(opened.sessionId));
        expect(
          (await walkIn(d.staff, d.orgId, d.queueId)).ticketNumber,
          'A-001',
        );
      });

      test('pause and resume toggle joining and reject other states', () async {
        final d = await desk();
        final paused = await d.staff.queueOps.transitionQueueStatus(
          orgId: d.orgId,
          queueId: d.queueId,
          action: QueueTransitionAction.pause,
        );
        expect(paused.status, QueueStatus.paused);
        expect(paused.sessionId, isNotNull);
        final customer = await fixture.createCustomer();
        await expectApiFailure(
          () => customer.joinQueue(d.code),
          'queue_paused',
        );
        final resumed = await d.staff.queueOps.transitionQueueStatus(
          orgId: d.orgId,
          queueId: d.queueId,
          action: QueueTransitionAction.resume,
        );
        expect(resumed.status, QueueStatus.open);
        await customer.joinQueue(d.code);

        for (final action in [
          QueueTransitionAction.open,
          QueueTransitionAction.resume,
        ]) {
          await expectApiFailure(
            () => d.staff.queueOps.transitionQueueStatus(
              orgId: d.orgId,
              queueId: d.queueId,
              action: action,
            ),
            'invalid_queue_transition',
          );
        }
      });

      test(
        'closing and canceling cancels waiting and called Tickets',
        () async {
          final d = await desk();
          final customer = await joined(d.code);
          await walkIn(d.staff, d.orgId, d.queueId);
          await walkIn(d.staff, d.orgId, d.queueId);
          await callNext(d.staff, d.orgId, d.queueId);
          final result = await d.staff.queueOps.transitionQueueStatus(
            orgId: d.orgId,
            queueId: d.queueId,
            action: QueueTransitionAction.closeCancel,
          );
          expect(result.status, QueueStatus.closed);
          expect(result.canceledTicketCount, 3);
          expect(
            (await customer.watchCustomerActiveTickets().first).data,
            isEmpty,
          );
          final projection =
              (await d.staff.queueOps
                      .watchPublicQueueProjection(d.queueId)
                      .first)
                  .data;
          expect(projection.waitingTicketIds, isEmpty);
          expect(projection.activeTicketStatus, isNull);
          await expectApiFailure(
            () => d.staff.queueOps.transitionQueueStatus(
              orgId: d.orgId,
              queueId: d.queueId,
              action: QueueTransitionAction.closeCancel,
            ),
            'invalid_queue_transition',
          );
        },
      );

      test('canceling is blocked while a Ticket is serving', () async {
        final d = await desk();
        final ticket = await walkIn(d.staff, d.orgId, d.queueId);
        await walkIn(d.staff, d.orgId, d.queueId);
        await callNext(d.staff, d.orgId, d.queueId);
        await advance(
          d.staff,
          d.orgId,
          d.queueId,
          AdvanceAction.startServing,
          ticket.ticketId,
        );
        await expectApiFailure(
          () => d.staff.queueOps.transitionQueueStatus(
            orgId: d.orgId,
            queueId: d.queueId,
            action: QueueTransitionAction.closeCancel,
          ),
          'serving_ticket_active',
        );
        final projection =
            (await d.staff.queueOps.watchPublicQueueProjection(d.queueId).first)
                .data;
        expect(projection.status, QueueStatus.open);
        expect(projection.waitingTicketIds, hasLength(1));
      });

      test('closing an empty Queue by draining closes it at once', () async {
        final d = await desk();
        final result = await d.admin.queueOps.transitionQueueStatus(
          orgId: d.orgId,
          queueId: d.queueId,
          action: QueueTransitionAction.closeDrain,
        );
        expect(result.status, QueueStatus.closed);
      });

      test('checks role and assignment', () async {
        final d = await desk();
        final customer = await fixture.createCustomerCaller();
        await expectApiFailure(
          () => customer.queueOps.transitionQueueStatus(
            orgId: d.orgId,
            queueId: d.queueId,
            action: QueueTransitionAction.pause,
          ),
          'forbidden_role',
        );
        final stranger = await fixture.createProvider();
        await expectApiFailure(
          () => stranger.queueOps.transitionQueueStatus(
            orgId: d.orgId,
            queueId: d.queueId,
            action: QueueTransitionAction.pause,
          ),
          'forbidden_org_access',
        );
      });
    });

    group('API-21 advanceTicket', () {
      test(
        'callNext calls the earliest Waiting Ticket and starts the grace timer',
        () async {
          final d = await desk(graceTimerMinutes: 4);
          final app = await (await fixture.createCustomer()).joinQueue(d.code);
          final walk = await walkIn(d.staff, d.orgId, d.queueId, 'Karim');
          final result = await d.staff.queueOps.advanceTicket(
            orgId: d.orgId,
            queueId: d.queueId,
            action: AdvanceAction.callNext,
            requestId: freshRequest(),
          );
          expect(result.ticket.ticketId, app.ticketId);
          expect(result.ticket.status, TicketStatus.called);
          expect(result.queueStatus, QueueStatus.open);
          expect(result.effectiveAvgServiceMinutes, greaterThan(0));
          expect(
            result.ticket.graceExpiresAt!.difference(result.ticket.calledAt!),
            const Duration(minutes: 4),
          );
          final projection =
              (await d.staff.queueOps
                      .watchPublicQueueProjection(d.queueId)
                      .first)
                  .data;
          expect(projection.nowServingNumber, 'A-001');
          expect(projection.activeTicketStatus, ActiveTicketStatus.called);
          expect(projection.waitingTicketIds, [walk.ticketId]);
        },
      );

      test(
        'allows one active turn per Queue and replays by requestId',
        () async {
          final d = await desk();
          final first = await walkIn(d.staff, d.orgId, d.queueId);
          await walkIn(d.staff, d.orgId, d.queueId);
          final id = freshRequest();
          final called = await d.staff.queueOps.advanceTicket(
            orgId: d.orgId,
            queueId: d.queueId,
            action: AdvanceAction.callNext,
            requestId: id,
          );
          await expectApiFailure(
            () => callNext(d.staff, d.orgId, d.queueId),
            'active_slot_occupied',
          );
          await advance(
            d.staff,
            d.orgId,
            d.queueId,
            AdvanceAction.startServing,
            first.ticketId,
          );
          // A retry of the original tap reports the original call, repeats nothing.
          final replay = await d.staff.queueOps.advanceTicket(
            orgId: d.orgId,
            queueId: d.queueId,
            action: AdvanceAction.callNext,
            requestId: id,
          );
          expect(replay.ticket.ticketId, called.ticket.ticketId);
          expect(replay.ticket.status, TicketStatus.called);
          final projection =
              (await d.staff.queueOps
                      .watchPublicQueueProjection(d.queueId)
                      .first)
                  .data;
          expect(projection.activeTicketStatus, ActiveTicketStatus.serving);
          expect(projection.waitingTicketIds, hasLength(1));
        },
      );

      test('validates request and ticket arguments', () async {
        final d = await desk();
        final ticket = await walkIn(d.staff, d.orgId, d.queueId);
        for (final bad in [null, '', 'abc']) {
          await expectApiFailure(
            () => d.staff.queueOps.advanceTicket(
              orgId: d.orgId,
              queueId: d.queueId,
              action: AdvanceAction.callNext,
              requestId: bad,
            ),
            'invalid_input',
            params: {'field': 'requestId'},
          );
        }
        for (final action in [
          AdvanceAction.startServing,
          AdvanceAction.complete,
          AdvanceAction.skip,
          AdvanceAction.recall,
        ]) {
          await expectApiFailure(
            () => d.staff.queueOps.advanceTicket(
              orgId: d.orgId,
              queueId: d.queueId,
              action: action,
            ),
            'invalid_input',
            params: {'field': 'ticketId'},
          );
        }
        await expectApiFailure(
          () => advance(
            d.staff,
            d.orgId,
            d.queueId,
            AdvanceAction.startServing,
            'tkt_missing',
          ),
          'not_found',
        );
        expect(ticket.status, TicketStatus.waiting);
      });

      test('callNext reports an empty or closed Queue', () async {
        final d = await desk();
        await expectApiFailure(
          () => callNext(d.staff, d.orgId, d.queueId),
          'queue_empty',
        );
        final closed = await desk(open: false);
        await expectApiFailure(
          () => callNext(closed.staff, closed.orgId, closed.queueId),
          'queue_empty',
        );
      });

      test('serves a Ticket through start and completion', () async {
        final d = await desk();
        final customer = await joined(d.code);
        final ticket =
            (await customer.watchCustomerActiveTickets().first).data.single;
        await callNext(d.staff, d.orgId, d.queueId);
        await fixture.advanceClock(const Duration(minutes: 1));
        final serving = await advance(
          d.staff,
          d.orgId,
          d.queueId,
          AdvanceAction.startServing,
          ticket.ticketId,
        );
        expect(serving.ticket.status, TicketStatus.serving);
        expect(serving.ticket.graceExpiresAt, isNull);
        expect(serving.ticket.servingStartedAt, isNotNull);
        await fixture.advanceClock(const Duration(minutes: 4));
        final done = await advance(
          d.staff,
          d.orgId,
          d.queueId,
          AdvanceAction.complete,
          ticket.ticketId,
        );
        expect(done.ticket.status, TicketStatus.completed);
        expect(done.ticket.waitDurationSeconds, 60);
        expect(done.ticket.serviceDurationSeconds, 240);
        expect(done.ticket.finalizedAt, isNotNull);
        expect(
          (await customer.watchCustomerActiveTickets().first).data,
          isEmpty,
        );
        final history = await customer.listCustomerTicketHistory();
        expect(history.items.single.status, TicketStatus.completed);
      });

      test('rejects actions that do not match the Ticket status', () async {
        final d = await desk();
        final first = await walkIn(d.staff, d.orgId, d.queueId);
        final second = await walkIn(d.staff, d.orgId, d.queueId);
        for (final action in [
          AdvanceAction.startServing,
          AdvanceAction.complete,
          AdvanceAction.skip,
          AdvanceAction.recall,
        ]) {
          await expectApiFailure(
            () => advance(d.staff, d.orgId, d.queueId, action, first.ticketId),
            'invalid_ticket_state',
          );
        }
        await callNext(d.staff, d.orgId, d.queueId);
        await expectApiFailure(
          () => advance(
            d.staff,
            d.orgId,
            d.queueId,
            AdvanceAction.complete,
            first.ticketId,
          ),
          'invalid_ticket_state',
        );
        await expectApiFailure(
          () => advance(
            d.staff,
            d.orgId,
            d.queueId,
            AdvanceAction.startServing,
            second.ticketId,
          ),
          'invalid_ticket_state',
        );
        await advance(
          d.staff,
          d.orgId,
          d.queueId,
          AdvanceAction.startServing,
          first.ticketId,
        );
        await expectApiFailure(
          () => advance(
            d.staff,
            d.orgId,
            d.queueId,
            AdvanceAction.skip,
            first.ticketId,
          ),
          'invalid_ticket_state',
        );
      });

      test(
        'skip marks the Ticket missed without calling the next one',
        () async {
          final d = await desk();
          final customer = await joined(d.code);
          final next = await walkIn(d.staff, d.orgId, d.queueId);
          final missed =
              (await customer.watchCustomerActiveTickets().first).data.single;
          await callNext(d.staff, d.orgId, d.queueId);
          final skipped = await advance(
            d.staff,
            d.orgId,
            d.queueId,
            AdvanceAction.skip,
            missed.ticketId,
          );
          expect(skipped.ticket.status, TicketStatus.missed);
          expect(skipped.ticket.finalizedAt, isNotNull);
          final projection =
              (await d.staff.queueOps
                      .watchPublicQueueProjection(d.queueId)
                      .first)
                  .data;
          expect(projection.activeTicketStatus, isNull);
          expect(projection.waitingTicketIds, [next.ticketId]);
          expect(
            (await customer.watchCustomerActiveTickets().first).data,
            isEmpty,
          );
          final history = await customer.listCustomerTicketHistory();
          expect(history.items.single.status, TicketStatus.missed);
        },
      );

      test(
        'recall returns a missed Ticket to the desk within the session',
        () async {
          final d = await desk();
          final first = await walkIn(d.staff, d.orgId, d.queueId);
          final second = await walkIn(d.staff, d.orgId, d.queueId);
          await callNext(d.staff, d.orgId, d.queueId);
          final missed = await advance(
            d.staff,
            d.orgId,
            d.queueId,
            AdvanceAction.skip,
            first.ticketId,
          );
          await callNext(d.staff, d.orgId, d.queueId);
          await expectApiFailure(
            () => advance(
              d.staff,
              d.orgId,
              d.queueId,
              AdvanceAction.recall,
              first.ticketId,
            ),
            'active_slot_occupied',
          );
          await advance(
            d.staff,
            d.orgId,
            d.queueId,
            AdvanceAction.startServing,
            second.ticketId,
          );
          await advance(
            d.staff,
            d.orgId,
            d.queueId,
            AdvanceAction.complete,
            second.ticketId,
          );
          await fixture.advanceClock(const Duration(seconds: 1));
          final recalled = await advance(
            d.staff,
            d.orgId,
            d.queueId,
            AdvanceAction.recall,
            first.ticketId,
          );
          expect(recalled.ticket.status, TicketStatus.called);
          expect(recalled.ticket.finalizedAt, isNull);
          expect(recalled.ticket.graceExpiresAt, isNotNull);
          expect(
            recalled.ticket.calledAt!.isAfter(missed.ticket.finalizedAt!),
            isTrue,
          );
          final missedAgain = await advance(
            d.staff,
            d.orgId,
            d.queueId,
            AdvanceAction.skip,
            first.ticketId,
          );
          expect(
            missedAgain.ticket.finalizedAt!.isBefore(recalled.ticket.calledAt!),
            isFalse,
          );
          await fixture.advanceClock(const Duration(seconds: 1));
          final recalledAgain = await advance(
            d.staff,
            d.orgId,
            d.queueId,
            AdvanceAction.recall,
            first.ticketId,
          );
          expect(
            recalledAgain.ticket.calledAt!.isAfter(
              missedAgain.ticket.finalizedAt!,
            ),
            isTrue,
          );
          await advance(
            d.staff,
            d.orgId,
            d.queueId,
            AdvanceAction.skip,
            first.ticketId,
          );
          await d.staff.queueOps.transitionQueueStatus(
            orgId: d.orgId,
            queueId: d.queueId,
            action: QueueTransitionAction.closeDrain,
          );
          await expectApiFailure(
            () => advance(
              d.staff,
              d.orgId,
              d.queueId,
              AdvanceAction.recall,
              first.ticketId,
            ),
            'recall_session_closed',
          );
        },
      );

      test('an expired grace timer wins over starting service', () async {
        final d = await desk();
        final ticket = await walkIn(d.staff, d.orgId, d.queueId);
        await callNext(d.staff, d.orgId, d.queueId);
        await fixture.advanceClock(const Duration(minutes: 3));
        await expectApiFailure(
          () => advance(
            d.staff,
            d.orgId,
            d.queueId,
            AdvanceAction.startServing,
            ticket.ticketId,
          ),
          'invalid_ticket_state',
        );
        final projection =
            (await d.staff.queueOps.watchPublicQueueProjection(d.queueId).first)
                .data;
        expect(projection.activeTicketStatus, isNull);
        final again = await advance(
          d.staff,
          d.orgId,
          d.queueId,
          AdvanceAction.recall,
          ticket.ticketId,
        );
        expect(again.ticket.status, TicketStatus.called);
      });

      test('a serving visit auto-closes 4 hours after starting without changing the average', () async {
        final d = await desk();
        // Establish a 2-minute rolling average from three valid visits.
        for (var i = 0; i < 3; i++) {
          final visit = await walkIn(d.staff, d.orgId, d.queueId);
          await callNext(d.staff, d.orgId, d.queueId);
          await advance(
            d.staff,
            d.orgId,
            d.queueId,
            AdvanceAction.startServing,
            visit.ticketId,
          );
          await fixture.advanceClock(const Duration(minutes: 2));
          await advance(
            d.staff,
            d.orgId,
            d.queueId,
            AdvanceAction.complete,
            visit.ticketId,
          );
        }
        final avgBefore =
            (await d.staff.queueOps.watchPublicQueueProjection(d.queueId).first)
                .data
                .effectiveAvgServiceMinutes;
        expect(avgBefore, 2.0);

        final customer = await joined(d.code);
        final ticket =
            (await customer.watchCustomerActiveTickets().first).data.single;
        await callNext(d.staff, d.orgId, d.queueId);
        await fixture.advanceClock(const Duration(minutes: 1));
        await advance(
          d.staff,
          d.orgId,
          d.queueId,
          AdvanceAction.startServing,
          ticket.ticketId,
        );

        await fixture.advanceClock(const Duration(hours: 3, minutes: 59));
        expect(
          (await d.staff.queueOps.watchPublicQueueProjection(d.queueId).first)
              .data
              .activeTicketStatus,
          ActiveTicketStatus.serving,
        );
        expect(
          (await customer.watchCustomerActiveTickets().first).data,
          hasLength(1),
        );

        await fixture.advanceClock(const Duration(minutes: 1));
        final projection =
            (await d.staff.queueOps.watchPublicQueueProjection(d.queueId).first)
                .data;
        expect(projection.activeTicketStatus, isNull);
        expect(projection.effectiveAvgServiceMinutes, avgBefore);
        expect(
          (await customer.watchCustomerActiveTickets().first).data,
          isEmpty,
        );
        final finalized =
            (await customer.listCustomerTicketHistory()).items.single;
        expect(finalized.status, TicketStatus.completedAutoClosed);
        expect(finalized.waitDurationSeconds, 60);
        expect(finalized.serviceDurationSeconds, isNull);
        await expectApiFailure(
          () => advance(
            d.staff,
            d.orgId,
            d.queueId,
            AdvanceAction.complete,
            ticket.ticketId,
          ),
          'invalid_ticket_state',
        );
      });

      test(
        'auto-closing the last serving visit closes a draining Queue',
        () async {
          final d = await desk();
          final ticket = await walkIn(d.staff, d.orgId, d.queueId);
          await callNext(d.staff, d.orgId, d.queueId);
          await advance(
            d.staff,
            d.orgId,
            d.queueId,
            AdvanceAction.startServing,
            ticket.ticketId,
          );
          await d.staff.queueOps.transitionQueueStatus(
            orgId: d.orgId,
            queueId: d.queueId,
            action: QueueTransitionAction.closeDrain,
          );
          await fixture.advanceClock(const Duration(hours: 4));
          final projection =
              (await d.staff.queueOps
                      .watchPublicQueueProjection(d.queueId)
                      .first)
                  .data;
          expect(projection.status, QueueStatus.closed);
          expect(projection.activeTicketStatus, isNull);
        },
      );

      test('Cairo midnight cancels waiting and called Tickets, auto-closes serving, closes Queues and restarts numbering', () async {
        final d = await desk();
        final queueB = await d.admin.organization.createQueue(
          requestId: freshRequest(),
          orgId: d.orgId,
          nameEn: 'Second desk',
          prefix: 'B',
        );
        await d.admin.queueOps.transitionQueueStatus(
          orgId: d.orgId,
          queueId: queueB.queueId,
          action: QueueTransitionAction.open,
        );
        // Probe the fixture's current UTC clock from a Customer Ticket in Queue B.
        onMidnightSweepChanged?.call(true);
        addTearDown(() => onMidnightSweepChanged?.call(false));
        final probeCustomer = await fixture.createCustomer();
        var probe = await probeCustomer.joinQueue(queueB.fallbackCode);
        var todayCairo = CairoTime.dateString(probe.joinedAt);
        var midnightUtc = CairoTime.staffReadableUntil(todayCairo);
        var toTwoMinutesBefore =
            midnightUtc.difference(probe.joinedAt) - const Duration(minutes: 2);
        if (toTwoMinutesBefore.isNegative) {
          // If the fixture starts within 2 minutes of midnight, cross it once
          // and target the following Cairo midnight.
          await fixture.advanceClock(
            midnightUtc.difference(probe.joinedAt) + const Duration(minutes: 1),
          );
          await d.staff.queueOps.transitionQueueStatus(
            orgId: d.orgId,
            queueId: d.queueId,
            action: QueueTransitionAction.open,
          );
          await d.admin.queueOps.transitionQueueStatus(
            orgId: d.orgId,
            queueId: queueB.queueId,
            action: QueueTransitionAction.open,
          );
          probe = await probeCustomer.joinQueue(queueB.fallbackCode);
          todayCairo = CairoTime.dateString(probe.joinedAt);
          midnightUtc = CairoTime.staffReadableUntil(todayCairo);
          toTwoMinutesBefore =
              midnightUtc.difference(probe.joinedAt) -
              const Duration(minutes: 2);
        }
        await fixture.advanceClock(toTwoMinutesBefore);

        // Queue A: one Serving Customer Ticket (started 2 min before midnight)
        // and one Waiting Customer Ticket.
        final servingCustomer = await joined(d.code);
        final servingTicket =
            (await servingCustomer.watchCustomerActiveTickets().first)
                .data
                .single;
        final waitingCustomerA = await joined(d.code);
        await callNext(d.staff, d.orgId, d.queueId);
        await advance(
          d.staff,
          d.orgId,
          d.queueId,
          AdvanceAction.startServing,
          servingTicket.ticketId,
        );

        // Clear Queue B's probe and leave one Called (1 min before midnight,
        // so its Grace Timer has not expired) and one Waiting Ticket.
        await fixture.advanceClock(const Duration(minutes: 1));
        await probeCustomer.cancelTicket(probe.ticketId);
        final calledCustomerB = await joined(queueB.fallbackCode);
        final waitingCustomerB = await joined(queueB.fallbackCode);
        await callNext(d.admin, d.orgId, queueB.queueId);

        final sessionA =
            (await d.admin.organization
                    .watchOrganizationAndQueues(d.orgId)
                    .map((s) => s.data)
                    .first)
                .queues
                .firstWhere((q) => q.queueId == d.queueId)
                .currentSessionId!;
        final liveProjectionA = expectLater(
          d.staff.queueOps
              .watchPublicQueueProjection(d.queueId)
              .map((s) => s.data.status)
              .distinct(),
          emitsInOrder([QueueStatus.open, QueueStatus.closed]),
        );
        final liveSessionA = expectLater(
          d.staff.queueOps
              .watchActiveSessionTickets(
                orgId: d.orgId,
                queueId: d.queueId,
                sessionId: sessionA,
                statuses: {
                  TicketStatus.waiting,
                  TicketStatus.called,
                  TicketStatus.serving,
                },
              )
              .map((s) => s.data.length)
              .distinct(),
          // Backend midnightReset runs gateMidnightQueue (serving -> auto-closed)
          // and the cancel batch (waiting/called -> canceled) as separate
          // transactions, so live streams may observe 2 -> 1 -> 0.
          emitsInOrder([2, emitsThrough(0)]),
        );
        final liveCustomerA = expectLater(
          servingCustomer
              .watchCustomerActiveTickets()
              .map((s) => s.data.length)
              .distinct(),
          emitsInOrder([1, 0]),
        );

        // Cross Cairo midnight (00:00 Cairo).
        await fixture.advanceClock(const Duration(minutes: 1));
        await Future.wait([liveProjectionA, liveSessionA, liveCustomerA]);

        final projA =
            (await d.staff.queueOps.watchPublicQueueProjection(d.queueId).first)
                .data;
        final projB =
            (await d.admin.queueOps
                    .watchPublicQueueProjection(queueB.queueId)
                    .first)
                .data;
        expect(projA.status, QueueStatus.closed);
        expect(projA.waitingTicketIds, isEmpty);
        expect(projA.activeTicketStatus, isNull);
        expect(projB.status, QueueStatus.closed);
        expect(projB.waitingTicketIds, isEmpty);
        expect(projB.activeTicketStatus, isNull);

        final autoClosed =
            (await servingCustomer.listCustomerTicketHistory()).items.single;
        expect(autoClosed.status, TicketStatus.completedAutoClosed);
        expect(autoClosed.serviceDurationSeconds, isNull);
        expect(
          (await waitingCustomerA.listCustomerTicketHistory())
              .items
              .single
              .status,
          TicketStatus.canceled,
        );
        expect(
          (await calledCustomerB.listCustomerTicketHistory())
              .items
              .single
              .status,
          TicketStatus.canceled,
        );
        expect(
          (await waitingCustomerB.listCustomerTicketHistory())
              .items
              .single
              .status,
          TicketStatus.canceled,
        );

        // Reopening after midnight starts a fresh session at A-001 and is not reset again.
        final reopened = await d.staff.queueOps.transitionQueueStatus(
          orgId: d.orgId,
          queueId: d.queueId,
          action: QueueTransitionAction.open,
        );
        expect(reopened.sessionId, isNot(sessionA));
        final nextDayTicket = await walkIn(d.staff, d.orgId, d.queueId);
        expect(nextDayTicket.ticketNumber, 'A-001');
        await fixture.advanceClock(const Duration(minutes: 1));
        expect(
          (await d.staff.queueOps.watchPublicQueueProjection(d.queueId).first)
              .data
              .status,
          QueueStatus.open,
        );
      });

      test('checks role, assignment and live membership', () async {
        final d = await desk();
        await walkIn(d.staff, d.orgId, d.queueId);
        final customer = await fixture.createCustomerCaller();
        await expectApiFailure(
          () => callNext(customer, d.orgId, d.queueId),
          'forbidden_role',
        );
        final stranger = await fixture.createProvider();
        await expectApiFailure(
          () => callNext(stranger, d.orgId, d.queueId),
          'forbidden_org_access',
        );
        final id = freshRequest();
        await d.staff.queueOps.advanceTicket(
          orgId: d.orgId,
          queueId: d.queueId,
          action: AdvanceAction.callNext,
          requestId: id,
        );
        await d.admin.organization.removeStaffMember(
          orgId: d.orgId,
          staffUid: d.staff.uid,
        );
        // A retry re-checks live authorization before replaying.
        await expectApiFailure(
          () => d.staff.queueOps.advanceTicket(
            orgId: d.orgId,
            queueId: d.queueId,
            action: AdvanceAction.callNext,
            requestId: id,
          ),
          'forbidden_org_access',
        );
      });
    });

    group('API-24 and API-27 streams', () {
      test(
        'the projection follows the desk without customer details',
        () async {
          final d = await desk();
          final ticket = await walkIn(d.staff, d.orgId, d.queueId);
          final seenSnapshot = await d.staff.queueOps
              .watchPublicQueueProjection(d.queueId)
              .first;
          expect(seenSnapshot.isFromCache, isFalse);
          final seen = expectLater(
            d.staff.queueOps
                .watchPublicQueueProjection(d.queueId)
                .map(
                  (snapshot) => (
                    snapshot.data.waitingTicketIds.length,
                    snapshot.data.activeTicketStatus,
                  ),
                )
                .distinct(),
            emitsInOrder([
              (1, null),
              (0, ActiveTicketStatus.called),
              (0, ActiveTicketStatus.serving),
              (0, null),
            ]),
          );
          await callNext(d.staff, d.orgId, d.queueId);
          await advance(
            d.staff,
            d.orgId,
            d.queueId,
            AdvanceAction.startServing,
            ticket.ticketId,
          );
          await advance(
            d.staff,
            d.orgId,
            d.queueId,
            AdvanceAction.complete,
            ticket.ticketId,
          );
          await seen;
        },
      );

      test('the session stream is ordered, filtered and live', () async {
        final d = await desk();
        final app = await joined(d.code);
        final appTicket =
            (await app.watchCustomerActiveTickets().first).data.single;
        final walk = await walkIn(d.staff, d.orgId, d.queueId, 'Karim');
        final sessionId =
            (await d.staff.organization
                    .watchOrganizationAndQueues(d.orgId)
                    .map((snapshot) => snapshot.data)
                    .first)
                .queues
                .single
                .currentSessionId!;
        Stream<List<Ticket>> watch(Set<TicketStatus> statuses) => d
            .staff
            .queueOps
            .watchActiveSessionTickets(
              orgId: d.orgId,
              queueId: d.queueId,
              sessionId: sessionId,
              statuses: statuses,
            )
            .map((snapshot) => snapshot.data);
        final all = {
          TicketStatus.waiting,
          TicketStatus.called,
          TicketStatus.serving,
          TicketStatus.missed,
        };
        expect((await watch(all).first).map((t) => t.ticketId), [
          appTicket.ticketId,
          walk.ticketId,
        ]);
        expect((await watch({TicketStatus.called}).first), isEmpty);
        final foreignSessionStream = d.staff.queueOps.watchActiveSessionTickets(
          orgId: d.orgId,
          queueId: d.queueId,
          sessionId: 'ses_other',
          statuses: all,
        );
        if (deniesForeignSessionRead) {
          await expectStreamFailure(
            foreignSessionStream,
            'forbidden_org_access',
          );
        } else {
          expect(
            (await foreignSessionStream.map((snapshot) => snapshot.data).first),
            isEmpty,
          );
        }
        final live = expectLater(
          watch(all)
              .map((tickets) => tickets.map((t) => t.status.name).join(','))
              .distinct(),
          emitsInOrder(['waiting,waiting', 'called,waiting', 'missed,waiting']),
        );
        await callNext(d.staff, d.orgId, d.queueId);
        await advance(
          d.staff,
          d.orgId,
          d.queueId,
          AdvanceAction.skip,
          appTicket.ticketId,
        );
        await live;
        expect(
          (await watch(all).first).first.displayLabel,
          appTicket.displayLabel,
        );
      });

      test(
        'the session stream is limited to the Queue team and valid statuses',
        () async {
          final d = await desk();
          final sessionId =
              (await d.staff.organization
                      .watchOrganizationAndQueues(d.orgId)
                      .map((snapshot) => snapshot.data)
                      .first)
                  .queues
                  .single
                  .currentSessionId!;
          final stranger = await fixture.createProvider();
          await expectStreamFailure(
            stranger.queueOps.watchActiveSessionTickets(
              orgId: d.orgId,
              queueId: d.queueId,
              sessionId: sessionId,
              statuses: {TicketStatus.waiting},
            ),
            'forbidden_org_access',
          );
          final customer = await fixture.createCustomerCaller();
          await expectStreamFailure(
            customer.queueOps.watchActiveSessionTickets(
              orgId: d.orgId,
              queueId: d.queueId,
              sessionId: sessionId,
              statuses: {TicketStatus.waiting},
            ),
            'forbidden_role',
          );
          for (final statuses in [
            <TicketStatus>{},
            {TicketStatus.completed},
          ]) {
            await expectStreamFailure(
              d.staff.queueOps.watchActiveSessionTickets(
                orgId: d.orgId,
                queueId: d.queueId,
                sessionId: sessionId,
                statuses: statuses,
              ),
              'invalid_input',
            );
          }
        },
      );
    });
  });
}
