import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/customer_ticket.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';
import 'package:dawr/features/organization/data/fake_organization_repository.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/routing/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'account_entry_harness.dart';
import 'app_harness.dart';
import 'flaky_auth_repository.dart';
import 'snapshot_repository.dart';

/// Every kind of account that can be deleted, or has to be refused.
enum Person {
  customer,
  providerWithoutOrg,
  unverifiedProvider,
  staff,
  admin;

  bool get isProvider => this != customer;

  Finder get home => switch (this) {
    customer => customerHome,
    providerWithoutOrg => providerHome,
    unverifiedProvider => verificationScreen,
    staff => find.byKey(const Key('dawr_staff_shell')),
    admin => find.byKey(const Key('dawr_admin_shell')),
  };
}

const deletedPersonName = 'Nour Hassan';

/// One signed-in [Person] and the shared Queues around them. The app and the
/// test look at the same backend.
final class DeletionWorld {
  DeletionWorld._(this.person, this.clock, this.backend, this.auth, this.uid);

  /// Signs the person in with [testPassword], or with Google. They share the
  /// Queues of [alongside], if given.
  static Future<DeletionWorld> create({
    Person person = Person.customer,
    bool withGoogle = false,
    String language = 'en',
    String orgId = FakeBackend.primaryOrgId,
    DeletionWorld? alongside,
  }) async {
    final clock = alongside?.clock ?? FixedClock(testNow);
    final backend = alongside?.backend ?? FakeBackend(clock: clock);
    final inner = FakeAuthRepository(clock: clock, backend: () => backend);
    addTearDown(backend.close);
    addTearDown(inner.dispose);
    if (withGoogle) {
      await inner.signInWithGoogle();
    } else {
      await inner.signUpWithEmail(email: testEmail, password: testPassword);
      if (person != Person.unverifiedProvider) {
        inner.markEmailVerified(testEmail);
        await inner.refreshCurrentUser();
      }
    }
    await inner.registerUser(
      role: person.isProvider
          ? AccountRole.serviceProvider
          : AccountRole.customer,
      displayName: deletedPersonName,
      language: language,
    );
    final uid = inner.currentUser!.uid;
    if (person == Person.staff || person == Person.admin) {
      inner.updateMembership(
        uid,
        orgId: orgId,
        memberRole: person == Person.staff
            ? MemberRole.staff
            : MemberRole.admin,
        assignedQueueIds: [
          if (person == Person.staff) FakeBackend.primaryQueueId,
        ],
      );
    }
    return DeletionWorld._(
      person,
      clock,
      backend,
      FlakyAuthRepository(inner),
      uid,
    );
  }

  final Person person;
  final FixedClock clock;
  final FakeBackend backend;
  final FlakyAuthRepository auth;

  final String uid;

  /// Puts the Customer in three Queues: waiting, called and being served.
  ({Ticket waiting, Ticket called, Ticket serving}) takeTickets() {
    Ticket join(String code) => backend.joinQueue(uid, deletedPersonName, code);
    final serving = join(FakeBackend.primaryCode);
    backend
      ..callNext(serving.queueId)
      ..startServing(serving.queueId);
    final called = join(FakeBackend.englishOnlyCode);
    backend.callNext(called.queueId);
    return (
      waiting: join(FakeBackend.longNameCode),
      called: called,
      serving: serving,
    );
  }

  Future<void> pump(
    WidgetTester tester, {
    ConnectivitySource? connectivity,
    CustomerTicketRepository? customerRepository,
    VenueReads? venue,
    String? initialLocation,
    NotificationPermission? notificationPermission,
  }) => pumpDawrApp(
    tester,
    clock: clock,
    backend: backend,
    authRepository: auth,
    connectivity: connectivity,
    customerRepository: customerRepository,
    organizationRepositoryFor: venue?.repositoryFor,
    initialLocation: initialLocation,
    notificationPermission: notificationPermission,
  );

