import 'package:cloud_functions/cloud_functions.dart';
import 'package:dawr/core/data/callable_client.dart';
import 'package:dawr/core/data/firebase_error_mapper.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:flutter_test/flutter_test.dart';

const _validRequestId = '550e8400-e29b-41d4-a716-446655440001';

void main() {
  group('DawrCallableClient', () {
    test(
      'uses 15s default timeout and 30s timeout for API-03 and API-07',
      () async {
        final seenTimeouts = <String, Duration>{};
        final client = DawrCallableClient.fromInvoker((
          name,
          data,
          timeout,
        ) async {
          seenTimeouts[name] = timeout;
          return {'ok': true};
        });

        await client.call('registerUser');
        await client.call('updateUserProfile');
        await client.call('deleteAccount');
        await client.call('createStaffInvite');

        expect(seenTimeouts, {
          'registerUser': const Duration(seconds: 15),
          'updateUserProfile': const Duration(seconds: 15),
          'deleteAccount': const Duration(seconds: 30),
          'createStaffInvite': const Duration(seconds: 30),
        });
      },
    );

    test('forwards valid lowercase UUID v4 requestId unchanged and rejects invalid ones', () async {
      Map<String, Object?>? sent;
      final client = DawrCallableClient.fromInvoker((
        name,
        data,
        timeout,
      ) async {
        sent = data;
        return {'ok': true};
      });

      await client.call(
        'createOrganization',
        data: const {'nameEn': 'Nile Clinic'},
        requestId: _validRequestId,
      );
      expect(sent, {'nameEn': 'Nile Clinic', 'requestId': _validRequestId});

      for (final badId in ['not-a-uuid', _validRequestId.toUpperCase()]) {
        await expectLater(
          () => client.call('createOrganization', requestId: badId),
          throwsA(
            isA<ApiFailure>()
                .having((e) => e.errorCode, 'code', 'invalid_input')
                .having((e) => e.params['field'], 'field', 'requestId'),
          ),
        );
      }

      await expectLater(
        () => client.call(
          'createOrganization',
          data: const {'requestId': '550e8400-e29b-41d4-a716-446655440099'},
          requestId: _validRequestId,
        ),
        throwsA(
          isA<ApiFailure>()
              .having((e) => e.errorCode, 'code', 'invalid_input')
              .having((e) => e.params['field'], 'field', 'requestId'),
        ),
      );
    });

    test('parses FirebaseFunctionsException ErrorDetails and filters unsafe params', () async {
      final client = DawrCallableClient.fromInvoker((
        name,
        data,
        timeout,
      ) async {
        throw FirebaseFunctionsException(
          code: 'failed-precondition',
          message: 'Internal English debug text must not leak',
          details: <Object?, Object?>{
            'errorCode': 'rejoin_cooldown_active',
            'params': <Object?, Object?>{
              'retryAfterSeconds': 240,
              'nested': {'ignored': true},
            },
          },
        );
      });

      await expectLater(
        () => client.call('joinQueue'),
        throwsA(
          isA<ApiFailure>()
              .having((e) => e.errorCode, 'code', 'rejoin_cooldown_active')
              .having((e) => e.params, 'params', {'retryAfterSeconds': 240}),
        ),
      );
    });

    test('falls back to gRPC mapping when details are missing or unknown', () {
      expect(
        mapFunctionsErrorPayload(
          code: 'unauthenticated',
          details: const {'errorCode': 'some_future_unknown_code'},
        ).errorCode,
        'unauthenticated',
      );
      expect(
        mapFunctionsErrorPayload(code: 'permission-denied').errorCode,
        'forbidden_org_access',
      );
      expect(
        mapFunctionsErrorPayload(code: 'invalid-argument').errorCode,
        'invalid_input',
      );
      expect(
        mapFunctionsErrorPayload(code: 'not-found').errorCode,
        'not_found',
      );
      expect(
        mapFunctionsErrorPayload(code: 'aborted').errorCode,
        'conflict_retry',
      );
      expect(
        mapFunctionsErrorPayload(code: 'resource-exhausted').errorCode,
        'rate_limited',
      );
      expect(
        mapFunctionsErrorPayload(code: 'unavailable').errorCode,
        'service_unavailable',
      );
      expect(
        mapFunctionsErrorPayload(code: 'deadline-exceeded').errorCode,
        'service_unavailable',
      );
      expect(
        mapFunctionsErrorPayload(code: 'internal').errorCode,
        'internal_error',
      );
    });

    test(
      'maps timeouts and unexpected exceptions without leaking raw text',
      () async {
        final slowClient = DawrCallableClient.fromInvoker((
          name,
          data,
          timeout,
        ) async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          return {'ok': true};
        });
        await expectLater(
          () => slowClient.call(
            'updateUserProfile',
            timeout: const Duration(milliseconds: 10),
          ),
          throwsA(
            isA<ApiFailure>()
                .having((e) => e.errorCode, 'code', 'service_unavailable')
                .having((e) => e.params, 'params', isEmpty),
          ),
        );

        final crashingClient = DawrCallableClient.fromInvoker((
          name,
          data,
          timeout,
        ) async {
          throw StateError('secret stack detail');
        });
        await expectLater(
          () => crashingClient.call('updateUserProfile'),
          throwsA(
            isA<ApiFailure>()
                .having((e) => e.errorCode, 'code', 'internal_error')
                .having((e) => e.params, 'params', isEmpty),
          ),
        );
      },
    );

    test('normalizes platform maps and preserves unknown fields for callers to ignore', () async {
      final client = DawrCallableClient.fromInvoker((
        name,
        data,
        timeout,
      ) async {
        return <Object?, Object?>{
          'user': <Object?, Object?>{
            'uid': 'usr_1',
            'futureNested': <Object?, Object?>{'x': 1},
          },
          'futureField': 'ignored',
        };
      });

      final response = await client.call('updateUserProfile');
      expect(response['user'], isA<Map<String, Object?>>());
      expect((response['user']! as Map<String, Object?>)['uid'], 'usr_1');
      expect(response['futureField'], 'ignored');
    });

    test(
      'fails immediately while offline and never replays on reconnect',
      () async {
        var offline = true;
        var invocations = 0;
        final client = DawrCallableClient.fromInvoker((
          name,
          data,
          timeout,
        ) async {
          invocations++;
          return {'ok': true};
        }, isOffline: () => offline);

        await expectLater(
          () =>
              client.call('updateUserProfile', data: const {'language': 'en'}),
          throwsA(
            isA<ApiFailure>().having(
              (e) => e.errorCode,
              'code',
              'service_unavailable',
            ),
          ),
        );
        expect(invocations, 0);

        offline = false;
        await pumpEventQueue();
        expect(invocations, 0);
      },
    );

    test('maps Firestore errors respecting userProfileScope', () {
      expect(
        mapFirestoreErrorCode(
          'permission-denied',
          userProfileScope: true,
        ).errorCode,
        'forbidden_role',
      );
      expect(
        mapFirestoreErrorCode('permission-denied').errorCode,
        'forbidden_org_access',
      );
      expect(
        mapFirestoreErrorCode('unauthenticated').errorCode,
        'unauthenticated',
      );
      expect(
        mapFirestoreErrorCode('unavailable').errorCode,
        'service_unavailable',
      );
      expect(mapFirestoreErrorCode('not-found').errorCode, 'not_found');
    });
  });
}
