import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/account_deletion_harness.dart';
import 'support/account_entry_harness.dart';
import 'support/app_harness.dart';
import 'support/fake_device_permissions.dart';
import 'support/flaky_auth_repository.dart';

const _conflict = ApiFailure(errorCode: 'conflict_retry');
const _reauthRequired = ApiFailure(errorCode: 'reauth_required');
const _refused = ApiFailure(errorCode: 'forbidden_org_access');
const _signedOut = ApiFailure(errorCode: 'unauthenticated');

void main() {
  group('A Customer', () {
    testWidgets(
      'sees what is canceled, deletes the account and gets a receipt',
      (tester) async {
        final world = await DeletionWorld.create();
        final tickets = world.takeTickets();
        final other = world.backend.joinQueue(
          'other',
          'Salma',
          FakeBackend.longNameCode,
        );
        await world.pump(tester);
        await openDeletion(tester, world.person);

        expect(find.text(en.deleteAccountTicketsHeading), findsOneWidget);
        for (final ticket in [tickets.waiting, tickets.called]) {
          expect(find.text(ticket.ticketNumber), findsOneWidget);
          expect(find.text(ticket.orgNameEn!), findsOneWidget);
          expect(find.text(ticket.queueNameEn!), findsOneWidget);
        }
        expect(find.text(en.ticketStatusWaiting), findsOneWidget);
        expect(find.text(en.ticketStatusCalled), findsOneWidget);
        expect(find.text(tickets.serving.ticketNumber), findsNothing);
        expect(find.text(en.deleteAccountServing), findsOneWidget);
        expect(isButtonEnabled(tester, en.deleteAccountConfirmAction), isFalse);

        await submitDeletion(tester);
        await tester.pumpAndSettle();

        expect(receiptScreen, findsOneWidget);
        expect(find.text(en.accountDeletedTitle), findsOneWidget);
        expect(find.text('2 tickets were canceled.'), findsOneWidget);
        // They asked for it, so no alert says the same again.
        expect(find.byType(StatusBanner), findsNothing);
        expect(world.auth.currentUser, isNull);
        expect(world.auth.deletions, 1);
        final waiting = await world.projection(tester, tickets.waiting.queueId);
        expect(waiting.waitingTicketIds, [other.ticketId]);
        final called = await world.projection(tester, tickets.called.queueId);
        expect(called.nowServingNumber, isNull);
        final serving = await world.projection(tester, tickets.serving.queueId);
        expect(serving.activeTicketStatus, ActiveTicketStatus.serving);
        await closeApp(tester);
      },
    );

    testWidgets('without tickets is told so, before and after', (tester) async {
      final world = await DeletionWorld.create();
      await world.pump(tester);
      await openDeletion(tester, world.person);
      expect(find.text(en.deleteAccountNoTickets), findsOneWidget);
      expect(find.text(en.deleteAccountTicketsHeading), findsNothing);

      await submitDeletion(tester);
      await tester.pumpAndSettle();
      expect(find.text('No tickets were canceled.'), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('sees the tickets change while deciding', (tester) async {
      final world = await DeletionWorld.create();
      final ticket = world.backend.joinQueue(
        world.uid,
        deletedPersonName,
        FakeBackend.primaryCode,
      );
      await world.pump(tester);
      await openDeletion(tester, world.person);
      expect(find.text(en.ticketStatusWaiting), findsOneWidget);

      world.backend.callNext(ticket.queueId);
      await tester.pumpAndSettle();
      expect(find.text(en.ticketStatusWaiting), findsNothing);
      expect(find.text(en.ticketStatusCalled), findsOneWidget);

      world.backend.startServing(ticket.queueId);
      await tester.pumpAndSettle();
      expect(find.text(ticket.ticketNumber), findsNothing);
      expect(find.text(en.deleteAccountNoTickets), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('leaves the Queues of the app’s own fakes', (tester) async {
      final clock = FixedClock(testNow);
      final backend = FakeBackend(clock: clock);
      addTearDown(backend.close);
      await pumpDawrApp(tester, clock: clock, backend: backend);
      final auth = ProviderScope.containerOf(tester.element(welcomeScreen))
          .read(authRepositoryProvider);
      await auth.signInWithGoogle();
      await auth.registerUser(
        role: AccountRole.customer,
        displayName: deletedPersonName,
        language: 'en',
      );
      final ticket = backend.joinQueue(
        auth.currentUser!.uid,
        deletedPersonName,
        FakeBackend.primaryCode,
      );
      await tester.pumpAndSettle();
      await openDeletion(tester, Person.customer);
      await submitDeletion(tester);
      await tester.pumpAndSettle();
      expect(find.text('1 ticket was canceled.'), findsOneWidget);
      final queue = await currentOf(
        tester,
        backend.watchPublicQueueProjection(ticket.queueId),
      );
      expect(queue.waitingTicketIds, isEmpty);
      await closeApp(tester);
    });

    testWidgets('disappears from a desk that is watching', (tester) async {
      final staff = await DeletionWorld.create(person: Person.staff);
      final customer = await DeletionWorld.create(
        withGoogle: true,
        alongside: staff,
      );
      for (final (uid, name) in [
        (customer.uid, deletedPersonName),
        ('other', 'Salma'),
      ]) {
        staff.backend.joinQueue(uid, name, FakeBackend.primaryCode);
      }
      await staff.pump(tester);
      expect(find.textContaining(deletedPersonName), findsWidgets);
      expect(find.textContaining('A-001'), findsWidgets);

      await customer.auth.deleteAccount(confirmPhrase: 'DELETE');
      await tester.pumpAndSettle();
      expect(find.textContaining(deletedPersonName), findsNothing);
      expect(find.textContaining('A-001'), findsNothing);
      expect(find.textContaining('Salma'), findsWidgets);
      await closeApp(tester);
    });

    testWidgets('being served stays at a watching desk without a name', (
      tester,
    ) async {
      final staff = await DeletionWorld.create(person: Person.staff);
      final customer = await DeletionWorld.create(
        withGoogle: true,
        alongside: staff,
      );
      final ticket = staff.backend.joinQueue(
        customer.uid,
        deletedPersonName,
        FakeBackend.primaryCode,
      );
      staff.backend
        ..callNext(ticket.queueId)
        ..startServing(ticket.queueId);
      await staff.pump(tester);
      expect(find.textContaining(deletedPersonName), findsWidgets);

      await customer.auth.deleteAccount(confirmPhrase: 'DELETE');
      await tester.pumpAndSettle();
      expect(find.textContaining(deletedPersonName), findsNothing);
      expect(find.textContaining('Deleted User'), findsWidgets);
      expect(find.textContaining(ticket.ticketNumber), findsWidgets);
      await closeApp(tester);
    });
  });

  group('A Service Provider', () {
    testWidgets('on Staff leaves the venue, which carries on', (tester) async {
      final world = await DeletionWorld.create(person: Person.staff);
      await world.pump(tester);
      await openDeletion(tester, world.person);
      const venue = 'Engineering Student Affairs Office';
      expect(find.text(en.deleteAccountStaffEnds(venue)), findsOneWidget);
      expect(find.text(en.deleteAccountVenueContinues(venue)), findsOneWidget);
      expect(find.text(en.deleteAccountServing), findsNothing);
      expect(find.text(en.deleteAccountHistory), findsNothing);

      final admin = CallerIdentity(
        uid: FakeBackend.primaryAdminUid,
        role: CallerRole.serviceProvider,
        displayName: 'Mona',
        lastAuthAt: testNow,
      );
      final team = world.backend.watchOrganizationTeam(
        admin,
        FakeBackend.primaryOrgId,
      );
      expect(
        (await currentOf(tester, team)).staffMembers.map((m) => m.uid).toSet(),
        {FakeBackend.demoStaffUid, world.uid},
      );

      await submitDeletion(tester);
      await tester.pumpAndSettle();
      expect(receiptScreen, findsOneWidget);
      expect(find.textContaining('tickets'), findsNothing);
      expect(find.text(en.accountDeletedHistory), findsNothing);
      expect((await currentOf(tester, team)).staffMembers.map((m) => m.uid), [
        FakeBackend.demoStaffUid,
      ]);
      final queue = await world.projection(tester, FakeBackend.primaryQueueId);
      expect(queue.status, QueueStatus.open);
      await closeApp(tester);
    });

    for (final person in [
      Person.providerWithoutOrg,
      Person.unverifiedProvider,
    ]) {
      testWidgets('(${person.name}) can delete the account', (tester) async {
        final world = await DeletionWorld.create(person: person);
        await world.pump(tester);
        expect(person.home, findsOneWidget);
        await openDeletion(tester, person);
        expect(find.text(en.deleteAccountPermanent), findsOneWidget);
        expect(find.text(en.deleteAccountErasure('24')), findsOneWidget);
        await submitDeletion(tester);
        await tester.pumpAndSettle();
        expect(receiptScreen, findsOneWidget);
        expect(world.auth.currentUser, isNull);
        await closeApp(tester);
      });
    }

    testWidgets('who owns an Organization is told the order instead', (
      tester,
    ) async {
      final world = await DeletionWorld.create(person: Person.admin);
      // Not even an old sign-in matters yet.
      world.clock.time = testNow.add(const Duration(hours: 1));
      await world.pump(tester);
      await openDeletion(tester, world.person);
      expect(
        find.text(
          en.deleteAccountOwnerTitle('Engineering Student Affairs Office'),
        ),
        findsOneWidget,
      );
      final steps = [
        en.deleteAccountOwnerCloseQueues,
        en.deleteAccountOwnerDeleteOrganization,
        en.deleteAccountOwnerReturn,
      ];
      final tops = [
        for (final step in steps) tester.getTopLeft(find.text(step)).dy,
      ];
      expect(tops, [...tops]..sort());
      expect(findField(confirmLabel), findsNothing);
      expect(find.text(en.deleteAccountOwnerDeleteOrgAction), findsOneWidget);

      await tapButton(tester, en.cancelAction);
      expect(find.text(en.settingsAppearance), findsOneWidget);
      expect(world.auth.deletions, 0);
      await closeApp(tester);
    });

    testWidgets('whose Organization can’t be read is still told the order', (
      tester,
    ) async {
      final world = await DeletionWorld.create(
        person: Person.admin,
        orgId: 'org_unknown',
      );
      await world.pump(tester);
      await openDeletion(tester, world.person);
      expect(find.text(en.deleteAccountOwnerTitleUnnamed), findsOneWidget);
      expect(find.text(en.deleteAccountOwnerReturn), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('sees a failed venue read and can retry it', (tester) async {
      final world = await DeletionWorld.create(
        person: Person.staff,
        orgId: 'org_unknown',
      );
      await world.pump(tester);
      await openDeletion(tester, world.person);
      expect(find.text(en.deleteAccountReadFailed), findsOneWidget);
      expect(findField(confirmLabel), findsNothing);
      expect(find.text(en.deleteAccountConfirmAction), findsNothing);

      await tapButton(tester, en.retryAction);
      expect(find.text(en.deleteAccountReadFailed), findsOneWidget);
      await closeApp(tester);
    });
  });

  group('What it changes', () {
    const fromDevice = LiveSnapshot<List<Ticket>>(
      [],
      isFromCache: true,
      serverAttempted: false,
    );

    testWidgets('has to be known first', (tester) async {
      final semantics = tester.ensureSemantics();
      final world = await DeletionWorld.create();
      final repository = world.ticketsAnswering(fromDevice);
      await world.pump(tester, customerRepository: repository);
      await openDeletion(tester, world.person);
      expect(find.text(en.deleteAccountChecking), findsOneWidget);
      expect(announced(tester), [en.deleteAccountChecking]);
      expect(find.text(en.deleteAccountNoTickets), findsNothing);
      expect(findField(confirmLabel), findsNothing);
      expect(isButtonEnabled(tester, en.deleteAccountConfirmAction), isFalse);

      expect(
        await heard(
          tester,
          () async => repository.tickets.set(const LiveSnapshot.server([])),
        ),
        [en.deleteAccountPermanent],
      );
      expect(find.text(en.deleteAccountNoTickets), findsOneWidget);
      await submitDeletion(tester);
      await tester.pumpAndSettle();
      expect(receiptScreen, findsOneWidget);
      semantics.dispose();
      await closeApp(tester);
    });

    testWidgets('can be read again after a failure', (tester) async {
      final world = await DeletionWorld.create();
      final repository = world.ticketsAnswering(const LiveSnapshot.server([]));
      repository.tickets.subscriptionFailure = unavailable;
      await world.pump(tester, customerRepository: repository);
      await openDeletion(tester, world.person);
      expect(find.text(en.deleteAccountReadFailed), findsOneWidget);
      expect(find.text(en.deleteAccountConfirmAction), findsNothing);

      repository.tickets.subscriptionFailure = null;
      await tapButton(tester, en.retryAction);
      expect(find.text(en.deleteAccountReadFailed), findsNothing);
      expect(find.text(en.deleteAccountNoTickets), findsOneWidget);
      await typeConfirmation(tester);
      expect(isButtonEnabled(tester, en.deleteAccountConfirmAction), isTrue);
      await closeApp(tester);
    });
  });

  group('Delete account is offered', () {
    testWidgets('only to a registered account', (tester) async {
      final auth = fakeAuth(signedIn: true);
      await pumpDawrApp(tester, authRepository: auth);
      await tapVisible(tester, find.text(en.settingsTitle));
      expect(find.text(en.signOutAction), findsOneWidget);
      expect(find.text(en.deleteAccountAction), findsNothing);

      await openLink(tester, AppRoutes.deleteAccount);
      expect(deleteScreen, findsNothing);
      expect(roleStep, findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('from a link, which Back leaves for home', (tester) async {
      final world = await DeletionWorld.create();
      await world.pump(tester, initialLocation: AppRoutes.deleteAccount);
      expect(deleteScreen, findsOneWidget);
      await goBack(tester);
      expect(customerHome, findsOneWidget);
      await closeApp(tester);
    });
  });

  group('The confirmation', () {
    testWidgets('takes only the exact word', (tester) async {
      final world = await DeletionWorld.create();
      await world.pump(tester);
      await openDeletion(tester, world.person);
      for (final wrong in ['delete', 'Delete', ' DELETE', 'DELETE ', 'DELET']) {
        await typeConfirmation(tester, wrong);
        expect(
          isButtonEnabled(tester, en.deleteAccountConfirmAction),
          isFalse,
          reason: '"$wrong"',
        );
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
      }
      expect(world.auth.deletions, 0);

      await typeConfirmation(tester);
      expect(isButtonEnabled(tester, en.deleteAccountConfirmAction), isTrue);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(world.auth.deletions, 1);
      expect(receiptScreen, findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('can’t be sent offline, nor by itself once back', (
      tester,
    ) async {
      final connectivity = _connectivity();
      final world = await DeletionWorld.create();
      await world.pump(tester, connectivity: connectivity);
      await openDeletion(tester, world.person);
      await typeConfirmation(tester);
      connectivity.online = false;
      await tester.pumpAndSettle();
      expect(isButtonEnabled(tester, en.deleteAccountConfirmAction), isFalse);
      expect(find.text(en.deleteAccountOffline), findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      connectivity.online = true;
      await tester.pumpAndSettle();
      expect(world.auth.deletions, 0);
      expect(find.text(en.deleteAccountOffline), findsNothing);
      expect(isButtonEnabled(tester, en.deleteAccountConfirmAction), isTrue);
      await closeApp(tester);
    });

    testWidgets('goes back without sending anything', (tester) async {
      final world = await DeletionWorld.create();
      await world.pump(tester);
      await openDeletion(tester, world.person);
      await typeConfirmation(tester);
      await tapButton(tester, en.cancelAction);
      expect(find.text(en.settingsAppearance), findsOneWidget);
      await tapButton(tester, en.deleteAccountAction);
      expect(confirmationText(tester), isEmpty);
      expect(world.auth.deletions, 0);
      await closeApp(tester);
    });

    testWidgets('refused by the server keeps the word for a manual retry', (
      tester,
    ) async {
      final world = await DeletionWorld.create();
      world.auth.deleteErrors.add(_conflict);
      await world.pump(tester);
      await openDeletion(tester, world.person);
      await submitDeletion(tester);
      await tester.pumpAndSettle();
      expect(find.text(en.errorConflictRetry), findsOneWidget);
      expect(world.auth.deletions, 1);
      expect(confirmationText(tester), 'DELETE');

      await tapButton(tester, en.deleteAccountConfirmAction);
      expect(world.auth.deletions, 2);
      expect(receiptScreen, findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('refused for an Organization explains the order', (
      tester,
    ) async {
      final world = await DeletionWorld.create(
        person: Person.providerWithoutOrg,
      );
      // Created on another device, before this one has heard of it.
      world.auth.deleteErrors.add(
        const ApiFailure(errorCode: 'org_must_be_deleted'),
      );
      await world.pump(tester);
      await openDeletion(tester, world.person);
      await submitDeletion(tester);
      await tester.pumpAndSettle();
      expect(find.text(en.deleteAccountOwnerTitleUnnamed), findsOneWidget);
      expect(findField(confirmLabel), findsNothing);
      expect(
        find.byKey(const Key('delete_account_owner_delete_org')),
        findsNothing,
      );

      // Once the live profile catches up to Admin, reopening Delete account
      // shows the button and opens Organization deletion (AIR-151-003).
      world.auth.inner.updateMembership(
        world.uid,
        orgId: FakeBackend.primaryOrgId,
        memberRole: MemberRole.admin,
        assignedQueueIds: const [],
      );
      await tester.pumpAndSettle();
      await openDeletion(tester, Person.admin);
      expect(
        find.byKey(const Key('delete_account_owner_delete_org')),
        findsOneWidget,
      );
      await tapButton(tester, en.deleteAccountOwnerDeleteOrgAction);
      expect(
        find.byKey(const Key('delete_organization_screen')),
        findsOneWidget,
      );
      await closeApp(tester);
    });
  });

  group('A sign-in', () {
    for (final (seconds, isRecent) in [(300, true), (301, false)]) {
      testWidgets('$seconds seconds old when it opens is '
          '${isRecent ? 'recent' : 'too old'}', (tester) async {
        final world = await DeletionWorld.create();
        world.clock.time = testNow.add(Duration(seconds: seconds));
        await world.pump(tester);
        await openDeletion(tester, world.person);
        expect(
          findField(confirmLabel),
          isRecent ? findsOneWidget : findsNothing,
        );
        expect(
          find.text(en.deleteAccountSignInTitle),
          isRecent ? findsNothing : findsOneWidget,
        );
        await closeApp(tester);
      });

      testWidgets('$seconds seconds old when it is submitted is '
          '${isRecent ? 'recent' : 'too old'}', (tester) async {
        final world = await DeletionWorld.create();
        await world.pump(tester);
        await openDeletion(tester, world.person);
        // The device slept, so no timer ran.
        world.clock.time = testNow.add(Duration(seconds: seconds));
        await submitDeletion(tester);
        await tester.pumpAndSettle();
        expect(world.auth.deletions, isRecent ? 1 : 0);
        expect(
          isRecent ? receiptScreen : find.text(en.deleteAccountSignInTitle),
          findsOneWidget,
        );
        await closeApp(tester);
      });
    }

    testWidgets('that runs out on screen clears the word and asks again', (
      tester,
    ) async {
      final world = await DeletionWorld.create();
      await world.pump(tester);
      await openDeletion(tester, world.person);
      await typeConfirmation(tester);

      world.clock.time = testNow.add(const Duration(seconds: 300));
      await tester.pump(const Duration(seconds: 300));
      expect(findField(confirmLabel), findsOneWidget);
      expect(confirmationText(tester), 'DELETE');

      world.clock.time = testNow.add(const Duration(seconds: 301));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text(en.deleteAccountSignInTitle), findsOneWidget);

      await _reauthenticate(tester);
      expect(confirmationText(tester), isEmpty);
      await closeApp(tester);
    });

    testWidgets('that ran out in the background asks again on return', (
      tester,
    ) async {
      final world = await DeletionWorld.create();
      await world.pump(tester);
      await openDeletion(tester, world.person);
      await typeConfirmation(tester);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      world.clock.time = testNow.add(const Duration(hours: 1));
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(find.text(en.deleteAccountSignInTitle), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('with a password is renewed with that password', (
      tester,
    ) async {
      final world = await _staleWorld();
      await world.pump(tester);
      await openDeletion(tester, world.person);
      expect(find.byType(GoogleSignInButton), findsNothing);

      await tapButton(tester, en.deleteAccountSignInAction);
      expect(find.text(en.passwordError), findsOneWidget);
      expect(world.auth.passwordReauths, 0);

      await enterInField(tester, en.passwordLabel, 'wrong password');
      await tapButton(tester, en.deleteAccountSignInAction);
      expect(find.text(en.deleteAccountWrongPassword), findsOneWidget);
      expect(find.text(en.errorUnauthenticated), findsNothing);
      expect(world.auth.currentUser, isNotNull);

      await _reauthenticate(tester);
      expect(world.auth.googleReauths, 0);
      expect(find.text(en.deleteAccountSignInDone(word)), findsOneWidget);
      expect(confirmationText(tester), isEmpty);

      // The window starts over.
      world.clock.time = world.clock.time.add(const Duration(seconds: 300));
      await submitDeletion(tester);
      await tester.pumpAndSettle();
      expect(receiptScreen, findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('with Google is renewed with Google', (tester) async {
      final world = await _staleWorld(withGoogle: true);
      world.auth.reauthErrors.add(StateError('closed'));
      await world.pump(tester);
      await openDeletion(tester, world.person);
      expect(find.text(en.passwordLabel), findsNothing);
      final google = find.byType(GoogleSignInButton);

      await tapVisible(tester, google);
      final failed = en.deleteAccountGoogleFailed(
        const PaperPassFormat('en').identifier('Google'),
      );
      expect(find.text(failed), findsOneWidget);
      expect(deleteScreen, findsOneWidget);

      await tapVisible(tester, google);
      expect(world.auth.googleReauths, 2);
      expect(world.auth.passwordReauths, 0);
      expect(find.text(failed), findsNothing);
      await submitDeletion(tester);
      await tester.pumpAndSettle();
      expect(receiptScreen, findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('being renewed locks the step and is sent once', (
      tester,
    ) async {
      final world = await _staleWorld();
      final gate = world.auth.reauthGate = Completer<void>();
      await world.pump(tester);
      await openDeletion(tester, world.person);
      await enterInField(tester, en.passwordLabel, testPassword);
      final button = buttonLabeled(en.deleteAccountSignInAction);
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(world.auth.passwordReauths, 1);
      expect(find.text(en.signInPending), findsWidgets);
      expect(isButtonEnabled(tester, en.cancelAction), isFalse);
      expect(
        tester.widget<TextField>(findField(en.passwordLabel)).enabled,
        isFalse,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(deleteScreen, findsOneWidget);

      gate.complete();
      await tester.pumpAndSettle();
      expect(findField(confirmLabel), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('can’t be renewed offline', (tester) async {
      final connectivity = _connectivity();
      final world = await _staleWorld();
      await world.pump(tester, connectivity: connectivity);
      await openDeletion(tester, world.person);
      await enterInField(tester, en.passwordLabel, testPassword);
      connectivity.online = false;
      await tester.pumpAndSettle();
      expect(isButtonEnabled(tester, en.deleteAccountSignInAction), isFalse);
      expect(find.text(en.signInOffline), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('the server finds too old is renewed, whatever the device '
        'thinks', (tester) async {
      final world = await DeletionWorld.create();
      world.auth
        ..deleteErrors.add(_reauthRequired)
        ..reauthErrors.add(unavailable);
      await world.pump(tester);
      await openDeletion(tester, world.person);
      await submitDeletion(tester);
      await tester.pumpAndSettle();
      expect(find.text(en.deleteAccountSignInTitle), findsOneWidget);

      await enterInField(tester, en.passwordLabel, testPassword);
      await tapButton(tester, en.deleteAccountSignInAction);
      expect(find.text(en.errorServiceUnavailable), findsOneWidget);
      expect(findField(confirmLabel), findsNothing);

      await _reauthenticate(tester);
      expect(confirmationText(tester), isEmpty);
      expect(world.auth.deletions, 1);
      await submitDeletion(tester);
      await tester.pumpAndSettle();
      expect(world.auth.deletions, 2);
      expect(receiptScreen, findsOneWidget);
      await closeApp(tester);
    });
  });

  group('An old sign-in', () {
    const fromDevice = LiveSnapshot<List<Ticket>>(
      [],
      isFromCache: true,
      serverAttempted: false,
    );

    /// The failed read comes first, because nobody can sign in until it is over.
    Future<void> expectRetryBeforeSignIn(
      WidgetTester tester, {
      required void Function() recover,
    }) async {
      expect(find.text(en.deleteAccountReadFailed), findsOneWidget);
      expect(find.text(en.deleteAccountSignInTitle), findsNothing);
      recover();
      await tapButton(tester, en.retryAction);
      expect(find.text(en.deleteAccountReadFailed), findsNothing);
      expect(find.text(en.deleteAccountSignInTitle), findsOneWidget);
      expect(isButtonEnabled(tester, en.deleteAccountSignInAction), isTrue);
      await _reauthenticate(tester);
    }

    testWidgets('waits for a Customer’s failed tickets', (tester) async {
      final world = await _staleWorld();
      final repository = world.ticketsAnswering(const LiveSnapshot.server([]));
      repository.tickets.subscriptionFailure = unavailable;
      await world.pump(tester, customerRepository: repository);
      await openDeletion(tester, world.person);
      await expectRetryBeforeSignIn(
        tester,
        recover: () => repository.tickets.subscriptionFailure = null,
      );
      await closeApp(tester);
    });

    for (final failure in [_refused, unavailable]) {
      testWidgets('waits for a Staff member’s venue after '
          '${failure.errorCode}', (tester) async {
        final world = await _staleWorld(person: Person.staff);
        final venue = VenueReads()..failure = failure;
        await world.pump(tester, venue: venue);
        await openDeletion(tester, world.person);
        await expectRetryBeforeSignIn(
          tester,
          recover: () => venue.failure = null,
        );
        await closeApp(tester);
      });
    }

    testWidgets('waits for a read that is still under way', (tester) async {
      final semantics = tester.ensureSemantics();
      final world = await _staleWorld();
      final repository = world.ticketsAnswering(fromDevice);
      await world.pump(tester, customerRepository: repository);
      await openDeletion(tester, world.person);
      expect(find.text(en.deleteAccountChecking), findsOneWidget);
      expect(find.text(en.deleteAccountSignInTitle), findsNothing);
      expect(
        await heard(
          tester,
          () async => repository.tickets.set(const LiveSnapshot.server([])),
        ),
        [en.deleteAccountSignInBody('5 minutes')],
      );
      expect(isButtonEnabled(tester, en.deleteAccountSignInAction), isTrue);
      semantics.dispose();
      await closeApp(tester);
    });

    // New credentials replace the session, which starts the venue read over.
    for (final person in [Person.customer, Person.staff]) {
      for (final withGoogle in [false, true]) {
        testWidgets('of ${person.name} renewed with '
            '${withGoogle ? 'Google' : 'a password'} leads straight to the '
            'form', (tester) async {
          final semantics = tester.ensureSemantics();
          final world = await _staleWorld(
            person: person,
            withGoogle: withGoogle,
          );
          final venue = VenueReads();
          await world.pump(tester, venue: venue);
          await openDeletion(tester, world.person);
          if (!withGoogle) {
            await enterInField(tester, en.passwordLabel, testPassword);
          }
          final button = withGoogle
              ? find.byType(GoogleSignInButton)
              : buttonLabeled(en.deleteAccountSignInAction);
          await tester.ensureVisible(button);
          await tester.pumpAndSettle();
          final reread = venue.gate = Completer<void>();
          final reauth = world.auth.reauthGate = Completer<void>();
          await tester.tap(button);
          await tester.pumpAndSettle();
          expect(await heard(tester, () async => reauth.complete()), [
            en.deleteAccountSignInDone(word),
          ]);
          expect(findField(confirmLabel), findsOneWidget);
          expect(await heard(tester, () async => reread.complete()), isEmpty);
          await submitDeletion(tester);
          await tester.pumpAndSettle();
          expect(receiptScreen, findsOneWidget);
          semantics.dispose();
          await closeApp(tester);
        });
      }
    }

    String typedPassword(WidgetTester tester) =>
        tester.widget<TextField>(findField(en.passwordLabel)).controller!.text;

    testWidgets('keeps the typed password while the venue is read again', (
      tester,
    ) async {
      final world = await _staleWorld(person: Person.staff);
      final venue = VenueReads();
      await world.pump(tester, venue: venue);
      await openDeletion(tester, world.person);
      await enterInField(tester, en.passwordLabel, testPassword);
      final reread = venue.gate = Completer<void>();
      world.auth.inner.updateMembership(
        world.uid,
        orgId: FakeBackend.primaryOrgId,
        memberRole: MemberRole.staff,
      );
      await tester.pumpAndSettle();
      expect(typedPassword(tester), testPassword);
      reread.complete();
      await tester.pumpAndSettle();
      expect(typedPassword(tester), testPassword);
      await tapButton(tester, en.deleteAccountSignInAction);
      expect(findField(confirmLabel), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('keeps the typed password through a lost connection', (
      tester,
    ) async {
      final connectivity = _connectivity();
      final world = await _staleWorld();
      final repository = world.ticketsAnswering(const LiveSnapshot.server([]));
      await world.pump(
        tester,
        connectivity: connectivity,
        customerRepository: repository,
      );
      await openDeletion(tester, world.person);
      await enterInField(tester, en.passwordLabel, testPassword);
      connectivity.online = false;
      await tester.pumpAndSettle();
      expect(typedPassword(tester), testPassword);
      // The device's copy comes first again.
      repository.tickets.set(fromDevice);
      connectivity.online = true;
      await tester.pumpAndSettle();
      expect(typedPassword(tester), testPassword);
      repository.tickets.set(const LiveSnapshot.server([]));
      await tester.pumpAndSettle();
      await tapButton(tester, en.deleteAccountSignInAction);
      expect(findField(confirmLabel), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('renewed while the read fails is not asked for again', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final world = await _staleWorld(person: Person.staff);
      final venue = VenueReads();
      await world.pump(tester, venue: venue);
      await openDeletion(tester, world.person);
      await enterInField(tester, en.passwordLabel, testPassword);
      final reauth = world.auth.reauthGate = Completer<void>();
      await tester.ensureVisible(buttonLabeled(en.deleteAccountSignInAction));
      await tester.pumpAndSettle();
      await tester.tap(buttonLabeled(en.deleteAccountSignInAction));
      venue.failure = _refused;
      world.auth.inner.updateMembership(
        world.uid,
        orgId: FakeBackend.primaryOrgId,
        memberRole: MemberRole.staff,
      );
      await tester.pumpAndSettle();
      expect(find.text(en.deleteAccountReadFailed), findsOneWidget);
      reauth.complete();
      await tester.pumpAndSettle();
      expect(find.text(en.deleteAccountReadFailed), findsOneWidget);

      venue.failure = null;
      final retry = buttonLabeled(en.retryAction);
      expect(await heard(tester, () => tester.tap(retry)), [
        en.deleteAccountSignInDone(word),
      ]);
      expect(findField(confirmLabel), findsOneWidget);
      semantics.dispose();
      await closeApp(tester);
    });
  });

  group('A pending deletion', () {
    testWidgets('is sent once and can’t be left', (tester) async {
      final world = await DeletionWorld.create();
      final gate = world.auth.deleteGate = Completer<void>();
      await world.pump(tester);
      await openDeletion(tester, world.person);
      await typeConfirmation(tester);
      final button = buttonLabeled(en.deleteAccountConfirmAction);
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(world.auth.deletions, 1);
      await _expectLocked(tester, en.deleteAccountPending);
      for (final gone in [
        en.cancelAction,
        en.settingsTitle,
        en.deleteAccountConfirmAction,
      ]) {
        expect(find.text(gone), findsNothing, reason: gone);
      }

      gate.complete();
      await tester.pumpAndSettle();
      expect(receiptScreen, findsOneWidget);
      expect(world.auth.deletions, 1);
      await closeApp(tester);
    });

    for (final person in [
      Person.customer,
      Person.staff,
      Person.providerWithoutOrg,
    ]) {
      testWidgets('of ${person.name} shows nothing else between the server’s '
          'work and the receipt', (tester) async {
        final world = await DeletionWorld.create(person: person);
        final reply = world.auth.deleteReplyGate = Completer<void>();
        await world.pump(tester);
        await openDeletion(tester, person);
        await submitDeletion(tester);
        await _expectOnly(tester, [deleteScreen]);
        expect(world.auth.currentUser, isNull);
        expect(find.text(en.deleteAccountPending), findsOneWidget);

        reply.complete();
        await _expectOnly(tester, [deleteScreen, receiptScreen]);
        expect(receiptScreen, findsOneWidget);
        expect(deleteScreen, findsNothing);
        await closeApp(tester);
      });
    }
  });

  group('Following a link during a deletion', () {
    for (final (code, answer) in [
      ('reauth_required', en.deleteAccountSignInTitle),
      ('org_must_be_deleted', en.deleteAccountOwnerTitleUnnamed),
      ('conflict_retry', en.errorConflictRetry),
    ]) {
      testWidgets('keeps the answer $code', (tester) async {
        final world = await DeletionWorld.create();
        final gate = world.auth.deleteGate = Completer<void>();
        world.auth.deleteErrors.add(ApiFailure(errorCode: code));
        await world.pump(tester);
        await openDeletion(tester, world.person);
        await submitDeletion(tester);
        await openLink(tester, AppRoutes.customerHome);
        gate.complete();
        await tester.pumpAndSettle();
        expect(deleteScreen, findsOneWidget);
        expect(find.text(answer), findsOneWidget);
        expect(world.auth.deletions, 1);
        await closeApp(tester);
      });
    }

    testWidgets('keeps the news that the account still exists', (tester) async {
      final world = await DeletionWorld.create();
      final gate = world.auth.refreshGate = Completer<void>();
      world.auth.deleteErrors.add(unavailable);
      await world.pump(tester);
      await openDeletion(tester, world.person);
      await submitDeletion(tester);
      await tester.pumpAndSettle();
      await tester.tap(buttonLabeled(en.deleteAccountCheckAction));
      await openLink(tester, AppRoutes.customerHome);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text(en.deleteAccountStillExists), findsOneWidget);
      expect(confirmationText(tester), isEmpty);
      expect(world.auth.deletions, 1);
      await closeApp(tester);
    });
  });

  testWidgets('An answer is not repeated when the screen is opened again', (
    tester,
  ) async {
    final world = await DeletionWorld.create();
    world.auth.deleteErrors.addAll([_reauthRequired, _conflict]);
    await world.pump(tester);
    await openDeletion(tester, world.person);
    await submitDeletion(tester);
    await tester.pumpAndSettle();
    expect(find.text(en.deleteAccountSignInTitle), findsOneWidget);

    await tapButton(tester, en.cancelAction);
    await tapButton(tester, en.deleteAccountAction);
    expect(find.text(en.deleteAccountSignInTitle), findsNothing);
    await submitDeletion(tester);
    await tester.pumpAndSettle();
    expect(find.text(en.errorConflictRetry), findsOneWidget);

    await tapButton(tester, en.cancelAction);
    await tapButton(tester, en.deleteAccountAction);
    expect(find.text(en.errorConflictRetry), findsNothing);
    expect(findField(confirmLabel), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('A late reply is nothing to whoever signed in meanwhile', (
    tester,
  ) async {
    final world = await DeletionWorld.create(withGoogle: true);
    final reply = world.auth.deleteReplyGate = Completer<void>();
    await world.pump(tester);
    await openDeletion(tester, world.person);
    await submitDeletion(tester);
    await tester.pumpAndSettle();
    await world.auth.signInWithGoogle();
    await tester.pumpAndSettle();
    expect(world.auth.currentUser?.uid, isNot(world.uid));
    expect(roleStep, findsOneWidget);

    reply.complete();
    await tester.pumpAndSettle();
    expect(roleStep, findsOneWidget);
    expect(receiptScreen, findsNothing);
    await closeApp(tester);
  });

  group('An unconfirmed deletion', () {
    testWidgets('that went through ends in a receipt without a count', (
      tester,
    ) async {
      final world = await DeletionWorld.create();
      world.takeTickets();
      world.auth.lostDeleteResponses.add(unavailable);
      await world.pump(tester);
      await openDeletion(tester, world.person);
      await submitDeletion(tester);
      await tester.pumpAndSettle();
      expect(find.text(en.deleteAccountUnknownTitle), findsOneWidget);
      await _expectLocked(tester, en.deleteAccountUnknownBody);

      await tapButton(tester, en.deleteAccountCheckAction);
      expect(receiptScreen, findsOneWidget);
      expect(find.text(en.accountDeletedTicketsUnknown), findsOneWidget);
      expect(find.textContaining('canceled.'), findsOneWidget);
      expect(world.auth.deletions, 1);
      await closeApp(tester);
    });

    testWidgets('that did nothing goes back to an empty form', (tester) async {
      final world = await DeletionWorld.create();
      world.auth.deleteErrors.add(unavailable);
      await world.pump(tester);
      await openDeletion(tester, world.person);
      await submitDeletion(tester);
      await tester.pumpAndSettle();
      await tapButton(tester, en.deleteAccountCheckAction);

      expect(find.text(en.deleteAccountStillExists), findsOneWidget);
      expect(confirmationText(tester), isEmpty);
      expect(world.auth.deletions, 1);

      await submitDeletion(tester);
      await tester.pumpAndSettle();
      expect(world.auth.deletions, 2);
      expect(receiptScreen, findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('that did nothing says so even if the sign-in ran out '
        'meanwhile', (tester) async {
      final world = await DeletionWorld.create();
      world.auth.deleteErrors.add(unavailable);
      await world.pump(tester);
      await openDeletion(tester, world.person);
      await submitDeletion(tester);
      await tester.pumpAndSettle();
      world.clock.time = testNow.add(const Duration(minutes: 10));
      await tapButton(tester, en.deleteAccountCheckAction);
      expect(find.text(en.deleteAccountStillExists), findsOneWidget);
      expect(find.text(en.deleteAccountSignInTitle), findsOneWidget);
      await tapButton(tester, en.cancelAction);
      expect(find.text(en.settingsAppearance), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('that left the sign-in behind can be checked again', (
      tester,
    ) async {
      final world = await _unfinished(tester);
      expect(find.text(en.deleteAccountUnfinished), findsOneWidget);
      await _expectLocked(tester, en.deleteAccountUnfinished);

      world.auth.refreshErrors.add(_signedOut);
      await tapButton(tester, en.deleteAccountCheckAction);
      expect(receiptScreen, findsOneWidget);
      expect(world.auth.currentUser, isNull);
      expect(world.auth.deletions, 1);
      await closeApp(tester);
    });

    testWidgets('that left the sign-in behind can be signed out of', (
      tester,
    ) async {
      final world = await _unfinished(tester);
      world.auth.signOutErrors.add(unavailable);
      await tapButton(tester, en.signOutAction);
      expect(find.text(en.deleteAccountUnfinished), findsOneWidget);
      expect(find.text(en.errorServiceUnavailable), findsOneWidget);

      await tapButton(tester, en.signOutAction);
      expect(welcomeScreen, findsOneWidget);
      expect(world.auth.currentUser, isNull);
      await openLink(tester, AppRoutes.accountDeleted);
      expect(welcomeScreen, findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('is not settled by a check that fails', (tester) async {
      final world = await DeletionWorld.create();
      world.auth
        ..lostDeleteResponses.add(unavailable)
        ..refreshErrors.add(unavailable);
      await world.pump(tester);
      await openDeletion(tester, world.person);
      await submitDeletion(tester);
      await tester.pumpAndSettle();
      await tapButton(tester, en.deleteAccountCheckAction);
      expect(find.text(en.deleteAccountCheckFailed), findsOneWidget);
      await _expectLocked(tester, en.deleteAccountUnknownBody);

      await tapButton(tester, en.deleteAccountCheckAction);
      expect(receiptScreen, findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('is not settled by a sign-in that ended', (tester) async {
      final world = await DeletionWorld.create();
      world.auth
        ..deleteErrors.add(unavailable)
        ..refreshErrors.add(_reauthRequired);
      await world.pump(tester);
      await openDeletion(tester, world.person);
      await submitDeletion(tester);
      await tester.pumpAndSettle();
      expect(find.text(en.signOutAction), findsNothing);
      await tapButton(tester, en.deleteAccountCheckAction);
      expect(find.text(en.deleteAccountCheckFailed), findsOneWidget);
      expect(receiptScreen, findsNothing);
      await _expectLocked(tester, en.deleteAccountUnknownBody);

      await tapButton(tester, en.signOutAction);
      expect(welcomeScreen, findsOneWidget);
      expect(world.auth.currentUser, isNull);
      expect(world.auth.deletions, 1);
      await openLink(tester, AppRoutes.accountDeleted);
      expect(welcomeScreen, findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('is not settled by a profile read without a sign-in', (
      tester,
    ) async {
      final world = await DeletionWorld.create();
      world.auth.deleteErrors.add(unavailable);
      await world.pump(tester);
      await openDeletion(tester, world.person);
      await submitDeletion(tester);
      await tester.pumpAndSettle();
      world.auth.profileErrors.add(_signedOut);
      await tapButton(tester, en.deleteAccountCheckAction);
      expect(find.text(en.deleteAccountCheckFailed), findsOneWidget);
      expect(world.auth.currentUser, isNotNull);
      await closeApp(tester);
    });

    testWidgets('is not settled by the device’s own copy of the account', (
      tester,
    ) async {
      final world = await DeletionWorld.create();
      world.auth.deleteErrors.add(unavailable);
      await world.pump(tester);
      await openDeletion(tester, world.person);
      await submitDeletion(tester);
      await tester.pumpAndSettle();
      world.auth
        ..profileFromCache = true
        ..profileServerAttempted = true;
      await tapButton(tester, en.deleteAccountCheckAction);
      expect(find.text(en.deleteAccountCheckFailed), findsOneWidget);
      expect(find.text(en.deleteAccountStillExists), findsNothing);
      await closeApp(tester);
    });

    testWidgets('waits offline, and reconnecting sends nothing', (
      tester,
    ) async {
      final connectivity = _connectivity();
      final world = await DeletionWorld.create();
      final gate = world.auth.deleteGate = Completer<void>();
      world.auth.deleteErrors.add(unavailable);
      await world.pump(tester, connectivity: connectivity);
      await openDeletion(tester, world.person);
      await submitDeletion(tester);
      connectivity.online = false;
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text(en.deleteAccountCheckOffline), findsOneWidget);
      expect(isButtonEnabled(tester, en.deleteAccountCheckAction), isFalse);

      connectivity.online = true;
      await tester.pumpAndSettle();
      expect(find.text(en.deleteAccountCheckOffline), findsNothing);
      expect(world.auth.deletions, 1);
      expect(world.auth.refreshes, 0);

      // A check cut off by the connection ends, too.
      world.auth.refreshGate = Completer<void>();
      final check = buttonLabeled(en.deleteAccountCheckAction);
      await tester.tap(check);
      await tester.pump();
      expect(find.text(en.deleteAccountCheckPending), findsWidgets);
      connectivity.online = false;
      await tester.pumpAndSettle();
      expect(find.text(en.deleteAccountCheckFailed), findsOneWidget);
      expect(world.auth.deletions, 1);
      await closeApp(tester);
    });

    testWidgets('of a Staff member can be checked although the desk is closed '
        'to them', (tester) async {
      final world = await DeletionWorld.create(person: Person.staff);
      world.auth.lostDeleteResponses.add(unavailable);
      await world.pump(tester);
      await openDeletion(tester, world.person);
      await submitDeletion(tester);
      await tester.pumpAndSettle();
      expect(isButtonEnabled(tester, en.deleteAccountCheckAction), isTrue);
      await tapButton(tester, en.deleteAccountCheckAction);
      expect(receiptScreen, findsOneWidget);
      expect(find.text(en.accountDeletedTicketsUnknown), findsNothing);
      await closeApp(tester);
    });
  });

  group('Signing out of an unconfirmed deletion', () {
    testWidgets('can’t be mistaken for a deleted account', (tester) async {
      final semantics = tester.ensureSemantics();
      final world = await _unfinished(tester);
      final deletion = _deletionOf(tester);
      final held = _heldSession(tester);
      final gate = world.auth.signOutGate = Completer<void>();
      final refreshes = world.auth.refreshes;
      final signOut = buttonLabeled(en.signOutAction);
      final top = tester.getTopLeft(signOut);
      expect(await heard(tester, () => tester.tap(signOut)), isEmpty);
      expect(isButtonEnabled(tester, en.deleteAccountCheckAction), isFalse);
      expect(isButtonEnabled(tester, en.signOutAction), isFalse);
      expect(tester.getTopLeft(signOut), top);
      expect(find.text(en.deleteAccountUnfinished), findsOneWidget);
      expect(_heldSession(tester), same(held));

      unawaited(deletion.checkStatus());
      unawaited(deletion.signOut());
      await tester.pumpAndSettle();
      expect(world.auth.refreshes, refreshes);
      expect(world.auth.signOuts, 1);
      expect(find.text(en.deleteAccountUnfinished), findsOneWidget);
      expect(_heldSession(tester), same(held));

      gate.complete();
      await _expectOnly(tester, [deleteScreen, welcomeScreen]);
      expect(welcomeScreen, findsOneWidget);
      semantics.dispose();
      await closeApp(tester);
    });

    testWidgets('says so when it fails and can be tried again', (tester) async {
      final world = await _unfinished(tester);
      final held = _heldSession(tester);
      final gate = world.auth.signOutGate = Completer<void>();
      world.auth.signOutErrors.add(unavailable);
      await tester.ensureVisible(buttonLabeled(en.signOutAction));
      await tester.pumpAndSettle();
      await tester.tap(buttonLabeled(en.signOutAction));
      await tester.pumpAndSettle();
      unawaited(_deletionOf(tester).checkStatus());
      await tester.pumpAndSettle();
      expect(isButtonEnabled(tester, en.deleteAccountCheckAction), isFalse);

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text(en.errorServiceUnavailable), findsOneWidget);
      expect(find.text(en.deleteAccountUnfinished), findsOneWidget);
      expect(isButtonEnabled(tester, en.deleteAccountCheckAction), isTrue);
      expect(isButtonEnabled(tester, en.signOutAction), isTrue);
      expect(_heldSession(tester), same(held));
      await closeApp(tester);
    });

    testWidgets('that fails late is nothing to whoever signed in meanwhile', (
      tester,
    ) async {
      final world = await _unfinished(tester);
      final gate = world.auth.signOutGate = Completer<void>();
      world.auth.signOutErrors.add(unavailable);
      await tester.ensureVisible(buttonLabeled(en.signOutAction));
      await tester.pumpAndSettle();
      await tester.tap(buttonLabeled(en.signOutAction));
      await tester.pumpAndSettle();
      await world.auth.signInWithGoogle();
      await tester.pumpAndSettle();
      expect(roleStep, findsOneWidget);

      gate.complete();
      await tester.pumpAndSettle();
      expect(roleStep, findsOneWidget);
      expect(_heldSession(tester), isNull);
      await closeApp(tester);
    });
  });

  group('An abandoned check', () {
    /// Taps the button at an unconfirmed deletion that did nothing.
    Future<(DeletionWorld, SwitchableConnectivity)> startCheck(
      WidgetTester tester,
      void Function(FlakyAuthRepository auth) hold,
    ) async {
      final connectivity = _connectivity();
      final world = await DeletionWorld.create();
      world.auth.deleteErrors.add(unavailable);
      await world.pump(tester, connectivity: connectivity);
      await openDeletion(tester, world.person);
      await submitDeletion(tester);
      await tester.pumpAndSettle();
      hold(world.auth);
      await tapButton(tester, en.deleteAccountCheckAction);
      expect(find.text(en.deleteAccountCheckPending), findsWidgets);
      return (world, connectivity);
    }

    for (final dropsFirst in [true, false]) {
      testWidgets('signs nobody else out, '
          '${dropsFirst ? 'offline' : 'nor while online'}', (tester) async {
        final gate = Completer<void>();
        final (world, connectivity) = await startCheck(
          tester,
          (auth) => auth
            ..refreshGate = gate
            ..refreshErrors.add(_signedOut),
        );
        if (dropsFirst) {
          connectivity.online = false;
          await tester.pumpAndSettle();
          expect(find.text(en.deleteAccountCheckFailed), findsOneWidget);
        }
        await world.auth.signInWithGoogle();
        await tester.pumpAndSettle();
        final other = world.auth.currentUser!.uid;
        expect(other, isNot(world.uid));

        gate.complete();
        await tester.pumpAndSettle();
        expect(world.auth.currentUser?.uid, other);
        expect(world.auth.signOuts, 0);
        expect(receiptScreen, findsNothing);
        await closeApp(tester);
      });
    }

    testWidgets('starts no profile read after a late refresh', (tester) async {
      final gate = Completer<void>();
      final (world, connectivity) = await startCheck(
        tester,
        (auth) => auth.refreshGate = gate,
      );
      connectivity.online = false;
      await tester.pumpAndSettle();
      final reads = world.auth.profileReads;

      gate.complete();
      await tester.pumpAndSettle();
      expect(world.auth.profileReads, reads);
      expect(find.text(en.deleteAccountCheckFailed), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('lets go of the profile it waits for', (tester) async {
      final gate = Completer<void>();
      final (world, connectivity) = await startCheck(
        tester,
        (auth) => auth.profileGate = gate,
      );
      expect(world.auth.openProfileReads, 2);
      connectivity.online = false;
      await tester.pumpAndSettle();
      expect(world.auth.openProfileReads, 1, reason: 'only the app’s own');
      expect(find.text(en.deleteAccountCheckFailed), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text(en.deleteAccountCheckFailed), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('lets go of the profile once someone else signs in', (
      tester,
    ) async {
      final gate = Completer<void>();
      final (world, _) = await startCheck(
        tester,
        (auth) => auth.profileGate = gate,
      );
      await world.auth.signInWithGoogle();
      await tester.pumpAndSettle();
      expect(world.auth.openProfileReads, 1, reason: 'only the app’s own');
      gate.complete();
      await tester.pumpAndSettle();
      expect(roleStep, findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('has no say in the one after it', (tester) async {
      final first = Completer<void>();
      final (world, connectivity) = await startCheck(
        tester,
        (auth) => auth
          ..refreshGate = first
          ..refreshErrors.add(_signedOut),
      );
      connectivity.online = false;
      await tester.pumpAndSettle();
      connectivity.online = true;
      await tester.pumpAndSettle();
      final second = world.auth.refreshGate = Completer<void>();
      await tapButton(tester, en.deleteAccountCheckAction);
      expect(world.auth.refreshes, 2);

      first.complete();
      await tester.pumpAndSettle();
      expect(find.text(en.deleteAccountCheckPending), findsWidgets);
      expect(world.auth.signOuts, 0);
      second.complete();
      await tester.pumpAndSettle();
      expect(find.text(en.deleteAccountStillExists), findsOneWidget);
      await closeApp(tester);
    });
  });

  group('The receipt', () {
    testWidgets('survives a language change and Privacy', (tester) async {
      final world = await _deleted(tester);
      await tapVisible(tester, find.text(en.languageArabic));
      expect(receiptScreen, findsOneWidget);
      expect(find.text(ar.accountDeletedTitle), findsOneWidget);
      expect(find.text(ar.accountDeletedTickets(2, '٢')), findsOneWidget);

      await tapButton(tester, ar.privacyTitle);
      expect(find.byKey(const Key('dawr_privacy')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text(ar.accountDeletedTitle), findsOneWidget);
      expect(world.auth.deletions, 1);
      await closeApp(tester);
    });

    testWidgets('ends at Sign in, where the old account is unknown', (
      tester,
    ) async {
      final world = await _deleted(tester);
      await tapButton(tester, en.signInAction);
      expect(signInScreen, findsOneWidget);
      await enterInField(tester, en.emailLabel, testEmail);
      await enterInField(tester, en.passwordLabel, testPassword);
      await tapButton(tester, en.signInAction);
      expect(find.text(en.signInFailed), findsOneWidget);
      expect(world.auth.currentUser, isNull);

      await goBack(tester);
      expect(welcomeScreen, findsOneWidget);
      expect(receiptScreen, findsNothing);
      await openLink(tester, AppRoutes.accountDeleted);
      expect(receiptScreen, findsNothing);
      expect(welcomeScreen, findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('ends at Welcome with system Back', (tester) async {
      await _deleted(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(welcomeScreen, findsOneWidget);
      await openLink(tester, AppRoutes.accountDeleted);
      expect(receiptScreen, findsNothing);
      expect(welcomeScreen, findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('ends when someone signs in', (tester) async {
      final world = await _deleted(tester, withGoogle: true);
      await tapButton(tester, en.privacyTitle);
      await world.auth.signInWithGoogle();
      await tester.pumpAndSettle();
      // The same Google account is a stranger now.
      expect(roleStep, findsOneWidget);
      await world.auth.signOut();
      await tester.pumpAndSettle();
      await openLink(tester, AppRoutes.accountDeleted);
      expect(receiptScreen, findsNothing);
      expect(welcomeScreen, findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('is not there after a restart', (tester) async {
      await pumpDawrApp(tester, initialLocation: AppRoutes.accountDeleted);
      expect(receiptScreen, findsNothing);
      expect(welcomeScreen, findsOneWidget);
    });
  });

  testWidgets(
    'Alerts denied since sign-in, deleting still ends on the receipt',
    (tester) async {
      final world = await DeletionWorld.create();
      // Granted at first, so the explanation has not been shown yet.
      final permission = FakeNotificationPermission();
      await world.pump(tester, notificationPermission: permission);
      permission.status = NotificationAccess.denied;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      await openDeletion(tester, world.person);

      await submitDeletion(tester);
      await tester.pumpAndSettle();
      expect(receiptScreen, findsOneWidget);
      expect(routerOf(tester).state.uri.path, AppRoutes.accountDeleted);
      await closeApp(tester);
    },
  );

  group('Each change is announced once', () {
    testWidgets('from the sign-in step to the receipt', (tester) async {
      final semantics = tester.ensureSemantics();
      final world = await DeletionWorld.create();
      world.auth
        ..reauthGate = Completer<void>()
        ..deleteGate = Completer<void>()
        ..refreshGate = Completer<void>()
        ..lostDeleteResponses.add(unavailable)
        ..refreshErrors.add(unavailable);
      await world.pump(tester);
      await openDeletion(tester, world.person);
      expect(announced(tester), isEmpty);

      world.clock.time = testNow.add(const Duration(seconds: 301));
      expect(
        await heard(tester, () => tester.pump(const Duration(seconds: 301))),
        [en.deleteAccountSignInBody('5 minutes')],
      );
      await enterInField(tester, en.passwordLabel, testPassword);
      expect(
        await heard(
          tester,
          () => tester.tap(buttonLabeled(en.deleteAccountSignInAction)),
        ),
        [en.signInPending],
      );
      expect(
        await heard(tester, () async => world.auth.reauthGate!.complete()),
        [en.deleteAccountSignInDone(word)],
      );
      expect(await heard(tester, () => typeConfirmation(tester)), isEmpty);
      expect(await heard(tester, () => submitDeletion(tester)), [
        en.deleteAccountPending,
      ]);
      expect(
        await heard(tester, () async => world.auth.deleteGate!.complete()),
        [en.deleteAccountUnknownBody],
      );
      final check = buttonLabeled(en.deleteAccountCheckAction);
      expect(await heard(tester, () => tester.tap(check)), [
        en.deleteAccountCheckPending,
      ]);
      expect(
        await heard(tester, () async => world.auth.refreshGate!.complete()),
        [en.deleteAccountCheckFailed],
      );
      expect(await heard(tester, () => tester.tap(check)), [
        en.accountDeletedBody,
      ]);
      expect(announced(tester), [en.accountDeletedBody]);

      final arabic = find.text(en.languageArabic);
      expect(await heard(tester, () => tester.tap(arabic)), isEmpty);
      await tapButton(tester, ar.privacyTitle);
      expect(await heard(tester, tester.binding.handlePopRoute), isEmpty);
      expect(receiptScreen, findsOneWidget);
      semantics.dispose();
      await closeApp(tester);
    });

    testWidgets('and typing after a failure repeats nothing', (tester) async {
      final semantics = tester.ensureSemantics();
      final world = await DeletionWorld.create();
      world.auth.deleteErrors.addAll([_conflict, unavailable]);
      await world.pump(tester);
      await openDeletion(tester, world.person);
      await submitDeletion(tester);
      await tester.pumpAndSettle();
      expect(announced(tester), [en.errorConflictRetry]);
      expect(await heard(tester, () => typeConfirmation(tester, 'D')), isEmpty);
      expect(find.text(en.errorConflictRetry), findsNothing);

      await submitDeletion(tester);
      await tester.pumpAndSettle();
      expect(
        await heard(
          tester,
          () => tester.tap(buttonLabeled(en.deleteAccountCheckAction)),
        ),
        [en.deleteAccountStillExists],
      );
      expect(announced(tester), [en.deleteAccountStillExists]);
      semantics.dispose();
      await closeApp(tester);
    });
  });
}

/// Every place a deletion could wrongly pass through.
final _otherScreens = [
  welcomeScreen,
  roleStep,
  launchScreen,
  sessionErrorScreen,
  signInScreen,
  verificationScreen,
  receiptScreen,
  for (final person in Person.values) person.home,
];

/// Steps through frames in which nothing but [allowed] may show.
Future<void> _expectOnly(WidgetTester tester, List<Finder> allowed) async {
  for (var frame = 0; frame < 40; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
    expect(
      allowed.any((screen) => screen.evaluate().isNotEmpty),
      isTrue,
      reason: 'frame $frame',
    );
    for (final other in _otherScreens) {
      if (!allowed.contains(other)) expect(other, findsNothing);
    }
  }
}

/// Neither Back nor a link leads away from the screen that shows [status].
Future<void> _expectLocked(WidgetTester tester, String status) async {
  expect(find.byTooltip('Back'), findsNothing);
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  expect(find.text(status), findsOneWidget);
  for (final location in [
    AppRoutes.settings,
    AppRoutes.privacy,
    AppRoutes.customerHome,
    AppRoutes.welcome,
    AppRoutes.accountDeleted,
    AppRoutes.customerAlerts,
  ]) {
    await openLink(tester, location);
    expect(find.text(status), findsOneWidget, reason: location);
    expect(deleteScreen, findsOneWidget, reason: location);
  }
}

AccountDeletion _deletionOf(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(deleteScreen))
        .read(accountDeletionProvider.notifier);

SessionState? _heldSession(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Navigator).first))
        .read(accountDeletionProvider)
        .heldSession;

Future<DeletionWorld> _staleWorld({
  Person person = Person.customer,
  bool withGoogle = false,
}) async {
  final world = await DeletionWorld.create(
    person: person,
    withGoogle: withGoogle,
  );
  world.clock.time = testNow.add(const Duration(minutes: 10));
  return world;
}

Future<void> _reauthenticate(WidgetTester tester) async {
  await enterInField(tester, en.passwordLabel, testPassword);
  await tapButton(tester, en.deleteAccountSignInAction);
  expect(findField(confirmLabel), findsOneWidget);
}

/// A deletion whose reply was lost after it emptied the profile but before it
/// removed the sign-in, already checked once.
Future<DeletionWorld> _unfinished(WidgetTester tester) async {
  final world = await DeletionWorld.create();
  world.auth.deleteErrors.add(unavailable);
  await world.pump(tester);
  await openDeletion(tester, world.person);
  await submitDeletion(tester);
  world.auth.inner.setUserProfile(world.uid, null);
  await tester.pumpAndSettle();
  await tapButton(tester, en.deleteAccountCheckAction);
  return world;
}

/// At the receipt of a Customer who had a Waiting and a Called Ticket.
Future<DeletionWorld> _deleted(
  WidgetTester tester, {
  bool withGoogle = false,
}) async {
  final world = await DeletionWorld.create(withGoogle: withGoogle);
  world.takeTickets();
  await world.pump(tester);
  await openDeletion(tester, world.person);
  await submitDeletion(tester);
  await tester.pumpAndSettle();
  expect(receiptScreen, findsOneWidget);
  return world;
}

SwitchableConnectivity _connectivity() {
  final connectivity = SwitchableConnectivity();
  addTearDown(connectivity.close);
  return connectivity;
}
