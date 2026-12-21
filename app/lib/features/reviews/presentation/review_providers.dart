import 'package:dawr/core/core.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/features/reviews/data/fake_review_repository.dart';
import 'package:dawr/features/reviews/domain/review_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Coordination seam for SPEC-3.1.6 (#70): override with
/// `offlineGuardProvider.canMutate` once offline locking lands on `develop`.
final reviewCanMutateProvider = Provider<bool>((ref) => true);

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
      return repo
          .watchOrganizationAndQueues(orgId, includeArchived: true)
          .map(
            (data) => {
              for (final queue in data.queues)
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
