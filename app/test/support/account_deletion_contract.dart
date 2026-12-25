import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:flutter_test/flutter_test.dart';

import 'auth_repository_contract.dart';
import 'provider_fixture.dart';

const _email = 'nour@example.com';
const _password = 'password123';
const _name = 'Nour Hassan';

/// What API-03 `deleteAccount` does to everyone else's data: the Queues the
/// account stood in, the Team it belonged to and the Tickets it leaves behind.
void defineAccountDeletionContract(
  AuthRepositoryContractTarget Function() currentTarget,
) {
  group('API-03 deleteAccount', () {
    late AuthRepositoryContractTarget target;
    late AuthRepository repo;
    var nextRequest = 5000;

    setUp(() {
      target = currentTarget();
      repo = target.repository;
    });

    String freshRequest() => requestId(nextRequest++);

    Future<String> register(AccountRole role) async {
      final user = await repo.signUpWithEmail(
        email: _email,
        password: _password,
      );
      await target.verifyEmail(_email);
      await repo.refreshCurrentUser();
      await repo.registerUser(role: role, displayName: _name, language: 'en');
      return user.uid;
    }

    /// An Admin's venue with [queueCount] open Queues.
    Future<_Venue> venue({int queueCount = 1}) async {
      final admin = await target.venues.createProvider();
      final org = await admin.organization.createOrganization(
        requestId: freshRequest(),
        nameEn: 'Nile Clinic',
        category: OrganizationCategory.clinic,
      );
      final queues = <QueueConfig>[];
      for (final prefix in ['A', 'B'].take(queueCount)) {
        final queue = await admin.organization.createQueue(
          requestId: freshRequest(),
          orgId: org.orgId,
          nameEn: 'Window $prefix',
          prefix: prefix,
        );
        await admin.queueOps.transitionQueueStatus(
          orgId: org.orgId,
          queueId: queue.queueId,
          action: QueueTransitionAction.open,
        );
        queues.add(queue);
      }
      return _Venue(admin, org.orgId, queues, freshRequest);
    }

    Future<void> expectRefused(String errorCode, {String phrase = 'DELETE'}) =>
        expectApiFailure(
          () => repo.deleteAccount(confirmPhrase: phrase),
          errorCode,
        );

    test('cancels Waiting and Called Tickets, returns their IDs and moves the '
        'Queue up', () async {
      final place = await venue(queueCount: 2);
      final [waitingAt, calledAt] = place.queues;
      await register(AccountRole.customer);
      final customer = target.asCustomer();
      final waiting = await customer.joinQueue(waitingAt.fallbackCode);
      final called = await customer.joinQueue(calledAt.fallbackCode);
      await place.callNext(calledAt);
      final other = await target.venues.createCustomer();
      final behind = await other.joinQueue(waitingAt.fallbackCode);
      final next = await other.joinQueue(calledAt.fallbackCode);

      final result = await repo.deleteAccount(confirmPhrase: 'DELETE');

      expect(result.deleted, isTrue);
      expect(result.canceledTicketIds, [waiting.ticketId, called.ticketId]);
      final moved = await place.projection(waitingAt);
      expect(moved.waitingTicketIds, [behind.ticketId]);
      expect(moved.countedSessionTickets, 1);
      final freed = await place.projection(calledAt);
      expect(freed.nowServingNumber, isNull);
      expect(freed.activeTicketStatus, isNull);
      expect(freed.waitingTicketIds, [next.ticketId]);
      expect(freed.countedSessionTickets, 1);
      expect((await place.callNext(calledAt)).ticketId, next.ticketId);

      final others = (await other.watchCustomerActiveTickets().first).data;
      expect(others.map((ticket) => ticket.status), [
        TicketStatus.waiting,
        TicketStatus.called,
      ]);
      expect(
        others.map((ticket) => ticket.displayLabel),
        isNot(contains(_name)),
      );
      expect(
        others.map((ticket) => ticket.displayLabel),
        isNot(contains('Deleted User')),
      );
    });

    test('closes a draining Queue that held nobody else', () async {
      final place = await venue();
      final queue = place.queues.single;
      await register(AccountRole.customer);
      await target.asCustomer().joinQueue(queue.fallbackCode);
      await place.admin.queueOps.transitionQueueStatus(
        orgId: place.orgId,
        queueId: queue.queueId,
        action: QueueTransitionAction.closeDrain,
      );
      await repo.deleteAccount(confirmPhrase: 'DELETE');
      expect((await place.projection(queue)).status, QueueStatus.closed);
    });

    test('leaves a Ticket in service being served, without the name', () async {
      final place = await venue();
      final queue = place.queues.single;
      await register(AccountRole.customer);
      final ticket = await target.asCustomer().joinQueue(queue.fallbackCode);
      await place.callNext(queue);
      await place.advance(queue, AdvanceAction.startServing, ticket.ticketId);
      final desk = <List<Ticket>>[];
      final watching = place
          .desk(queue, ticket.sessionId)
          .listen((tickets) => desk.add(tickets));
      addTearDown(watching.cancel);
      await pumpEventQueue();
      expect(desk.last.single.displayLabel, _name);

      final result = await repo.deleteAccount(confirmPhrase: 'DELETE');
      await pumpEventQueue();

      expect(result.canceledTicketIds, isEmpty);
      final served = desk.last.single;
      expect(served.ticketId, ticket.ticketId);
      expect(served.status, TicketStatus.serving);
      expect(served.displayLabel, 'Deleted User');
      expect(served.customerUid, isNull);
      expect(
        (await place.projection(queue)).activeTicketStatus,
        ActiveTicketStatus.serving,
      );
      final done = await place.advance(
        queue,
        AdvanceAction.complete,
        ticket.ticketId,
      );
      expect(done.status, TicketStatus.completed);
      expect(done.displayLabel, 'Deleted User');
    });

    test(
      'anonymizes past Tickets, and no desk snapshot shows the name again',
      () async {
        final place = await venue(queueCount: 2);
        final [missedAt, completedAt] = place.queues;
        await register(AccountRole.customer);
        final customer = target.asCustomer();
        final completed = await customer.joinQueue(completedAt.fallbackCode);
        await place.callNext(completedAt);
        await place.advance(
          completedAt,
          AdvanceAction.startServing,
          completed.ticketId,
        );
        await place.advance(
          completedAt,
          AdvanceAction.complete,
          completed.ticketId,
        );
        final missed = await customer.joinQueue(missedAt.fallbackCode);
        await place.callNext(missedAt);
        await place.advance(missedAt, AdvanceAction.skip, missed.ticketId);
        final waiting = await customer.joinQueue(missedAt.fallbackCode);
        final before = await customer.listCustomerTicketHistory();
        expect(before.items.map((ticket) => ticket.ticketId), {
          missed.ticketId,
          completed.ticketId,
        });
        final desk = <List<Ticket>>[];
        final watching = place
            .desk(missedAt, missed.sessionId)
            .listen((tickets) => desk.add(tickets));
        addTearDown(watching.cancel);
        await pumpEventQueue();
        expect(desk.single.map((ticket) => ticket.ticketId), [
          missed.ticketId,
          waiting.ticketId,
        ]);

        await repo.deleteAccount(confirmPhrase: 'DELETE');
        await pumpEventQueue();

        final after = desk.skip(1).expand((tickets) => tickets);
        expect(after, isNotEmpty);
        expect(after.map((ticket) => ticket.displayLabel).toSet(), {
          'Deleted User',
        });
        final kept = desk.last.single;
        expect(kept.ticketId, missed.ticketId);
        expect(kept.status, TicketStatus.missed);
        expect(kept.finalizedAt, isNotNull);
        expect(kept.customerUid, isNull);
        expect((await customer.listCustomerTicketHistory()).items, isEmpty);
        expect(
          (await customer.watchCustomerActiveTickets().first).data,
          isEmpty,
        );
      },
    );

    test('ends a Staff membership while the venue continues', () async {
      final place = await venue();
      final queue = place.queues.single;
      final uid = await register(AccountRole.serviceProvider);
      final invite = await place.admin.organization.createStaffInvite(
        requestId: freshRequest(),
        orgId: place.orgId,
        assignedQueueIds: [queue.queueId],
      );
      final staff = target.asProvider();
      await staff.organization.redeemStaffInvite(invite.invite.inviteCode);
      final customer = await target.venues.createCustomer();
      final ticket = await customer.joinQueue(queue.fallbackCode);
      final teams = <List<String>>[];
      final watching = place.admin.organization
          .watchOrganizationTeam(place.orgId)
          .listen(
            (snapshot) => teams.add([
              for (final member in snapshot.data.staffMembers) member.uid,
            ]),
          );
      addTearDown(watching.cancel);
      await pumpEventQueue();
      expect(teams.last, [uid]);

      final result = await repo.deleteAccount(confirmPhrase: 'DELETE');
      await pumpEventQueue();

      expect(result.canceledTicketIds, isEmpty);
      expect(teams.last, isEmpty);
      final organization =
          (await place.admin.organization
                  .watchOrganizationAndQueues(place.orgId)
                  .first)
              .data;
      expect(organization.organization.staffCount, 0);
      expect(organization.queues.single.status, QueueStatus.open);
      expect((await place.projection(queue)).waitingTicketIds, [
        ticket.ticketId,
      ]);
      await expectApiFailure(
        () => staff.queueOps.advanceTicket(
          orgId: place.orgId,
          queueId: queue.queueId,
          action: AdvanceAction.callNext,
          requestId: freshRequest(),
        ),
        'forbidden_org_access',
      );
    });

    test('is refused to an Admin until the Organization is deleted', () async {
      await register(AccountRole.serviceProvider);
      final admin = target.asProvider();
      final organization = await admin.organization.createOrganization(
        requestId: freshRequest(),
        nameEn: 'Nile Clinic',
        category: OrganizationCategory.clinic,
      );
      await expectRefused('org_must_be_deleted');
      expect(repo.currentUser, isNotNull);
      final read = await admin.organization
          .watchOrganizationAndQueues(organization.orgId)
          .first;
      expect(read.data.organization.adminUid, admin.uid);

      await admin.organization.deleteOrganization(
        orgId: organization.orgId,
        confirmPhrase: 'DELETE',
      );
      final result = await repo.deleteAccount(confirmPhrase: 'DELETE');
      expect(result.deleted, isTrue);
    });

    test('needs a sign-in of at most 300 seconds ago', () async {
      await register(AccountRole.customer);
      await target.advanceClock(const Duration(seconds: 301));
      await expectRefused('reauth_required');
      await repo.reauthenticateWithPassword(password: _password);
      await target.advanceClock(const Duration(seconds: 300));
      expect(
        (await repo.deleteAccount(confirmPhrase: 'DELETE')).deleted,
        isTrue,
      );
    });

    test('changes nothing when it is refused', () async {
      final place = await venue();
      final queue = place.queues.single;
      final uid = await register(AccountRole.customer);
      final customer = target.asCustomer();
      final ticket = await customer.joinQueue(queue.fallbackCode);
      for (final phrase in ['delete', ' DELETE', 'DELETE ', '']) {
        await expectRefused('invalid_input', phrase: phrase);
      }
      await target.advanceClock(const Duration(seconds: 301));
      await expectRefused('reauth_required');

      expect(repo.currentUser?.uid, uid);
      final profile = (await repo.watchUserProfile(uid).first).data;
      expect(profile?.displayName, _name);
      final active = (await customer.watchCustomerActiveTickets().first).data;
      expect(active.single.ticketId, ticket.ticketId);
      expect(active.single.displayLabel, _name);
      expect((await place.projection(queue)).waitingTicketIds, [
        ticket.ticketId,
      ]);
    });

    test('ends the session and the old email and password', () async {
      final uid = await register(AccountRole.customer);
      final states = <AuthUser?>[];
      final watching = repo.watchAuthState().listen(states.add);
      addTearDown(watching.cancel);
      await repo.deleteAccount(confirmPhrase: 'DELETE');
      await pumpEventQueue();
      expect(repo.currentUser, isNull);
      expect(states.last, isNull);
      await expectApiFailure(repo.refreshCurrentUser, 'unauthenticated');
      await expectApiFailure(
        () => repo.signInWithEmail(email: _email, password: _password),
        'unauthenticated',
      );

      final fresh = await repo.signUpWithEmail(
        email: _email,
        password: _password,
      );
      expect(fresh.uid, isNot(uid));
      expect((await repo.watchUserProfile(fresh.uid).first).data, isNull);
    });

    test('gives the same Google account a fresh start', () async {
      await repo.signInWithGoogle();
      final uid = repo.currentUser!.uid;
      await repo.registerUser(
        role: AccountRole.customer,
        displayName: _name,
        language: 'en',
      );
      await repo.deleteAccount(confirmPhrase: 'DELETE');

      expect(await repo.signInWithGoogle(), GoogleSignInOutcome.signedIn);
      final fresh = repo.currentUser!;
      expect(fresh.uid, isNot(uid));
      expect((await repo.watchUserProfile(fresh.uid).first).data, isNull);
    });
  });
}

