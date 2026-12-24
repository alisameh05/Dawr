import 'dart:async';

import 'package:dawr/core/domain/command_outcome.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a sent command is unconfirmed when its reply says nothing', () {
    for (final failure in <Object>[
      const ApiFailure(errorCode: 'service_unavailable'),
      const ApiFailure(errorCode: 'internal_error'),
      TimeoutException('no reply'),
      StateError('broken channel'),
    ]) {
      expect(isUnconfirmed(failure), isTrue, reason: '$failure');
    }
  });

  test('a named refusal committed nothing', () {
    for (final code in [
      'conflict_retry',
      'rate_limited',
      'queue_paused',
      'already_in_queue',
      'unauthenticated',
    ]) {
      expect(isUnconfirmed(ApiFailure(errorCode: code)), isFalse, reason: code);
    }
  });
}
