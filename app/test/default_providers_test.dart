import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/firebase_startup_config_repository.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/features/analytics/analytics.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/customer_ticket.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/features/queue_ops/queue_ops.dart';
import 'package:dawr/features/reviews/reviews.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/provider_fixture.dart';

void main() {
  final now = DateTime.utc(2027, 1, 1, 12);

  AuthUser makeAuthUser(String uid, AccountRole role) => AuthUser(
    uid: uid,
    email: '$uid@example.com',
    emailVerified: true,
    hasPasswordProvider: true,
    lastAuthAt: now,
  );

  UserAccount makeProfile(
    String uid,
    AccountRole role, {
    String? orgId,
    MemberRole? memberRole,
  }) => UserAccount(
    uid: uid,
    role: role,
    displayName: 'Test User',
    language: 'en',
    orgId: orgId,
    memberRole: memberRole,
    assignedQueueIds: orgId == null ? const [] : const ['q_1'],
    hasFcmToken: false,
    createdAt: now,
    updatedAt: now,
  );

  ProviderContainer createContainer({
    required SessionState session,
    required _StubFirebaseFunctions functions,
    required Stream<bool> onlineStream,
  }) {
    final container = ProviderContainer(
      overrides: [
        dawrRuntimeConfigProvider.overrideWithValue(
          const DawrRuntimeConfig(mode: DawrRuntimeMode.prod),
        ),
        firebaseAuthProvider.overrideWithValue(_StubFirebaseAuth()),
        firebaseFirestoreProvider.overrideWithValue(_StubFirebaseFirestore()),
        firebaseFunctionsProvider.overrideWithValue(functions),
        firebaseRemoteConfigProvider.overrideWithValue(
          _StubFirebaseRemoteConfig(),
        ),
        connectivitySourceProvider.overrideWithValue(
          _StreamConnectivity(onlineStream),
        ),
        sessionStateProvider.overrideWithValue(session),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<void> waitOffline(ProviderContainer container) async {
    final sub = container.listen(offlineGuardProvider, (_, _) {});
    addTearDown(sub.close);
    for (var i = 0; i < 20; i++) {
      if (container.read(offlineGuardProvider).isOffline) return;
      await Future<void>.delayed(Duration.zero);
    }
    fail('Expected offlineGuardProvider to transition offline');
  }

  group('All 7 default Riverpod repository providers', () {
    test('return Firebase implementations with role gating when signed out, customer, staff, and admin', () {
      final functions = _StubFirebaseFunctions();
      final online = StreamController<bool>.broadcast();
      addTearDown(online.close);

      // Signed out: auth + startupConfig are Firebase; all 5 session-scoped
      // repositories return null.
      final signedOut = createContainer(
        session: const SessionSignedOut(),
        functions: functions,
        onlineStream: online.stream,
      );
      expect(
        signedOut.read(authRepositoryProvider),
        isA<FirebaseAuthRepository>(),
      );
      expect(
        signedOut.read(startupConfigRepositoryProvider),
        isA<FirebaseStartupConfigRepository>(),
      );
      expect(signedOut.read(organizationRepositoryProvider), isNull);
      expect(signedOut.read(queueOpsRepositoryProvider), isNull);
      expect(signedOut.read(customerTicketRepositoryProvider), isNull);
      expect(signedOut.read(analyticsRepositoryProvider), isNull);
      expect(signedOut.read(reviewRepositoryProvider), isNull);

      // Customer: customerTicket + review are Firebase; provider repos are null.
      final customer = createContainer(
        session: SessionCustomer(
          makeAuthUser('cust_1', AccountRole.customer),
          makeProfile('cust_1', AccountRole.customer),
        ),
        functions: functions,
        onlineStream: online.stream,
      );
      expect(
        customer.read(customerTicketRepositoryProvider),
        isA<FirebaseCustomerTicketRepository>(),
      );
      expect(
        customer.read(reviewRepositoryProvider),
        isA<FirebaseReviewRepository>(),
      );
      expect(customer.read(organizationRepositoryProvider), isNull);
      expect(customer.read(queueOpsRepositoryProvider), isNull);
      expect(customer.read(analyticsRepositoryProvider), isNull);

      // Staff: org + queueOps + analytics + review are Firebase; customer is null.
      final staff = createContainer(
        session: SessionStaff(
          makeAuthUser('staff_1', AccountRole.serviceProvider),
          makeProfile(
            'staff_1',
            AccountRole.serviceProvider,
            orgId: 'org_1',
            memberRole: MemberRole.staff,
          ),
        ),
        functions: functions,
        onlineStream: online.stream,
      );
      expect(
        staff.read(organizationRepositoryProvider),
        isA<FirebaseOrganizationRepository>(),
      );
      expect(
        staff.read(queueOpsRepositoryProvider),
        isA<FirebaseQueueOpsRepository>(),
      );
      expect(
        staff.read(analyticsRepositoryProvider),
        isA<FirebaseAnalyticsRepository>(),
      );
      expect(
        staff.read(reviewRepositoryProvider),
        isA<FirebaseReviewRepository>(),
      );
      expect(staff.read(customerTicketRepositoryProvider), isNull);

      // Admin: org + queueOps + analytics + review are Firebase; customer is null.
      final admin = createContainer(
        session: SessionAdmin(
          makeAuthUser('admin_1', AccountRole.serviceProvider),
          makeProfile(
            'admin_1',
            AccountRole.serviceProvider,
            orgId: 'org_1',
            memberRole: MemberRole.admin,
          ),
        ),
        functions: functions,
        onlineStream: online.stream,
      );
      expect(
        admin.read(organizationRepositoryProvider),
        isA<FirebaseOrganizationRepository>(),
      );
      expect(
        admin.read(queueOpsRepositoryProvider),
        isA<FirebaseQueueOpsRepository>(),
      );
      expect(
        admin.read(analyticsRepositoryProvider),
        isA<FirebaseAnalyticsRepository>(),
      );
      expect(
        admin.read(reviewRepositoryProvider),
        isA<FirebaseReviewRepository>(),
      );
      expect(admin.read(customerTicketRepositoryProvider), isNull);
    });

    test('default providers wire offlineGuardProvider.isOffline to reject commands without calling Functions', () async {
      final functions = _StubFirebaseFunctions();
      final online = StreamController<bool>.broadcast();
      addTearDown(online.close);

      final customer = createContainer(
        session: SessionCustomer(
          makeAuthUser('cust_off', AccountRole.customer),
          makeProfile('cust_off', AccountRole.customer),
        ),
        functions: functions,
        onlineStream: online.stream,
      );
      final customerSub = customer.listen(offlineGuardProvider, (_, _) {});
      addTearDown(customerSub.close);
      online.add(false);
      await waitOffline(customer);

      await expectLater(
        () => customer.read(dawrCallableClientProvider).call('lookupQueue'),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'service_unavailable',
          ),
        ),
      );
      await expectLater(
        () => customer
            .read(customerTicketRepositoryProvider)!
            .cancelTicket('t_1'),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'service_unavailable',
          ),
        ),
      );
      await expectLater(
        () => customer
            .read(reviewRepositoryProvider)!
            .submitReview(ticketId: 't_1', rating: 5),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'service_unavailable',
          ),
        ),
      );

      final admin = createContainer(
        session: SessionAdmin(
          makeAuthUser('admin_off', AccountRole.serviceProvider),
          makeProfile(
            'admin_off',
            AccountRole.serviceProvider,
            orgId: 'org_1',
            memberRole: MemberRole.admin,
          ),
        ),
        functions: functions,
        onlineStream: online.stream,
      );
      final adminSub = admin.listen(offlineGuardProvider, (_, _) {});
      addTearDown(adminSub.close);
      online.add(false);
      await waitOffline(admin);

      await expectLater(
        () => admin
            .read(organizationRepositoryProvider)!
            .createOrganization(
              requestId: requestId(1),
              nameEn: 'Clinic',
              category: OrganizationCategory.clinic,
            ),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'service_unavailable',
          ),
        ),
      );
      await expectLater(
        () => admin
            .read(queueOpsRepositoryProvider)!
            .transitionQueueStatus(
              orgId: 'org_1',
              queueId: 'q_1',
              action: QueueTransitionAction.open,
            ),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'service_unavailable',
          ),
        ),
      );

      expect(functions.calledOperations, isEmpty);
    });
  });
}

final class _StreamConnectivity implements ConnectivitySource {
  const _StreamConnectivity(this._stream);

  final Stream<bool> _stream;

  @override
  Stream<bool> watchOnline() => _stream;
}

final class _StubFirebaseAuth extends Fake implements FirebaseAuth {
  @override
  User? get currentUser => null;

  @override
  Stream<User?> authStateChanges() => const Stream.empty();
}

final class _StubFirebaseFirestore extends Fake implements FirebaseFirestore {}

final class _StubFirebaseFunctions extends Fake implements FirebaseFunctions {
  final List<String> calledOperations = [];

  @override
  HttpsCallable httpsCallable(String name, {HttpsCallableOptions? options}) {
    calledOperations.add(name);
    throw StateError('Unexpected callable invocation "$name" while offline');
  }
}

final class _StubFirebaseRemoteConfig extends Fake
    implements FirebaseRemoteConfig {}
