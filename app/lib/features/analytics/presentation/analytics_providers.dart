import 'package:dawr/core/core.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/analytics/data/fake_analytics_repository.dart';
import 'package:dawr/features/analytics/domain/analytics_repository.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final analyticsRepositoryProvider = Provider<AnalyticsRepository?>((ref) {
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
