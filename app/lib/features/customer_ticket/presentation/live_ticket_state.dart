import 'package:dawr/core/core.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/domain/leave_status.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_providers.dart';
import 'package:dawr/features/customer_ticket/presentation/ticket_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

/// Whether any of [reads] was refused because the Customer is signed out.
bool isSessionExpired(Iterable<AsyncValue<Object?>> reads) =>
    reads.any((read) => isSignedOut(read.error));

bool isSignedOut(Object? error) => switch (error) {
  ApiFailure(errorCode: 'unauthenticated') => true,
  _ => false,
};

/// What the Live Ticket of one Ticket ID shows. Sealed, so a new state cannot
/// be left out of the screen.
sealed class LiveTicketState {
  const LiveTicketState();
}

final class CheckingTicket extends LiveTicketState {
  const CheckingTicket();
}

final class LiveTicketPass extends LiveTicketState {
  const LiveTicketPass(this.ticket, this.projection, {this.setback});

  final Ticket ticket;

  /// Null until the Queue has been read; the pass then has no metrics.
  final PublicQueueProjection? projection;

  /// Why the Customer's last try to leave changed nothing.
  final LeaveSetback? setback;
}

/// The Ticket is over, as the session saw or History says.
final class EndedTicket extends LiveTicketState {
  const EndedTicket(this.ending, {required this.projection});

  final TicketFinalization ending;

  /// For the ribbon only; null when the Queue is unread.
  final PublicQueueProjection? projection;
}

/// The Customer asked to leave, and that is what there is to say.
final class LeavingTicket extends LiveTicketState {
  const LeavingTicket(this.leave);

  final LeaveStage leave;
}

/// Neither active nor on the first History page: unknown, another Customer's or
/// too old. The three read the same.
final class UnavailableTicket extends LiveTicketState {
  const UnavailableTicket();
}

/// Offline with nothing cached about this Ticket.
final class NoSavedTicket extends LiveTicketState {
  const NoSavedTicket();
}

final class ExpiredSession extends LiveTicketState {
  const ExpiredSession();
}

/// A read failed; invalidating [read] retries it.
final class FailedTicketRead extends LiveTicketState {
  const FailedTicketRead(this.error, this.read);

  final Object error;
  final ProviderOrFamily read;
}

typedef LiveTicketKey = ({
  CustomerTicketRepository repository,
  String ticketId,
});

/// Looks in the most recent History page only, so that a link cannot make the
/// app read every page. Disposed whenever the Ticket is active again, so a
/// recalled Ticket's next ending is read afresh.
final _endedTicketProvider = FutureProvider.autoDispose
    .family<
      ({Ticket? ticket, bool canceledByClosure, bool online}),
      LiveTicketKey
    >((ref, key) async {
      // "Not found" while offline proves nothing, and a recall made during the
      // outage can undo a Missed ending: ask again on reconnecting.
      var settled = false;
      ref.listen(offlineGuardProvider.select((status) => status.isOffline), (
        before,
        offline,
      ) {
        if (before == true && !offline && !settled) ref.invalidateSelf();
      });
      final found = await findFinalizedTicket(
        key.repository,
        key.ticketId,
        readOn: () => false,
      );
      final ticket = found?.ticket;
      final online = ref.mounted && !ref.read(offlineGuardProvider).isOffline;
      settled = ticket == null ? online : !ticket.status.canBeRecalled;
      return (
        ticket: ticket,
        canceledByClosure: found?.canceledByClosure ?? false,
        online: online,
      );
    }, retry: (_, _) => null);

final liveTicketProvider = Provider.autoDispose
    .family<LiveTicketState, LiveTicketKey>((ref, key) {
      // Ahead of every read, so that a failed one cannot hide a receipt.
      final leave = ref.watch(
        ticketSessionProvider(key.repository)
            .select((session) => session.leaves[key.ticketId]),
      );
      switch (leave) {
        // Only signing in helps, and the pass has no way to.
        case LeaveUnconfirmed(:final failure) when isSignedOut(failure):
        case LeaveRefused(:final failure) when isSignedOut(failure):
          return const ExpiredSession();
        case final LeaveStage stage:
          return LeavingTicket(stage);
        // The Ticket itself is still what there is to show.
        case null || LeaveSetback():
          break;
      }

      final active = ref.watch(activeTicketsProvider(key.repository));
      final offline = ref.watch(
        offlineGuardProvider.select((status) => status.isOffline),
      );
      // Waiting on a read: offline, it may never answer.
      final pending = offline ? const NoSavedTicket() : const CheckingTicket();

      if (active.hasError) {
        if (isSessionExpired([active])) return const ExpiredSession();
        // Never loaded and offline is the same as nothing saved.
        return !active.hasValue && offline
            ? const NoSavedTicket()
            : FailedTicketRead(
                active.error!,
                activeTicketsProvider(key.repository),
              );
      }
      final snapshot = active.value;
      if (snapshot == null) return pending;

      LiveTicketState pass(Ticket ticket) {
        final read = projectionProvider((
          repository: key.repository,
          queueId: ticket.queueId,
        ));
        final projection = ref.watch(read);
        if (projection.hasError) {
          return isSessionExpired([projection])
              ? const ExpiredSession()
              : FailedTicketRead(projection.error!, read);
        }
        return LiveTicketPass(
          ticket,
          projection.value?.data,
          setback: leave is LeaveSetback ? leave : null,
        );
      }

      LiveTicketState ended(TicketFinalization ending) {
        final queue = ref.watch(
          projectionProvider((
            repository: key.repository,
            queueId: ending.ticket.queueId,
          )),
        );
        return EndedTicket(
          ending,
          projection: queue.hasError ? null : queue.value?.data,
        );
      }

      // Ahead of the active list, which may be from before the ending.
      final seen = ref.watch(
        ticketSessionProvider(key.repository)
            .select((session) => session.endings[key.ticketId]),
      );
      if (seen != null) return ended(seen);

      final ticket = snapshot.data
          .where((ticket) => ticket.ticketId == key.ticketId)
          .firstOrNull;
      if (ticket != null) return pass(ticket);

      // Just joined: the active list is behind, not the Ticket gone.
      final joined = ref.watch(
        ticketSessionProvider(key.repository)
            .select((session) => session.joined[key.ticketId]),
      );
      if (joined != null) return pass(joined);

      final read = _endedTicketProvider(key);
      final lookup = ref.watch(read);
      if (isSessionExpired([lookup])) return const ExpiredSession();
      if (lookup.hasError && !lookup.isLoading) {
        return offline
            ? const NoSavedTicket()
            : FailedTicketRead(lookup.error!, read);
      }
      final answer = lookup.value;
      // A read in flight is not "nothing saved", even while counted offline.
      if (answer == null) return const CheckingTicket();
      if (answer.ticket case final found?) {
        return ended((
          ticket: found,
          canceledByClosure: answer.canceledByClosure,
        ));
      }
      if (lookup.isLoading) return const CheckingTicket();
      // Gone only once the server said so: a cached active list may be behind.
      return answer.online && (offline || !snapshot.isFromCache)
          ? const UnavailableTicket()
          : pending;
    });
