import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dawr/core/data/firestore_snapshot.dart';
import 'package:dawr/core/data/wire_json.dart';
import 'package:dawr/core/domain/analytics_review_models.dart';
import 'package:dawr/core/domain/cairo_time.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/features/analytics/domain/analytics_repository.dart';

final RegExp _invalidResourceIdChars = RegExp(r'[\s/\x00-\x1f\x7f]');
final Set<String> _validHourKeys = CairoTime.allHourKeys.toSet();

/// Exact Firestore query variants matching `DATABASE.md` `QR-29`–`QR-31` and
/// the composite indexes in `firebase/firestore.indexes.json`.
sealed class DailyQueueStatsQuery {
  const DailyQueueStatsQuery({required this.orgId});

  final String orgId;
}

/// `QR-29`: Direct single-document `get` on
/// `dailyQueueStats/{queueId}_{dateCairo}` (used for Staff Today counts and
/// Admin single-day single-Queue lookups).
final class SingleDayQueueStatsQuery extends DailyQueueStatsQuery {
  const SingleDayQueueStatsQuery({
    required super.orgId,
    required this.queueId,
    required this.dateCairo,
  });

  final String queueId;
  final String dateCairo;

  String get documentId => '${queueId}_$dateCairo';

  @override
  bool operator ==(Object other) =>
      other is SingleDayQueueStatsQuery &&
      other.orgId == orgId &&
      other.queueId == queueId &&
      other.dateCairo == dateCairo;

  @override
  int get hashCode =>
      Object.hash(SingleDayQueueStatsQuery, orgId, queueId, dateCairo);
}

/// `QR-30`: Admin range query across all Organization Queues
/// (`orgId == orgId`, `dateCairo` in `[startDateCairo, endDateCairo]`,
/// ordered ascending by `dateCairo`).
final class OrgDateRangeStatsQuery extends DailyQueueStatsQuery {
  const OrgDateRangeStatsQuery({
    required super.orgId,
    required this.startDateCairo,
    required this.endDateCairo,
  });

  final String startDateCairo;
  final String endDateCairo;

  @override
  bool operator ==(Object other) =>
      other is OrgDateRangeStatsQuery &&
      other.orgId == orgId &&
      other.startDateCairo == startDateCairo &&
      other.endDateCairo == endDateCairo;

  @override
  int get hashCode =>
      Object.hash(OrgDateRangeStatsQuery, orgId, startDateCairo, endDateCairo);
}

/// `QR-31`: Admin range query for a single Queue
/// (`orgId == orgId`, `queueId == queueId`,
/// `dateCairo` in `[startDateCairo, endDateCairo]`,
/// ordered ascending by `dateCairo`).
final class QueueDateRangeStatsQuery extends DailyQueueStatsQuery {
  const QueueDateRangeStatsQuery({
    required super.orgId,
    required this.queueId,
    required this.startDateCairo,
    required this.endDateCairo,
  });

  final String queueId;
  final String startDateCairo;
  final String endDateCairo;

  @override
  bool operator ==(Object other) =>
      other is QueueDateRangeStatsQuery &&
      other.orgId == orgId &&
      other.queueId == queueId &&
      other.startDateCairo == startDateCairo &&
      other.endDateCairo == endDateCairo;

  @override
  int get hashCode => Object.hash(
    QueueDateRangeStatsQuery,
    orgId,
    queueId,
    startDateCairo,
    endDateCairo,
  );
}

/// One-shot `API-29` query result paired with cache metadata so callers never
/// treat an offline cold cache as an empty day or incomplete range.
typedef DailyQueueStatsReadResult = ({
  List<DailyQueueStats> items,
  bool isFromCache,
});

/// Narrow seam over read-only Cloud Firestore `dailyQueueStats` access
/// (`QR-29`–`QR-31`) so [FirebaseAnalyticsRepository] can be tested verbatim
/// against both the Android Firestore SDK and the local Firebase Emulator Suite.
abstract interface class AnalyticsReadGateway {
  /// Executes a `QR-29`, `QR-30`, or `QR-31` read against `dailyQueueStats`.
  Future<DailyQueueStatsReadResult> queryDailyQueueStats(
    DailyQueueStatsQuery query,
  );
}