/// A venue seen from its Admin's desk.
final class _Venue {
  _Venue(this.admin, this.orgId, this.queues, this._freshRequest);

  final ProviderSession admin;
  final String orgId;
  final List<QueueConfig> queues;
  final String Function() _freshRequest;

  Future<Ticket> callNext(QueueConfig queue) async =>
      (await admin.queueOps.advanceTicket(
        orgId: orgId,
        queueId: queue.queueId,
        action: AdvanceAction.callNext,
        requestId: _freshRequest(),
      )).ticket;

  Future<Ticket> advance(
    QueueConfig queue,
    AdvanceAction action,
    String ticketId,
  ) async => (await admin.queueOps.advanceTicket(
    orgId: orgId,
    queueId: queue.queueId,
    action: action,
    ticketId: ticketId,
  )).ticket;

  Future<PublicQueueProjection> projection(QueueConfig queue) async =>
      (await admin.queueOps.watchPublicQueueProjection(queue.queueId).first)
          .data;

  /// Everything API-27 lets a desk read.
  Stream<List<Ticket>> desk(QueueConfig queue, String sessionId) => admin
      .queueOps
      .watchActiveSessionTickets(
        orgId: orgId,
        queueId: queue.queueId,
        sessionId: sessionId,
        statuses: const {
          TicketStatus.waiting,
          TicketStatus.called,
          TicketStatus.serving,
          TicketStatus.missed,
        },
      )
      .map((snapshot) => snapshot.data);
}
