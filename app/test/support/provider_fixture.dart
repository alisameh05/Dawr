import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/features/organization/domain/organization_repository.dart';
import 'package:dawr/features/queue_ops/domain/queue_ops_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// One signed-in caller: the repositories a Service Provider (or, for role
/// checks, a Customer) holds, bound to a single account.
typedef ProviderSession = ({
  String uid,
  OrganizationRepository organization,
  QueueOpsRepository queueOps,
});

/// Shared fixture for the Organization and Queue Ops repository contracts.
///
/// SPEC-4.1 supplies the same shape over the Firebase emulators: real sign-ins
/// replace the fake accounts, and the clock hooks drive server time.
typedef ProviderFixture = ({
  /// Registers a new Service Provider with no Organization.
  ///
  /// `reauthAge` is how long ago the account last authenticated.
  Future<ProviderSession> Function({bool emailVerified, Duration reauthAge})
  createProvider,

  /// Registers a Customer account; provider operations must reject it.
  Future<ProviderSession> Function() createCustomerCaller,

  /// Registers a Customer able to join Queues by code.
  Future<CustomerTicketRepository> Function() createCustomer,

  /// Makes the simulated invite email gateway accept (true) or fail (false).
  Future<void> Function(bool delivers) setInviteEmailDelivery,

  /// Moves time forward and runs due timers.
  Future<void> Function(Duration) advanceClock,
  Future<void> Function() dispose,
});

/// Lowercase UUID v4 for request [n].
String requestId(int n) =>
    '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';

/// Runs [action] and returns the API.md failure it throws.
Future<ApiFailure> captureApiFailure(Future<Object?> Function() action) async {
  try {
    await action();
  } on ApiFailure catch (failure) {
    return failure;
  }
  fail('Expected an ApiFailure but the call succeeded.');
}

/// Expects [action] to fail with the API.md [errorCode].
Future<void> expectApiFailure(
  Future<Object?> Function() action,
  String errorCode, {
  Map<String, Object?>? params,
}) async {
  final failure = await captureApiFailure(action);
  expect(failure.errorCode, errorCode);
  if (params != null) {
    expect(failure.params, params);
  }
}

/// Expects [stream] to fail with the API.md [errorCode].
Future<void> expectStreamFailure(Stream<Object?> stream, String errorCode) =>
    expectLater(
      stream,
      emitsError(
        isA<ApiFailure>().having((e) => e.errorCode, 'errorCode', errorCode),
      ),
    );
