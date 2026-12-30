import 'package:dawr/core/domain/adaptive_eta.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:flutter_test/flutter_test.dart';

typedef CustomerTicketFixture = ({
  String primaryQrUrl,
  CustomerTicketRepository customer,
  CustomerTicketRepository otherCustomer,
  Future<CustomerTicketRepository> Function(String uid) createCustomer,
  Future<Ticket> Function(String queueId) callNext,
  Future<Ticket> Function(String queueId) startServing,
  Future<Ticket> Function(String queueId) complete,
  Future<void> Function(String queueId, QueueStatus status) setQueueStatus,
  Future<void> Function(Duration) advanceClock,
  Future<void> Function() dispose,
});

void defineCustomerTicketRepositoryContract({
  required String name,
  required Future<CustomerTicketFixture> Function() createFixture,
}) {
  group('$name CustomerTicketRepository contract', () {
    late CustomerTicketFixture fixture;

    setUp(() async {
      fixture = await createFixture();
      addTearDown(fixture.dispose);
    });

    test(
      'replays the current active Tickets and publishes live changes',
      () async {
        final stream = fixture.customer.watchCustomerActiveTickets();
        final firstSubscriber = expectLater(
          stream
              .take(3)
              .map(
                (snapshot) =>
                    snapshot.data.map((ticket) => ticket.status).toList(),
              ),
          emitsInOrder([
            <TicketStatus>[],
            [TicketStatus.waiting],
            [TicketStatus.called],
          ]),
        );
        final ticket = await fixture.customer.joinQueue('K7M4P9');
        expect((await stream.first).data.single.ticketId, ticket.ticketId);

        final projection = fixture.otherCustomer.watchPublicQueueProjection(
          ticket.queueId,
        );
        final updates = expectLater(
          projection
              .take(2)
              .map(
                (snapshot) => (
                  snapshot.data.waitingTicketIds.join(','),
                  snapshot.data.activeTicketStatus,
                ),
              ),
          emitsInOrder([
            (ticket.ticketId, null),
            ('', ActiveTicketStatus.called),
          ]),
        );
        await fixture.callNext(ticket.queueId);
        await firstSubscriber;
        await updates;
      },
    );

    test(
      'expires the Called Ticket without calling the next visitor',
      () async {
        final first = await fixture.customer.joinQueue('K7M4P9');
        final next = await fixture.otherCustomer.joinQueue('K7M4P9');
        final called = await fixture.callNext(first.queueId);
        await fixture.advanceClock(const Duration(minutes: 3));
        expect(
          (await fixture.customer.watchCustomerActiveTickets().first).data,
          isEmpty,
        );
        final projection =
            (await fixture.customer
                    .watchPublicQueueProjection(first.queueId)
                    .first)
                .data;
        expect(projection.activeTicketStatus, isNull);
        expect(projection.waitingTicketIds, [next.ticketId]);
        final history = await fixture.customer.listCustomerTicketHistory();
        expect(history.items.single.status, TicketStatus.missed);
        expect(history.items.single.finalizedAt, isNotNull);
        expect(
          history.items.single.finalizedAt!.isBefore(called.graceExpiresAt!),
          isFalse,
        );
        expect(history.items.single.graceExpiresAt, isNull);
        // Ended Tickets are listed for their owner only.
        expect(
          (await fixture.otherCustomer.listCustomerTicketHistory()).items,
          isEmpty,
        );
      },
    );

    test(
      'starting service stops the grace timer and completion clears the slot',
      () async {
        final ticket = await fixture.customer.joinQueue('K7M4P9');
        await fixture.callNext(ticket.queueId);
        await fixture.advanceClock(const Duration(minutes: 1));
        final serving = await fixture.startServing(ticket.queueId);
        expect(serving.status, TicketStatus.serving);
        await fixture.advanceClock(const Duration(minutes: 3));
        final completed = await fixture.complete(ticket.queueId);
        expect(completed.status, TicketStatus.completed);
        expect(completed.waitDurationSeconds, 60);
        expect(completed.serviceDurationSeconds, 180);
        final history = await fixture.customer.listCustomerTicketHistory();
        expect(history.items.single.ticketId, ticket.ticketId);
      },
    );

    test(
      'cancellation removes a Called Ticket and applies only its own cooldown',
      () async {
        final ticket = await fixture.customer.joinQueue('K7M4P9');
        await expectLater(
          fixture.otherCustomer.cancelTicket(ticket.ticketId),
          throwsA(_failure('not_found')),
        );
        await fixture.callNext(ticket.queueId);
        final canceled = await fixture.customer.cancelTicket(ticket.ticketId);
        expect(canceled.ticket.status, TicketStatus.canceled);
        expect(canceled.ticket.graceExpiresAt, isNull);
        expect(
          canceled.cooldownUntil.difference(canceled.ticket.finalizedAt!),
          const Duration(minutes: 5),
        );
        final projection =
            (await fixture.customer
                    .watchPublicQueueProjection(ticket.queueId)
                    .first)
                .data;
        expect(projection.activeTicketStatus, isNull);
        expect(projection.countedSessionTickets, 0);
        await expectLater(
          fixture.customer.cancelTicket(ticket.ticketId),
          throwsA(_failure('invalid_ticket_state')),
        );
        await expectLater(
          fixture.customer.joinQueue('K7M4P9'),
          throwsA(
            _failure('rejoin_cooldown_active').having(
              (failure) => failure.params['retryAfterSeconds'],
              'retryAfterSeconds',
              300,
            ),
          ),
        );
        final other = await fixture.otherCustomer.joinQueue('K7M4P9');
        expect(other.ticketNumber, 'A-002');
        await fixture.advanceClock(const Duration(minutes: 5));
        final rejoined = await fixture.customer.joinQueue('K7M4P9');
        expect(rejoined.ticketNumber, 'A-003');
      },
    );

    test('leaving while Waiting moves up the people behind and starts the '
        'cooldown as the Ticket ends', () async {
      final ticket = await fixture.customer.joinQueue('K7M4P9');
      final behind = await fixture.otherCustomer.joinQueue('K7M4P9');
      final last = await (await fixture.createCustomer('customer_3'))
          .joinQueue('K7M4P9');
      Future<List<String>> waiting() async =>
          (await fixture.otherCustomer
                  .watchPublicQueueProjection(ticket.queueId)
                  .first)
              .data
              .waitingTicketIds;
      expect(await waiting(), [
        ticket.ticketId,
        behind.ticketId,
        last.ticketId,
      ]);

      await fixture.advanceClock(const Duration(minutes: 1));
      final left = await fixture.customer.cancelTicket(ticket.ticketId);
      expect(await waiting(), [behind.ticketId, last.ticketId]);
      expect(left.ticket.calledAt, isNull);
      expect(
        left.cooldownUntil.difference(left.ticket.finalizedAt!),
        const Duration(minutes: 5),
      );
      expect(
        (await fixture.customer.watchCustomerActiveTickets().first).data,
        isEmpty,
      );
    });

    test('a cancellation refused while Serving starts no cooldown', () async {
      final ticket = await fixture.customer.joinQueue('K7M4P9');
      await fixture.callNext(ticket.queueId);
      await fixture.startServing(ticket.queueId);
      await expectLater(
        fixture.customer.cancelTicket(ticket.ticketId),
        throwsA(_failure('ticket_already_serving')),
      );
      expect(
        (await fixture.customer.watchCustomerActiveTickets().first)
            .data
            .single
            .status,
        TicketStatus.serving,
      );
      await fixture.complete(ticket.queueId);
      final rejoined = await fixture.customer.joinQueue('K7M4P9');
      expect(rejoined.ticketNumber, 'A-002');
    });

    test(
      'finds the existing Ticket while paused and rejects new joins',
      () async {
        final ticket = await fixture.customer.joinQueue('K7M4P9');
        await fixture.setQueueStatus(ticket.queueId, QueueStatus.paused);
        final ownPreview = await fixture.customer.lookupQueue('  k7m4p9  ');
        final otherPreview = await fixture.otherCustomer.lookupQueue('K7M4P9');
        expect(ownPreview.existingTicketId, ticket.ticketId);
        expect(otherPreview.existingTicketId, isNull);
        expect(otherPreview.status, QueueStatus.paused);
        await expectLater(
          fixture.customer.joinQueue('K7M4P9'),
          throwsA(
            _failure('already_in_queue').having(
              (failure) => failure.params['existingTicketId'],
              'existingTicketId',
              ticket.ticketId,
            ),
          ),
        );
        await expectLater(
          fixture.otherCustomer.joinQueue('K7M4P9'),
          throwsA(_failure('queue_paused')),
        );
      },
    );

    test(
      'rejects more than three active Tickets for the same Customer',
      () async {
        for (final code in ['K7M4P9', 'N8R5T2', 'C4H7W2']) {
          await fixture.customer.joinQueue(code);
        }
        await expectLater(
          fixture.customer.joinQueue('B8S5Y3'),
          throwsA(_failure('active_ticket_limit_reached')),
        );
        expect(
          (await fixture.otherCustomer.watchCustomerActiveTickets().first).data,
          isEmpty,
        );
        final ticket = await fixture.otherCustomer.joinQueue('B8S5Y3');
        expect(ticket.ticketNumber, 'D-001');
      },
    );

    test(
      'capacity counts completed Tickets and cancellation releases a place',
      () async {
        final first = await fixture.customer.joinQueue('C4H7W2');
        await fixture.callNext(first.queueId);
        await fixture.startServing(first.queueId);
        await expectLater(
          fixture.customer.cancelTicket(first.ticketId),
          throwsA(_failure('ticket_already_serving')),
        );
        await fixture.complete(first.queueId);
        final second = await fixture.otherCustomer.joinQueue('C4H7W2');
        for (var i = 0; i < 8; i++) {
          final customer = await fixture.createCustomer('new_customer_$i');
          await customer.joinQueue('C4H7W2');
        }
        await expectLater(
          fixture.customer.joinQueue('C4H7W2'),
          throwsA(_failure('queue_capacity_reached')),
        );
        await fixture.otherCustomer.cancelTicket(second.ticketId);
        expect(
          (await fixture.customer.joinQueue('C4H7W2')).ticketNumber,
          'C-011',
        );
      },
    );

    test(
      'failed guesses consume a separate rate window per command and Customer',
      () async {
        for (var i = 0; i < 10; i++) {
          await expectLater(
            fixture.customer.lookupQueue('https://other.example/q/K7M4P9'),
            throwsA(_failure('queue_code_invalid')),
          );
        }
        await fixture.advanceClock(
          const Duration(seconds: 52, milliseconds: 200),
        );
        await expectLater(
          fixture.customer.lookupQueue('K7M4P9'),
          throwsA(
            _failure('rate_limited').having(
              (failure) => failure.params['retryAfterSeconds'],
              'retryAfterSeconds',
              8,
            ),
          ),
        );
        for (var i = 0; i < 5; i++) {
          await expectLater(
            fixture.customer.joinQueue('XXXXX9'),
            throwsA(_failure('queue_code_invalid')),
          );
        }
        await expectLater(
          fixture.customer.joinQueue('K7M4P9'),
          throwsA(
            _failure('rate_limited').having(
              (failure) => failure.params['retryAfterSeconds'],
              'retryAfterSeconds',
              60,
            ),
          ),
        );
        expect(
          (await fixture.otherCustomer.lookupQueue('K7M4P9')).waitingCount,
          0,
        );
        await fixture.advanceClock(
          const Duration(seconds: 7, milliseconds: 800),
        );
        expect((await fixture.customer.lookupQueue('K7M4P9')).waitingCount, 0);
      },
    );

    test('paginates only the Customer’s recent finalized Tickets', () async {
      final old = await fixture.customer.joinQueue('K7M4P9');
      await fixture.customer.cancelTicket(old.ticketId);
      await fixture.advanceClock(const Duration(days: 365));
      // Crossing Cairo midnight closes every Queue; reopen them for the next day.
      for (final queueId in [
        'que_certificates',
        'que_registrar',
        'que_service',
        'que_clinic',
      ]) {
        await fixture.setQueueStatus(queueId, QueueStatus.open);
      }
      final earlier = await fixture.customer.joinQueue('N8R5T2');
      await fixture.customer.cancelTicket(earlier.ticketId);
      await fixture.advanceClock(const Duration(seconds: 1));
      final latest = await fixture.customer.joinQueue('B8S5Y3');
      await fixture.customer.cancelTicket(latest.ticketId);
      final other = await fixture.otherCustomer.joinQueue('K7M4P9');
      await fixture.otherCustomer.cancelTicket(other.ticketId);
      await fixture.customer.joinQueue('C4H7W2');

      final firstPage = await fixture.customer.listCustomerTicketHistory(
        pageSize: 1,
      );
      expect(firstPage.items.single.ticketId, latest.ticketId);
      expect(firstPage.hasMore, isTrue);
      final nextPage = await fixture.customer.listCustomerTicketHistory(
        pageSize: 1,
        startAfterCursor: firstPage.nextCursor,
      );
      expect(nextPage.items.single.ticketId, earlier.ticketId);
      expect(nextPage.hasMore, isFalse);
      expect(nextPage.nextCursor, isNull);
    });

    test('R-16 a preview estimates what the new Ticket then shows', () async {
      // Three visits of uneven length, so that the average needs rounding.
      var guests = 0;
      Future<CustomerTicketRepository> guest() =>
          fixture.createCustomer('guest_${guests++}');
      for (final seconds in [100, 200, 190]) {
        final ticket = await (await guest()).joinQueue('K7M4P9');
        await fixture.callNext(ticket.queueId);
        await fixture.startServing(ticket.queueId);
        await fixture.advanceClock(Duration(seconds: seconds));
        await fixture.complete(ticket.queueId);
      }
      for (var i = 0; i < 4; i++) {
        await (await guest()).joinQueue('K7M4P9');
      }
      await fixture.callNext('que_certificates');

      (int?, int, bool, bool) shown(TicketEstimate estimate) => (
        estimate.minutes,
        estimate.waitingAhead,
        estimate.deskBusy,
        estimate.paused,
      );
      final preview = await fixture.customer.lookupQueue('K7M4P9');
      final ticket = await fixture.customer.joinQueue('K7M4P9');
      final queue = await fixture.customer
          .watchPublicQueueProjection(ticket.queueId)
          .first;
      expect(
        shown(previewEstimate(preview)),
        shown(ticketEstimate(ticket, queue.data)!),
      );
    });

    test('a join sent again names the Ticket the first one issued', () async {
      final ticket = await fixture.customer.joinQueue('K7M4P9');
      await expectLater(
        fixture.customer.joinQueue('K7M4P9'),
        throwsA(
          _failure('already_in_queue').having(
            (failure) => failure.params['existingTicketId'],
            'existingTicketId',
            ticket.ticketId,
          ),
        ),
      );
      expect(
        (await fixture.customer.lookupQueue('K7M4P9')).existingTicketId,
        ticket.ticketId,
      );
    });

    test('issues sequential Tickets shared across Customers', () async {
      final first = await fixture.customer.joinQueue('k7m4p9');
      final second = await fixture.otherCustomer.joinQueue(
        fixture.primaryQrUrl,
      );
      expect((first.ticketNumber, second.ticketNumber), ('A-001', 'A-002'));
    });

    test(
      'readAlertThreshold matches the alertThreshold carried on the projection',
      () async {
        final ticket = await fixture.customer.joinQueue('K7M4P9');
        final projection =
            (await fixture.customer
                    .watchPublicQueueProjection(ticket.queueId)
                    .first)
                .data;
        expect(projection.alertThreshold, inInclusiveRange(1, 10));
        expect(
          await fixture.customer.readAlertThreshold(ticket.queueId),
          projection.alertThreshold,
        );
      },
    );
  });
}

TypeMatcher<ApiFailure> _failure(String code) =>
    isA<ApiFailure>().having((failure) => failure.errorCode, 'errorCode', code);