/// Production [AnalyticsReadGateway] backed by read-only Cloud Firestore
/// server reads (`AD-01`, `AD-06`, `SC-05`, `DR-18`).
final class FirestoreAnalyticsReadGateway implements AnalyticsReadGateway {
  FirestoreAnalyticsReadGateway(this._firestore, {this.isCustomer});

  final FirebaseFirestore _firestore;
  final bool Function()? isCustomer;

  @override
  Future<DailyQueueStatsReadResult> queryDailyQueueStats(
    DailyQueueStatsQuery query,
  ) async {
    try {
      final collection = _firestore.collection('dailyQueueStats');
      switch (query) {
        case SingleDayQueueStatsQuery():
          // QR-29: direct get on dailyQueueStats/{queueId}_{dateCairo}
          final snapshot = await collection
              .doc(query.documentId)
              .get(const GetOptions(source: Source.server));
          final data = snapshot.data();
          if (!snapshot.exists || data == null) {
            return (
              items: const <DailyQueueStats>[],
              isFromCache: snapshot.metadata.isFromCache,
            );
          }
          final parsed = parseDailyQueueStats(normalizeWireMap(data));
          return (
            items: List<DailyQueueStats>.unmodifiable([parsed]),
            isFromCache: snapshot.metadata.isFromCache,
          );

        case OrgDateRangeStatsQuery():
          // QR-30: (orgId ASC, dateCairo ASC)
          final snapshot = await collection
              .where('orgId', isEqualTo: query.orgId)
              .where('dateCairo', isGreaterThanOrEqualTo: query.startDateCairo)
              .where('dateCairo', isLessThanOrEqualTo: query.endDateCairo)
              .orderBy('dateCairo')
              .get(const GetOptions(source: Source.server));
          return (
            items: List<DailyQueueStats>.unmodifiable(
              snapshot.docs.map(
                (doc) => parseDailyQueueStats(normalizeWireMap(doc.data())),
              ),
            ),
            isFromCache: snapshot.metadata.isFromCache,
          );

        case QueueDateRangeStatsQuery():
          // QR-31: (orgId ASC, queueId ASC, dateCairo ASC)
          final snapshot = await collection
              .where('orgId', isEqualTo: query.orgId)
              .where('queueId', isEqualTo: query.queueId)
              .where('dateCairo', isGreaterThanOrEqualTo: query.startDateCairo)
              .where('dateCairo', isLessThanOrEqualTo: query.endDateCairo)
              .orderBy('dateCairo')
              .get(const GetOptions(source: Source.server));
          return (
            items: List<DailyQueueStats>.unmodifiable(
              snapshot.docs.map(
                (doc) => parseDailyQueueStats(normalizeWireMap(doc.data())),
              ),
            ),
            isFromCache: snapshot.metadata.isFromCache,
          );
      }
    } catch (error) {
      throw mapFirestoreStreamError(error, isCustomer: isCustomer);
    }
  }
}

/// Decodes a `DB-12` `dailyQueueStats` document into [DailyQueueStats],
/// ignoring internal fields (`staffReadableUntil`, `purgeAt`) and any unknown
/// future keys.
DailyQueueStats parseDailyQueueStats(Map<String, Object?> map) {
  final orgId = requireNonEmptyString(map, 'orgId');
  final queueId = requireNonEmptyString(map, 'queueId');
  final dateCairo = requireNonEmptyString(map, 'dateCairo');
  if (CairoTime.tryParseDate(dateCairo) == null) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  return DailyQueueStats(
    orgId: orgId,
    queueId: queueId,
    dateCairo: dateCairo,
    completedCount: _readNonNegativeInt(map, 'completedCount'),
    autoClosedCount: _readNonNegativeInt(map, 'autoClosedCount'),
    missedCount: _readNonNegativeInt(map, 'missedCount'),
    canceledCount: _readNonNegativeInt(map, 'canceledCount'),
    totalWaitSeconds: _readNonNegativeInt(map, 'totalWaitSeconds'),
    waitSampleCount: _readNonNegativeInt(map, 'waitSampleCount'),
    totalValidServiceSeconds: _readNonNegativeInt(
      map,
      'totalValidServiceSeconds',
    ),
    validServiceSampleCount: _readNonNegativeInt(
      map,
      'validServiceSampleCount',
    ),
    hourlyCounts: _readHourlyCounts(map['hourlyCounts']),
    updatedAt: requireUtcDateTime(map, 'updatedAt'),
  );
}

