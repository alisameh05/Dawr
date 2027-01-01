import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dawr/core/core.dart';
import 'package:dawr/features/analytics/data/firebase_analytics_repository.dart';
import 'package:dawr/features/analytics/domain/analytics_repository.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Daily Queue Stats reads for Admins and assigned Staff.
///
/// Defaults to the live [FirebaseAnalyticsRepository]; tests and explicit
/// debug fake mode override this with `FakeAnalyticsRepository`.
final analyticsRepositoryProvider = Provider<AnalyticsRepository?>((ref) {
  final uid = ref.watch(
    sessionStateProvider.select(
      (session) => switch (session) {
        SessionAdmin(:final user) || SessionStaff(:final user) => user.uid,
        _ => null,
      },
    ),
  );
  if (uid == null) return null;
  return FirebaseAnalyticsRepository(
    firestore: FirebaseFirestore.instance,
    currentUid: () => ref.read(authRepositoryProvider).currentUser?.uid,
    isCustomer: () => ref.read(sessionStateProvider) is SessionCustomer,
  );
});

typedef DailyStatsQueryKey = ({
  AnalyticsRepository repository,
  String orgId,
  String? queueId,
  String startDateCairo,
  String endDateCairo,
});

// Failed reads stay visible until the Admin explicitly retries.
Duration? _manualRetry(int count, Object error) => null;

final dailyQueueStatsProvider = FutureProvider.autoDispose
    .family<List<DailyQueueStats>, DailyStatsQueryKey>(
      (ref, key) => key.repository.queryDailyQueueStats(
        orgId: key.orgId,
        queueId: key.queueId,
        startDateCairo: key.startDateCairo,
        endDateCairo: key.endDateCairo,
      ),
      retry: _manualRetry,
    );
