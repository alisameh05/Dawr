import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_startup_config_repository.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/analytics/analytics.dart';
import 'package:dawr/features/analytics/data/fake_analytics_repository.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/customer_ticket.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';
import 'package:dawr/features/organization/data/fake_organization_repository.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/features/queue_ops/data/fake_queue_ops_repository.dart';
import 'package:dawr/features/queue_ops/queue_ops.dart';
import 'package:dawr/features/reviews/data/fake_review_repository.dart';
import 'package:dawr/features/reviews/reviews.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

/// Provider overrides that bind all 7 repositories to the stateful in-memory
/// fake backend.
///
/// Used only by unit/widget test harnesses and explicit debug `DAWR_ENV=fake`
/// runs; `main.dart` guards this behind `kDebugMode` so release AOT builds
/// tree-shake every fake repository and `FakeBackend` completely.
List<Override> fakeRepositoryOverrides({
  bool includeAuth = true,
  bool includeStartupConfig = true,
  bool includeOrganization = true,
  bool includeQueueOps = true,
  bool includeCustomerTicket = true,
  bool includeAnalytics = true,
  bool includeReview = true,
}) => [
  if (includeStartupConfig)
    startupConfigRepositoryProvider.overrideWith(
      (ref) => FakeStartupConfigRepository(),
    ),
  if (includeAuth)
    authRepositoryProvider.overrideWith((ref) {
      final repo = FakeAuthRepository(
        clock: ref.watch(clockProvider),
        backend: () => ref.read(fakeBackendProvider),
      );
      ref.onDispose(repo.dispose);
      return repo;
    }),
  if (includeOrganization)
    organizationRepositoryProvider.overrideWith((ref) {
      final caller = ref.watch(providerCallerProvider);
      if (caller == null) return null;
      return FakeOrganizationRepository(
        backend: ref.watch(fakeBackendProvider),
        caller: caller,
      );
    }),
  if (includeQueueOps)
    queueOpsRepositoryProvider.overrideWith((ref) {
      final caller = ref.watch(providerCallerProvider);
      if (caller == null) return null;
      return FakeQueueOpsRepository(
        backend: ref.watch(fakeBackendProvider),
        caller: caller,
      );
    }),
  if (includeCustomerTicket)
    customerTicketRepositoryProvider.overrideWith((ref) {
      final uid = ref.watch(
        sessionStateProvider.select(
          (session) => session is SessionCustomer ? session.user.uid : null,
        ),
      );
      if (uid == null) return null;
      return FakeCustomerTicketRepository(
        backend: ref.watch(fakeBackendProvider),
        customerUid: uid,
        displayLabel: () {
          final session = ref.read(sessionStateProvider);
          if (session is SessionCustomer && session.user.uid == uid) {
            return session.profile.displayName;
          }
          throw const ApiFailure(errorCode: 'unauthenticated');
        },
      );
    }),
  if (includeAnalytics)
    analyticsRepositoryProvider.overrideWith((ref) {
      final session = ref.watch(sessionStateProvider);
      final backend = ref.watch(fakeBackendProvider);
      return switch (session) {
        SessionAdmin(:final user) => FakeAnalyticsRepository(
          backend: backend,
          callerUid: user.uid,
          callerRole: AccountRole.serviceProvider,
        ),
        SessionStaff(:final user) => FakeAnalyticsRepository(
          backend: backend,
          callerUid: user.uid,
          callerRole: AccountRole.serviceProvider,
        ),
        _ => null,
      };
    }),
  if (includeReview)
    reviewRepositoryProvider.overrideWith((ref) {
      final session = ref.watch(sessionStateProvider);
      final backend = ref.watch(fakeBackendProvider);
      return switch (session) {
        SessionCustomer(:final user) => FakeReviewRepository(
          backend: backend,
          callerUid: user.uid,
          callerRole: AccountRole.customer,
        ),
        SessionAdmin(:final user) => FakeReviewRepository(
          backend: backend,
          callerUid: user.uid,
          callerRole: AccountRole.serviceProvider,
        ),
        SessionStaff(:final user) => FakeReviewRepository(
          backend: backend,
          callerUid: user.uid,
          callerRole: AccountRole.serviceProvider,
        ),
        _ => null,
      };
    }),
];
