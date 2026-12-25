import 'package:dawr/core/core.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/features/reviews/data/fake_review_repository.dart';
import 'package:dawr/features/reviews/domain/review_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether review submission may send commands right now (wired to
/// `offlineGuardProvider.canMutate`).
final reviewCanMutateProvider = Provider<bool>(
  (ref) => ref.watch(offlineGuardProvider.select((state) => state.canMutate)),
);

/// Periodic clock used while the Review screen is open so a 24-hour window
/// that expires mid-draft switches cleanly to Review window closed.
final reviewClockProvider = StreamProvider.autoDispose<DateTime>((ref) {
  final clock = ref.watch(clockProvider);
  return Stream.periodic(const Duration(seconds: 1), (_) => clock.now());
});

final reviewRepositoryProvider = Provider<ReviewRepository?>((ref) {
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
});

typedef OrganizationReviewsQueryKey = ({
  ReviewRepository repository,
  String orgId,
  String? queueId,
  int? rating,
});

// Failed reads stay visible until the Admin explicitly retries.
Duration? _manualRetry(int count, Object error) => null;

final organizationReviewsProvider = FutureProvider.autoDispose
    .family<ReviewPage, OrganizationReviewsQueryKey>(
      (ref, key) => key.repository.listOrganizationReviews(
        orgId: key.orgId,
        queueId: key.queueId,
        rating: key.rating,
      ),
      retry: _manualRetry,
    );

final _reviewQueueNamesStreamProvider = StreamProvider.autoDispose
    .family<Map<String, BilingualName>, String>((ref, orgId) {
      final repo = ref.watch(organizationRepositoryProvider);
      if (repo == null) return const Stream.empty();
      return ref
          .read(offlineGuardProvider.notifier)
          .watch(
            () => repo.watchOrganizationAndQueues(orgId, includeArchived: true),
          )
          .map(
            (snapshot) => {
              for (final queue in snapshot.data.queues)
                queue.queueId: BilingualName(
                  arabic: queue.nameAr,
                  english: queue.nameEn,
                ),
            },
          );
    }, retry: _manualRetry);

final reviewQueueNamesProvider = Provider.autoDispose
    .family<Map<String, BilingualName>, String>(
      (ref, orgId) =>
          ref.watch(_reviewQueueNamesStreamProvider(orgId)).asData?.value ??
          const {},
    );
