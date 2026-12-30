import 'package:cloud_functions/cloud_functions.dart';
import 'package:dawr/core/data/firebase_error_mapper.dart';
import 'package:dawr/core/data/wire_json.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/core/domain/request_id.dart';
import 'package:dawr/core/domain/runtime_config.dart';

/// Low-level invocation seam allowing deterministic unit tests of timeout,
/// `requestId` forwarding, error mapping, and offline rejection.
typedef CallableInvoker = Future<Object?> Function(
  String name,
  Map<String, Object?> data,
  Duration timeout,
);

/// Shared `europe-west3` Callable Cloud Functions client (AD-01, API.md).
///
/// Enforces configured timeouts (`15s` default, `30s` for `API-03` and
/// `API-07`), validates and forwards lowercase UUID v4 `requestId` values
/// unchanged, maps `FirebaseFunctionsException` into canonical [ApiFailure]s,
/// never exposes raw exception text, and never queues offline mutations.
final class DawrCallableClient {
  DawrCallableClient({
    required FirebaseFunctions functions,
    bool Function()? isOffline,
  }) : this.fromInvoker(_firebaseInvoker(functions), isOffline: isOffline);

  DawrCallableClient.fromInvoker(this._invoker, {this._isOffline});

  /// Default timeout for Command API Callables (`API.md` Reliability).
  static const Duration defaultTimeout = Duration(seconds: 15);

  /// Extended timeout for `API-03` (`deleteAccount`) and `API-07`
  /// (`createStaffInvite`) (`API.md` Reliability).
  static const Duration extendedTimeout = Duration(seconds: 30);

  /// Operations that use [extendedTimeout].
  static const Set<String> extendedTimeoutOperations = {
    'deleteAccount',
    'createStaffInvite',
  };

  /// Deployment region matching `firebase.json` and `functions/src/index.ts`.
  static const String region = DawrEmulatorConfig.region;

  final CallableInvoker _invoker;
  final bool Function()? _isOffline;

  /// Resolves the SDK timeout for [name].
  static Duration timeoutFor(String name, {Duration? override}) {
    if (override != null) return override;
    return extendedTimeoutOperations.contains(name)
        ? extendedTimeout
        : defaultTimeout;
  }

  /// Invokes Callable [name] and returns the normalized JSON response map.
  ///
  /// Unknown response keys remain harmlessly ignored by callers. Never retries
  /// or queues failed/offline calls for replay (`TR-06`).
  Future<Map<String, Object?>> call(
    String name, {
    Map<String, Object?> data = const {},
    String? requestId,
    Duration? timeout,
  }) async {
    if (_isOffline?.call() ?? false) {
      throw const ApiFailure(errorCode: 'service_unavailable');
    }

    final payload = Map<String, Object?>.from(data);
    if (requestId != null) {
      if (!isUuidV4(requestId)) {
        throw const ApiFailure(
          errorCode: 'invalid_input',
          params: {'field': 'requestId'},
        );
      }
      final existing = payload['requestId'];
      if (existing != null && existing != requestId) {
        throw const ApiFailure(
          errorCode: 'invalid_input',
          params: {'field': 'requestId'},
        );
      }
      payload['requestId'] = requestId;
    }

    final effectiveTimeout = timeoutFor(name, override: timeout);
    try {
      final result = await _invoker(
        name,
        payload,
        effectiveTimeout,
      ).timeout(effectiveTimeout);
      return normalizeWireMap(result);
    } on ApiFailure {
      rethrow;
    } catch (error) {
      throw mapGenericCallableError(error);
    }
  }

  static CallableInvoker _firebaseInvoker(FirebaseFunctions functions) {
    return (name, data, timeout) async {
      final callable = functions.httpsCallable(
        name,
        options: HttpsCallableOptions(timeout: timeout),
      );
      final response = await callable.call<Object?>(data);
      return response.data;
    };
  }
}
