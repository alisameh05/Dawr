import 'package:dawr/core/domain/error_presenter.dart';

/// Whether [failure] leaves it unknown if the command took effect: the reply
/// was `service_unavailable`, `internal_error` or nothing the API defines.
///
/// Only meaningful for a command that was already sent. Never retry it
/// automatically; first offer a check of the current state. Any other typed
/// failure, `conflict_retry` included, committed nothing, so the person may
/// retry it themselves.
bool isUnconfirmed(Object failure) => switch (failure) {
  ApiFailure(:final errorCode) =>
    errorCode == 'service_unavailable' || errorCode == 'internal_error',
  _ => true,
};
