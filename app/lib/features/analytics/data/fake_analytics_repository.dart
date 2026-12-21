import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/analytics_review_models.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/features/analytics/domain/analytics_repository.dart';
import 'package:dawr/features/auth/auth.dart';

/// In-memory [AnalyticsRepository] backed by the shared [FakeBackend] (API-29).
final class FakeAnalyticsRepository implements AnalyticsRepository {
  FakeAnalyticsRepository({
    required this._backend,
    required this._callerUid,
    required this._callerRole,
  });

  final FakeBackend _backend;
  final String? _callerUid;
  final AccountRole? _callerRole;

  @override
  Future<List<DailyQueueStats>> queryDailyQueueStats({
    required String orgId,
    String? queueId,
    required String startDateCairo,
    required String endDateCairo,
  }) async {
    if (_callerUid == null) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    if (_callerRole != AccountRole.serviceProvider) {
      throw const ApiFailure(errorCode: 'forbidden_role');
    }
    return _backend.queryDailyQueueStats(
      _callerUid,
      orgId: orgId,
      queueId: queueId,
      startDateCairo: startDateCairo,
      endDateCairo: endDateCairo,
    );
  }
}
