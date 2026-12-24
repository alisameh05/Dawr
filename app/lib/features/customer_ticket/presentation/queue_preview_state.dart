import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/domain/join_block.dart';
import 'package:dawr/features/customer_ticket/presentation/join_rate_limits.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What the preview of one code shows. Sealed, so a new state cannot be left
/// out of the screen.
sealed class QueuePreviewState {
  const QueuePreviewState();
}

/// Nothing has been sent: the app was offline when the preview opened.
final class PreviewUnchecked extends QueuePreviewState {
  const PreviewUnchecked();
}

final class CheckingQueue extends QueuePreviewState {
  const CheckingQueue();
}

final class LookupFailed extends QueuePreviewState {
  const LookupFailed(this.error);

  final Object error;
}

final class PreviewReady extends QueuePreviewState {
  const PreviewReady(this.preview, {this.joining = false, this.failure});

  final QueuePreview preview;
  final bool joining;

  /// A join that committed nothing, shown next to the button.
  final ApiFailure? failure;
}

final class PreviewBlocked extends QueuePreviewState {
  const PreviewBlocked(
    this.preview,
    this.block, {
    this.atJoin = false,
    this.rejoinAt,
  });

  final QueuePreview preview;
  final JoinBlock block;

  /// The join was refused, so what [preview] counted is out of date.
  final bool atJoin;

  /// When a [RejoinCooldown] ends.
  final DateTime? rejoinAt;
}

/// The join was sent and the reply says nothing about what happened.
final class JoinUnconfirmed extends QueuePreviewState {
  const JoinUnconfirmed();
}

final class JoinSignedOut extends QueuePreviewState {
  const JoinSignedOut();
}

final class JoinConfirmed extends QueuePreviewState {
  const JoinConfirmed(this.preview, this.ticketId);

  final QueuePreview preview;
  final String ticketId;
}

typedef QueuePreviewKey = ({
  CustomerTicketRepository repository,
  String codeOrUrl,
});

/// One lookup when the preview opens, and after that only what the Customer
/// asks for.
final queuePreviewProvider = NotifierProvider.autoDispose
    .family<QueuePreviewNotifier, QueuePreviewState, QueuePreviewKey>(
      QueuePreviewNotifier.new,
    );

final class QueuePreviewNotifier extends Notifier<QueuePreviewState> {
  QueuePreviewNotifier(this.key);

  final QueuePreviewKey key;

  bool _checking = false;

  JoinRateLimits get _limits =>
      ref.read(joinRateLimitsProvider(key.repository).notifier);

  @override
  QueuePreviewState build() {
    scheduleMicrotask(() {
      if (ref.mounted) unawaited(check());
    });
    return const CheckingQueue();
  }

  /// Looks the Queue up (API-15), which changes nothing.
  Future<void> check() async {
    if (_checking) return;
    if (ref.read(offlineGuardProvider).isOffline) {
      if (state is CheckingQueue) state = const PreviewUnchecked();
      return;
    }
    // Read first: the limit outlives this screen.
    final limits = _limits;
    if (limits.lookupWait > Duration.zero) {
      state = const LookupFailed(ApiFailure(errorCode: 'rate_limited'));
      return;
    }
    _checking = true;
    state = const CheckingQueue();
    QueuePreviewState next;
    try {
      final preview = await key.repository.lookupQueue(key.codeOrUrl);
      final block = blockFromPreview(preview);
      next = block == null
          ? PreviewReady(preview)
          : PreviewBlocked(preview, block);
    } catch (error) {
      limits.recordLookup(error);
      next = LookupFailed(error);
    }
    _checking = false;
    if (ref.mounted) state = next;
  }

  /// Sends the join (API-16) once, now or not at all.
  Future<void> join() async {
    final ready = state;
    if (ready is! PreviewReady || ready.joining) return;
    final limits = _limits;
    // Read right before sending, so that a tap is never replayed later.
    if (!ref.read(offlineGuardProvider).canMutate ||
        limits.joinWait > Duration.zero) {
      return;
    }
    final preview = ready.preview;
    state = PreviewReady(preview, joining: true);
    // Back and forward again must find this join, not a fresh Join button.
    final pending = ref.keepAlive();
    // Read first: signing out can end this before the answer arrives.
    final session = ref.read(ticketSessionProvider(key.repository).notifier);
    final clock = ref.read(clockProvider);
    QueuePreviewState next;
    try {
      final ticket = await key.repository.joinQueue(key.codeOrUrl);
      session.recordJoin(ticket);
      next = JoinConfirmed(preview, ticket.ticketId);
    } catch (error) {
      limits.recordJoin(error);
      next = await _refused(preview, error, clock);
    }
    if (ref.mounted) state = next;
    pending.close();
  }

  Future<QueuePreviewState> _refused(
    QueuePreview preview,
    Object error,
    Clock clock,
  ) async {
    if (isUnconfirmed(error)) return const JoinUnconfirmed();
    final failure = error as ApiFailure;
    if (failure.errorCode == 'unauthenticated') return const JoinSignedOut();
    var block = blockFromFailure(failure);
    if (block == null) {
      // A rate limit is told by its countdown instead.
      final counted = ref.mounted && _limits.joinWait > Duration.zero;
      return PreviewReady(preview, failure: counted ? null : failure);
    }
    if (block case QueueNotOpen(status: QueueStatus.closed)) {
      block = QueueNotOpen(await _closedOrDraining(preview.queueId));
    }
    return PreviewBlocked(
      preview,
      block,
      atJoin: true,
      rejoinAt: switch (block) {
        RejoinCooldown(:final wait) => clock.now().add(wait),
        _ => null,
      },
    );
  }

  /// `queue_closed` does not say which of the two it is, so the public Queue is
  /// read once. Without an answer it is told as Closed.
  Future<QueueStatus> _closedOrDraining(String queueId) async {
    try {
      final queue = await key.repository
          .watchPublicQueueProjection(queueId)
          .timeout(const Duration(seconds: 3))
          .first;
      return queue.data.status == QueueStatus.draining
          ? QueueStatus.draining
          : QueueStatus.closed;
    } catch (_) {
      return QueueStatus.closed;
    }
  }
}
