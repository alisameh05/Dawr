import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/reviews/data/firebase_review_repository.dart';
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

/// Private Reviews submission and Admin reads.
///
/// Defaults to the live [FirebaseReviewRepository]; tests and explicit debug
/// fake mode override this with `FakeReviewRepository`.
final reviewRepositoryProvider = Provider<ReviewRepository?>((ref) {
  final uid = ref.watch(
    sessionStateProvider.select(
      (session) => switch (session) {
        SessionCustomer(:final user) ||
        SessionAdmin(:final user) ||
        SessionStaff(:final user) => user.uid,
        _ => null,
      },
    ),
  );
  if (uid == null) return null;
  return FirebaseReviewRepository(
    functions: FirebaseFunctions.instanceFor(region: DawrEmulatorConfig.region),
    firestore: FirebaseFirestore.instance,
    currentUid: () => ref.read(authRepositoryProvider).currentUser?.uid,
    isCustomer: () => ref.read(sessionStateProvider) is SessionCustomer,
    isOffline: () => ref.read(offlineGuardProvider).isOffline,
  );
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
        pageSize: ReviewContractLimits.defaultPageSize,
      ),
      retry: _manualRetry,
    );