  /// The Customer's Tickets as [first] says until a test sets another answer.
  SnapshotRepository ticketsAnswering(LiveSnapshot<List<Ticket>> first) {
    final repository = SnapshotRepository(
      FakeCustomerTicketRepository(
        backend: backend,
        customerUid: uid,
        displayLabel: () => deletedPersonName,
      ),
      tickets: first,
      projection: LiveSnapshot.server(
        projectionFor(
          backend.joinQueue('neighbor', 'Salma', FakeBackend.primaryCode),
        ),
      ),
    );
    addTearDown(repository.close);
    return repository;
  }

  Future<PublicQueueProjection> projection(
    WidgetTester tester,
    String queueId,
  ) => currentOf(tester, backend.watchPublicQueueProjection(queueId));
}

/// Holds or fails the venue reads (API-25) of a member, whose repository is
/// replaced each time their session is.
final class VenueReads {
  /// Thrown by every new read while set.
  ApiFailure? failure;

  /// Holds every new read, as on a slow network.
  Completer<void>? gate;

  OrganizationRepository? repositoryFor(Ref ref) {
    final caller = ref.watch(providerCallerProvider);
    if (caller == null) return null;
    return _VenueRepository(
      this,
      FakeOrganizationRepository(
        backend: ref.watch(fakeBackendProvider),
        caller: caller,
      ),
    );
  }
}

final class _VenueRepository implements OrganizationRepository {
  _VenueRepository(this._reads, this._inner);

  final VenueReads _reads;
  final OrganizationRepository _inner;

  @override
  Stream<LiveSnapshot<OrganizationAndQueues>> watchOrganizationAndQueues(
    String orgId, {
    bool includeArchived = false,
  }) async* {
    await _reads.gate?.future;
    if (_reads.failure case final failure?) throw failure;
    yield* _inner.watchOrganizationAndQueues(
      orgId,
      includeArchived: includeArchived,
    );
  }

  /// Nothing else is asked for on the way to deleting an account.
  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// What [live] shows now. Waiting for its first value instead would also wait
/// for the subscription to close, which never happens on the test's clock.
Future<T> currentOf<T>(WidgetTester tester, Stream<T> live) async {
  late T current;
  final subscription = live.listen((value) => current = value);
  await tester.pump();
  unawaited(subscription.cancel());
  return current;
}

final deleteScreen = find.byKey(const Key('dawr_delete_account'));
final receiptScreen = find.byKey(const Key('dawr_account_deleted'));
final word = const PaperPassFormat('en').identifier('DELETE');
final confirmLabel = en.deleteAccountConfirmLabel(word);

/// Opens Settings as [person] does, then the delete screen.
Future<void> openDeletion(WidgetTester tester, Person person) async {
  await tapVisible(
    tester,
    person == Person.customer
        ? find.byKey(const Key('dawr_nav_tab_2'))
        : find.text(en.settingsTitle),
  );
  await tapButton(tester, en.deleteAccountAction);
  expect(deleteScreen, findsOneWidget);
}

Future<void> typeConfirmation(
  WidgetTester tester, [
  String text = 'DELETE',
]) async {
  await tester.ensureVisible(findField(confirmLabel));
  await tester.enterText(findField(confirmLabel), text);
  await tester.pumpAndSettle();
}

/// Types the phrase and taps the button, without waiting for the outcome.
Future<void> submitDeletion(WidgetTester tester) async {
  await typeConfirmation(tester);
  final button = buttonLabeled(en.deleteAccountConfirmAction);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pump();
}

String confirmationText(WidgetTester tester) =>
    tester.widget<TextField>(findField(confirmLabel)).controller!.text;

GoRouter routerOf(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Navigator).first))
        .read(appRouterProvider);

/// Follows a link into the app.
Future<void> openLink(WidgetTester tester, String location) async {
  routerOf(tester).go(location);
  await tester.pumpAndSettle();
}
