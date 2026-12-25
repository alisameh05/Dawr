import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/domain/join_block.dart';
import 'package:dawr/features/customer_ticket/presentation/join_rate_limits.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_providers.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What the preview of one code shows. Sealed, so a new state cannot be left
/// out of the screen.
sealed class JoinPreviewState {
  const JoinPreviewState();
}

/// Nothing has been sent: the app was offline when the preview opened.
final class PreviewUnchecked extends JoinPreviewState {
  const PreviewUnchecked();
}

final class CheckingQueue extends JoinPreviewState {
  const CheckingQueue();
}

/// Lookup is held back until its rate limit ends.
final class LookupLimited extends JoinPreviewState {
  const LookupLimited();
}

final class LookupFailed extends JoinPreviewState {
  const LookupFailed(this.error);

  final Object error;
}

final class PreviewReady extends JoinPreviewState {
  const PreviewReady(this.preview, {this.joining = false, this.failure});

  final QueuePreview preview;
  final bool joining;

  /// A join that committed nothing, shown next to the button.
  final ApiFailure? failure;
}

final class PreviewBlocked extends JoinPreviewState {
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

/// Why checking again after an unconfirmed join said nothing.
enum RecheckProblem { failed, limited }

/// The join was sent and the reply says nothing about what happened. Only a
/// lookup that answers leaves this state: until then the Customer may hold a
/// Ticket, and has to go on being told so.
final class JoinUnconfirmed extends JoinPreviewState {
  const JoinUnconfirmed({this.checking = false, this.problem});

  final bool checking;
  final RecheckProblem? problem;
}

final class JoinSignedOut extends JoinPreviewState {
  const JoinSignedOut();
}

final class JoinConfirmed extends JoinPreviewState {
  const JoinConfirmed(this.preview, this.ticketId);

  final QueuePreview preview;
  final String ticketId;
}

/// The answer to a join, for a Customer who is no longer looking at its
/// preview: the [ticket] that was issued, or the [failure].
typedef UnseenJoin = void Function(Ticket? ticket, Object? failure);

typedef JoinPreviewKey = ({
  CustomerTicketRepository repository,
  String codeOrUrl,
});

/// One lookup when the preview opens, and after that only what the Customer
/// asks for.
final joinPreviewProvider = NotifierProvider.autoDispose
    .family<JoinPreviewNotifier, JoinPreviewState, JoinPreviewKey>(
      JoinPreviewNotifier.new,
    );

final class JoinPreviewNotifier extends Notifier<JoinPreviewState> {
  JoinPreviewNotifier(this.key);

  final JoinPreviewKey key;

  bool _checking = false;

  /// Set by the screen showing this preview: whether the Customer is still on
  /// it.
  bool Function()? isShowing;

  JoinRateLimits get _limits =>
      ref.read(joinRateLimitsProvider(key.repository).notifier);

  @override
  JoinPreviewState build() {
    scheduleMicrotask(() {
      if (ref.mounted) unawaited(check());
    });
    return const CheckingQueue();
  }

  /// Looks the Queue up (API-15), which changes nothing.
  Future<void> check() async {
    if (_checking) return;
    final unconfirmed = state is JoinUnconfirmed;
    if (ref.read(offlineGuardProvider).isOffline) {
      if (state is CheckingQueue) state = const PreviewUnchecked();
      return;
    }
    // Read first: the limit outlives this screen.
    final limits = _limits;
    if (limits.lookupWait > Duration.zero) {
      state = unconfirmed
          ? const JoinUnconfirmed(problem: RecheckProblem.limited)
          : const LookupLimited();
      return;
    }
    _checking = true;
    state = unconfirmed
        ? const JoinUnconfirmed(checking: true)
        : const CheckingQueue();
    limits.sendingLookup();
    JoinPreviewState next;
    try {
      final preview = await key.repository.lookupQueue(key.codeOrUrl);
      final block = blockFromPreview(preview);
      next = block == null
          ? PreviewReady(preview)
          : PreviewBlocked(preview, block);
    } catch (error) {
      final limited = limits.recordLookup(error);
      next = switch (error) {
        ApiFailure(errorCode: 'unauthenticated') when unconfirmed =>
          const JoinSignedOut(),
        _ when unconfirmed => JoinUnconfirmed(
          problem: limited ? RecheckProblem.limited : RecheckProblem.failed,
        ),
        _ => limited ? const LookupLimited() : LookupFailed(error),
      };
    }
    _checking = false;
    if (ref.mounted) state = next;
  }

  String? get _customer => switch (ref.read(sessionStateProvider)) {
    SessionCustomer(:final user) => user.uid,
    _ => null,
  };

  /// Sends the join (API-16) once, now or not at all. [onUnseen] is told the
  /// answer if no screen is showing it by then.
  Future<void> join({required UnseenJoin onUnseen}) async {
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
    final customer = _customer;
    final session = ref.read(ticketSessionProvider(key.repository).notifier);
    final clock = ref.read(clockProvider);
    limits.sendingJoin();
    JoinPreviewState next;
    Ticket? ticket;
    Object? failure;
    try {
      ticket = await key.repository.joinQueue(key.codeOrUrl);
      session.recordJoin(ticket);
      next = JoinConfirmed(preview, ticket.ticketId);
    } catch (error) {
      failure = error;
      limits.recordJoin(error);
      next = await _refused(preview, error, clock);
    }
    if (ref.mounted) {
      // Asked before the state changes, as a confirmed join then navigates.
      final seen = isShowing?.call() ?? false;
      final signedOut = next is JoinSignedOut || _customer != customer;
      state = next;
      if (!seen && !signedOut) onUnseen(ticket, failure);
    }
    pending.close();
  }

  Future<JoinPreviewState> _refused(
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
  /// read once, from the server: a cached one may still say Open. Without an
  /// answer it is told as Closed.
  Future<QueueStatus> _closedOrDraining(String queueId) async {
    try {
      final queue = await key.repository
          .watchPublicQueueProjection(queueId)
          .where((queue) => !queue.isFromCache)
          .timeout(serverReadWait)
          .first;
      return queue.data.status == QueueStatus.draining
          ? QueueStatus.draining
          : QueueStatus.closed;
    } catch (_) {
      return QueueStatus.closed;
    }
  }
}
