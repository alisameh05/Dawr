import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Until when lookup and join are refused. API.md Reliability counts them in
/// separate windows.
typedef RateLimitDeadlines = ({DateTime? lookup, DateTime? join});

/// Kept outside the screens, so that leaving one does not unlock its submit
/// button. Each sign-in has its own repository, and so starts unlimited. The
/// Ticket session keeps it for as long as that sign-in lasts.
final joinRateLimitsProvider = NotifierProvider.autoDispose
    .family<JoinRateLimits, RateLimitDeadlines, CustomerTicketRepository>(
      JoinRateLimits.new,
    );

final class JoinRateLimits extends Notifier<RateLimitDeadlines> {
  JoinRateLimits(this.repository);

  final CustomerTicketRepository repository;

  @override
  RateLimitDeadlines build() => (lookup: null, join: null);

  // Signing out disposes this, and a command may still be answered afterwards,
  // so every method asks whether it is still mounted.

  Duration get lookupWait => ref.mounted
      ? timeLeft(state.lookup, ref.read(clockProvider))
      : Duration.zero;
  Duration get joinWait => ref.mounted
      ? timeLeft(state.join, ref.read(clockProvider))
      : Duration.zero;

  /// A deadline stays after it has passed, so that its end can be told, until
  /// the next command of its kind is sent. A lookup opens a new preview, which
  /// has no ended join limit to tell of.
  void sendingLookup() {
    if (!ref.mounted) return;
    state = (lookup: null, join: joinWait > Duration.zero ? state.join : null);
  }

  void sendingJoin() {
    if (!ref.mounted) return;
    state = (lookup: state.lookup, join: null);
  }

  /// Holds lookup back if [failure] is its rate limit, and says whether it is.
  bool recordLookup(Object failure) {
    final wait = _retryAfter(failure);
    if (wait != null && ref.mounted) {
      state = (lookup: _deadline(wait), join: state.join);
    }
    return wait != null;
  }

  /// Holds join back the same way.
  void recordJoin(Object failure) {
    if (!ref.mounted) return;
    if (_retryAfter(failure) case final wait?) {
      state = (lookup: state.lookup, join: _deadline(wait));
    }
  }

  Duration? _retryAfter(Object failure) => switch (failure) {
    ApiFailure(
      errorCode: 'rate_limited',
      params: {'retryAfterSeconds': final int seconds},
    )
        when seconds > 0 =>
      Duration(seconds: seconds),
    _ => null,
  };

  DateTime _deadline(Duration wait) => ref.read(clockProvider).now().add(wait);
}

/// What is left of a countdown to [deadline], never below zero.
Duration timeLeft(DateTime? deadline, Clock clock) {
  final left = deadline?.difference(clock.now()) ?? Duration.zero;
  return left.isNegative ? Duration.zero : left;
}