/// Live Firebase implementation of [AnalyticsRepository] (`API-29`, `AD-01`,
/// `AD-06`, `SC-05`, `DR-18`).
///
/// Uses direct `QR-29` `get` for single-day single-Queue lookups (including
/// Staff Today counts) and `QR-30` / `QR-31` range queries for Admin Analytics,
/// with zero direct Firestore writes.
final class FirebaseAnalyticsRepository implements AnalyticsRepository {
  FirebaseAnalyticsRepository({
    required FirebaseFirestore firestore,
    String? Function()? currentUid,
    bool Function()? isCustomer,
  }) : this.fromGateways(
         reads: FirestoreAnalyticsReadGateway(
           firestore,
           isCustomer: isCustomer,
         ),
         currentUid: currentUid,
       );

  FirebaseAnalyticsRepository.fromGateways({
    required this._reads,
    String? Function()? currentUid,
  }) : _currentUid = currentUid ?? (() => null);

  final AnalyticsReadGateway _reads;
  final String? Function() _currentUid;

  @override
  Future<List<DailyQueueStats>> queryDailyQueueStats({
    required String orgId,
    String? queueId,
    required String startDateCairo,
    required String endDateCairo,
  }) async {
    final callerUid = _currentUid();
    if (callerUid == null || callerUid.isEmpty) {
      throw const ApiFailure(errorCode: 'unauthenticated');
    }
    final validOrgId = _requireResourceId(orgId, 'orgId');
    final validQueueId = queueId == null
        ? null
        : _requireResourceId(queueId, 'queueId');
    final start = CairoTime.tryParseDate(startDateCairo);
    if (start == null) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'startDateCairo'},
      );
    }
    final end = CairoTime.tryParseDate(endDateCairo);
    if (end == null || end.isBefore(start)) {
      throw const ApiFailure(
        errorCode: 'invalid_input',
        params: {'field': 'endDateCairo'},
      );
    }

    final DailyQueueStatsQuery query;
    if (validQueueId != null && startDateCairo == endDateCairo) {
      query = SingleDayQueueStatsQuery(
        orgId: validOrgId,
        queueId: validQueueId,
        dateCairo: startDateCairo,
      );
    } else if (validQueueId == null) {
      query = OrgDateRangeStatsQuery(
        orgId: validOrgId,
        startDateCairo: startDateCairo,
        endDateCairo: endDateCairo,
      );
    } else {
      query = QueueDateRangeStatsQuery(
        orgId: validOrgId,
        queueId: validQueueId,
        startDateCairo: startDateCairo,
        endDateCairo: endDateCairo,
      );
    }

    final result = await _reads.queryDailyQueueStats(query);
    if (result.isFromCache) {
      throw const ApiFailure(errorCode: 'service_unavailable');
    }
    for (final row in result.items) {
      if (row.orgId != validOrgId) {
        throw const ApiFailure(errorCode: 'forbidden_org_access');
      }
      if (validQueueId != null && row.queueId != validQueueId) {
        throw const ApiFailure(errorCode: 'internal_error');
      }
    }
    return List<DailyQueueStats>.unmodifiable(result.items);
  }
}

String _requireResourceId(String raw, String field) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty ||
      trimmed.length > 128 ||
      trimmed == '.' ||
      trimmed == '..' ||
      _invalidResourceIdChars.hasMatch(trimmed)) {
    throw ApiFailure(errorCode: 'invalid_input', params: {'field': field});
  }
  return trimmed;
}

int _readNonNegativeInt(Map<String, Object?> map, String key) {
  final raw = map[key];
  if (raw == null) return 0;
  if (raw is int && raw >= 0) return raw;
  throw const ApiFailure(errorCode: 'internal_error');
}

Map<String, int> _readHourlyCounts(Object? raw) {
  if (raw == null) return const {};
  if (raw is! Map) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  final parsed = <String, int>{};
  for (final entry in raw.entries) {
    final key = entry.key;
    if (key is! String || !_validHourKeys.contains(key)) continue;
    final value = entry.value;
    if (value is! int || value < 0) {
      throw const ApiFailure(errorCode: 'internal_error');
    }
    parsed[key] = value;
  }
  return Map<String, int>.unmodifiable(parsed);
}
