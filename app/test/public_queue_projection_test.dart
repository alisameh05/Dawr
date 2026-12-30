import 'package:dawr/core/domain/ticket_models.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _baseProjectionMap({Object? updatedAt}) => {
  'queueId': 'que_aa11bb22cc33dd44ee55',
  'orgId': 'org_11223344556677889900',
  'orgNameAr': 'شؤون الطلاب',
  'orgNameEn': 'Student Affairs',
  'queueNameAr': 'شباك الشهادات',
  'queueNameEn': 'Certificates Window',
  'status': 'open',
  'sessionId': 'ses_20261217_01',
  'effectiveAvgServiceMinutes': 5.5,
  'capacityCap': 100,
  'countedSessionTickets': 19,
  'waitingTicketIds': ['tkt_1', 'tkt_2'],
  'nowServingNumber': 'A-017',
  'activeTicketStatus': 'serving',
  'updatedAt': updatedAt ?? '2026-12-17T09:36:00Z',
};

void main() {
  group('PublicQueueProjection', () {
    test('defaults alertThreshold to 2 when constructor omits it', () {
      final projection = PublicQueueProjection(
        queueId: 'que_1',
        orgId: 'org_1',
        orgNameAr: null,
        orgNameEn: 'Venue',
        queueNameAr: null,
        queueNameEn: 'Desk',
        status: QueueStatus.closed,
        sessionId: null,
        effectiveAvgServiceMinutes: 5,
        capacityCap: null,
        countedSessionTickets: 0,
        waitingTicketIds: const [],
        nowServingNumber: null,
        activeTicketStatus: null,
        updatedAt: DateTime.utc(2026, 12, 17, 9),
      );

      expect(projection.alertThreshold, defaultAlertThreshold);
      expect(projection.alertThreshold, 2);
    });

    test('decodes a full DB-09 map and ignores unknown keys', () {
      final map =
          _baseProjectionMap(
              updatedAt: DateTime.utc(2026, 12, 17, 9, 36).toLocal(),
            )
            ..['alertThreshold'] = 5
            ..['futureServerField'] = {'nested': true};

      final projection = PublicQueueProjection.fromMap(map);

      expect(projection.queueId, 'que_aa11bb22cc33dd44ee55');
      expect(projection.orgId, 'org_11223344556677889900');
      expect(projection.status, QueueStatus.open);
      expect(projection.effectiveAvgServiceMinutes, 5.5);
      expect(projection.alertThreshold, 5);
      expect(projection.capacityCap, 100);
      expect(projection.countedSessionTickets, 19);
      expect(projection.waitingTicketIds, ['tkt_1', 'tkt_2']);
      expect(
        () => projection.waitingTicketIds.add('tkt_3'),
        throwsUnsupportedError,
      );
      expect(projection.nowServingNumber, 'A-017');
      expect(projection.activeTicketStatus, ActiveTicketStatus.serving);
      expect(projection.updatedAt.isUtc, isTrue);
      expect(projection.updatedAt, DateTime.utc(2026, 12, 17, 9, 36));
    });

    test('accepts integer boundaries 1 and 10 and ISO 8601 updatedAt', () {
      final low = PublicQueueProjection.fromMap(
        _baseProjectionMap()..['alertThreshold'] = 1,
      );
      final high = PublicQueueProjection.fromMap(
        _baseProjectionMap()..['alertThreshold'] = 10,
      );

      expect(low.alertThreshold, 1);
      expect(high.alertThreshold, 10);
      expect(low.updatedAt, DateTime.utc(2026, 12, 17, 9, 36));
    });

    test('defaults alertThreshold to 2 when absent on older docs', () {
      final projection = PublicQueueProjection.fromMap(_baseProjectionMap());
      expect(projection.alertThreshold, 2);
    });

    test('falls back to 2 when alertThreshold is null, out of range, or wrong type', () {
      for (final invalid in <Object?>[null, 0, -3, 11, 2.5, '3', true]) {
        final projection = PublicQueueProjection.fromMap(
          _baseProjectionMap()..['alertThreshold'] = invalid,
        );
        expect(
          projection.alertThreshold,
          2,
          reason: 'invalid alertThreshold: $invalid',
        );
      }
    });

    test('throws FormatException for invalid required fields', () {
      expect(
        () => PublicQueueProjection.fromMap(
          _baseProjectionMap()..['status'] = 'unknown',
        ),
        throwsFormatException,
      );
      expect(
        () => PublicQueueProjection.fromMap(
          _baseProjectionMap()..['effectiveAvgServiceMinutes'] = double.nan,
        ),
        throwsFormatException,
      );
      expect(
        () => PublicQueueProjection.fromMap(
          _baseProjectionMap()..['waitingTicketIds'] = ['ok', 42],
        ),
        throwsFormatException,
      );
      expect(
        () => PublicQueueProjection.fromMap(
          _baseProjectionMap(updatedAt: 'not-a-timestamp'),
        ),
        throwsFormatException,
      );
    });
  });
}
