import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Until when lookup and join are refused. API.md Reliability counts them in
/// separate windows.
typedef RateLimitDeadlines = ({DateTime? lookup, DateTime? join});

/// Kept outside the screens, so that leaving one does not unlock its submit
/// button. Each sign-in has its own repository, and so starts unlimited.
final joinRateLimitsProvider =
    NotifierProvider.family<
      JoinRateLimits,
      RateLimitDeadlines,
      CustomerTicketRepository
    >(JoinRateLimits.new);

final class JoinRateLimits extends Notifier<RateLimitDeadlines> {
  JoinRateLimits(this.repository);

  final CustomerTicketRepository repository;

  @override
  RateLimitDeadlines build() => (lookup: null, join: null);

  Duration get lookupWait => timeLeft(state.lookup, ref.read(clockProvider));
  Duration get joinWait => timeLeft(state.join, ref.read(clockProvider));

  /// Holds lookup back if [failure] is its rate limit.
  void recordLookup(Object failure) {
    if (_deadline(failure) case final until?) {
      state = (lookup: until, join: state.join);
    }
  }

  /// The same for join.
  void recordJoin(Object failure) {
    if (_deadline(failure) case final until?) {
      state = (lookup: state.lookup, join: until);
    }
  }

  DateTime? _deadline(Object failure) => switch (failure) {
    ApiFailure(
      errorCode: 'rate_limited',
      params: {'retryAfterSeconds': final int seconds},
    )
        when seconds > 0 =>
      ref.read(clockProvider).now().add(Duration(seconds: seconds)),
    _ => null,
  };
}

/// What is left of a countdown to [deadline], never below zero.
Duration timeLeft(DateTime? deadline, Clock clock) {
  final left = deadline?.difference(clock.now()) ?? Duration.zero;
  return left.isNegative ? Duration.zero : left;
}
