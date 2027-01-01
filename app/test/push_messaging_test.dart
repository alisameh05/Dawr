import 'package:dawr/core/domain/push_messaging.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('channel ID matches backend Notification Dispatcher contract', () {
    expect(fcmNotificationChannelId, 'dawr_queue_alerts');
  });

  group('extractPushTicketId', () {
    test('returns trimmed safe ticket IDs', () {
      expect(extractPushTicketId({'ticketId': 'tkt_123-abc'}), 'tkt_123-abc');
      expect(extractPushTicketId({'ticketId': '  ticket.42  '}), 'ticket.42');
    });

    test('rejects missing, empty, or path-unsafe values', () {
      for (final data in <Map<String, Object?>>[
        {},
        {'ticketId': null},
        {'ticketId': 42},
        {'ticketId': ''},
        {'ticketId': '   '},
        {'ticketId': '../admin/overview'},
        {'ticketId': 'a/b'},
        {'ticketId': r'a\b'},
        {'ticketId': 't1?x=1'},
        {'ticketId': 't1#frag'},
        {'ticketId': '.hidden'},
        {'ticketId': 'has space'},
      ]) {
        expect(extractPushTicketId(data), isNull, reason: 'data=$data');
      }
    });
  });

  group('parsePushAlertPayload', () {
    test('parses EV-04 turn_called with ISO UTC graceExpiresAt', () {
      final parsed = parsePushAlertPayload({
        'eventType': 'turn_called',
        'eventId': '11111111-1111-4111-8111-111111111111',
        'ticketId': 't1',
        'queueId': 'q1',
        'ticketNumber': 'A-012',
        'graceExpiresAt': '2026-12-30T10:15:00Z',
      });
      expect(parsed, isNotNull);
      expect(parsed!.eventType, PushAlertEventType.turnCalled);
      expect(parsed.eventId, '11111111-1111-4111-8111-111111111111');
      expect(parsed.ticketId, 't1');
      expect(parsed.queueId, 'q1');
      expect(parsed.ticketNumber, 'A-012');
      expect(parsed.graceExpiresAt, DateTime.utc(2026, 12, 30, 10, 15));
      expect(parsed.closeReason, isNull);
    });

    test(
      'parses EV-07 queue_closed_canceled only for valid closure reasons',
      () {
        for (final (wire, expected) in [
          ('manual_close', QueueCloseReason.manualClose),
          ('midnight_reset', QueueCloseReason.midnightReset),
        ]) {
          final parsed = parsePushAlertPayload({
            'eventType': 'queue_closed_canceled',
            'eventId': 'evt-$wire',
            'ticketId': 't1',
            'reason': wire,
          });
          expect(parsed?.eventType, PushAlertEventType.queueClosedCanceled);
          expect(parsed?.closeReason, expected);
        }

        expect(
          parsePushAlertPayload({
            'eventType': 'queue_closed_canceled',
            'eventId': 'evt-missing',
            'ticketId': 't1',
          }),
          isNull,
        );
        expect(
          parsePushAlertPayload({
            'eventType': 'queue_closed_canceled',
            'eventId': 'evt-unknown',
            'ticketId': 't1',
            'reason': 'customer_left',
          }),
          isNull,
        );
      },
    );

    test('rejects unknown event types or missing required fields', () {
      expect(
        parsePushAlertPayload({
          'eventType': 'other',
          'eventId': 'e1',
          'ticketId': 't1',
        }),
        isNull,
      );
      expect(
        parsePushAlertPayload({
          'eventType': 'turn_approaching',
          'eventId': '',
          'ticketId': 't1',
        }),
        isNull,
      );
      expect(
        parsePushAlertPayload({
          'eventType': 'ticket_missed',
          'eventId': 'e1',
          'ticketId': 'a/b',
        }),
        isNull,
      );
    });
  });

  group('isPermanentPushFailureCode', () {
    test(
      'distinguishes permanent Play Services failures from transient ones',
      () {
        expect(
          isPermanentPushFailureCode('MISSING_INSTANCEID_SERVICE'),
          isTrue,
        );
        expect(isPermanentPushFailureCode('SERVICE_MISSING'), isTrue);
        expect(isPermanentPushFailureCode('play-services-unavailable'), isTrue);
        expect(isPermanentPushFailureCode('unsupported'), isTrue);

        expect(isPermanentPushFailureCode('network-request-failed'), isFalse);
        expect(isPermanentPushFailureCode('service_not_available'), isFalse);
        expect(isPermanentPushFailureCode('unavailable'), isFalse);
        expect(isPermanentPushFailureCode(null), isFalse);
      },
    );
  });
}
