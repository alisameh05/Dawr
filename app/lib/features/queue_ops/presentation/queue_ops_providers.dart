import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:dawr/core/domain/cairo_time.dart';
import 'package:dawr/core/domain/runtime_config.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/core/presentation/device_providers.dart';
import 'package:dawr/core/presentation/offline_guard.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/queue_ops/data/firebase_queue_ops_repository.dart';
import 'package:dawr/features/queue_ops/domain/queue_ops_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Queue Ops commands and reads for the signed-in Service Provider.
///
/// Defaults to the live [FirebaseQueueOpsRepository]; tests and explicit debug
/// fake mode override this with `FakeQueueOpsRepository`.
final queueOpsRepositoryProvider = Provider<QueueOpsRepository?>((ref) {
  final uid = ref.watch(
    sessionStateProvider.select(
      (session) => switch (session) {
        SessionStaff(:final user) ||
        SessionAdmin(:final user) ||
        SessionProviderUnverified(:final user) ||
        SessionProviderNeedsOrg(:final user) => user.uid,
        _ => null,
      },
    ),
  );
  if (uid == null) return null;
  return FirebaseQueueOpsRepository(
    functions: FirebaseFunctions.instanceFor(region: DawrEmulatorConfig.region),
    firestore: FirebaseFirestore.instance,
    currentUid: () => ref.read(authRepositoryProvider).currentUser?.uid,
    isCustomer: () => ref.read(sessionStateProvider) is SessionCustomer,
    isOffline: () => ref.read(offlineGuardProvider).isOffline,
  );
});

/// Whether Queue desk controls may send commands right now.
///
final queueOpsCanMutateProvider = Provider<bool>(
  (ref) => ref.watch(offlineGuardProvider.select((state) => state.canMutate)),
);

/// Currently selected Queue ID on the Staff desk, if chosen explicitly.
final staffSelectedQueueProvider =
    NotifierProvider<StaffSelectedQueue, String?>(StaffSelectedQueue.new);

/// Holds the Staff desk's selected Queue ID so debug tools target the same desk.
/// Resets whenever the signed-in Staff account changes or signs out.
final class StaffSelectedQueue extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(
      sessionStateProvider.select(
        (session) => switch (session) {
          SessionStaff(:final user) => user.uid,
          _ => null,
        },
      ),
    );
    return null;
  }

  void select(String? queueId) => state = queueId;
}

/// Active and missed Tickets for the current Queue session (API-27).
/// Including `missed` lets the desk distinguish Grace expiry from a Called
/// Ticket leaving the line without opening a second stream (R-12, R-15).
const deskTicketStatuses = {
  TicketStatus.waiting,
  TicketStatus.called,
  TicketStatus.serving,
  TicketStatus.missed,
};

typedef DeskTicketsKey = ({String orgId, String queueId, String sessionId});

Duration? _manualRetry(int count, Object error) => null;

/// Shared 1-second tick derived from [clockProvider] so desk timers stay
/// deterministic in tests and never allocate their own unmanaged timers.
final deskClockProvider = StreamProvider.autoDispose<DateTime>((ref) {
  final clock = ref.watch(clockProvider);
  return Stream.periodic(const Duration(seconds: 1), (_) => clock.now());
});

/// Today's `Africa/Cairo` calendar date (`YYYY-MM-DD`), updated with the
/// shared desk clock so daily counts and midnight resets roll over promptly.
final deskCairoDateProvider = Provider.autoDispose<String>((ref) {
  final clock = ref.watch(clockProvider);
  final initial = CairoTime.dateString(clock.now());
  return ref
      .watch(deskClockProvider)
      .maybeWhen(data: CairoTime.dateString, orElse: () => initial);
});

/// API-24 live public projection for one Queue (status and waiting count).
final publicQueueProjectionProvider = StreamProvider.autoDispose
    .family<PublicQueueProjection, String>((ref, queueId) {
      final repository = ref.watch(queueOpsRepositoryProvider);
      if (repository == null) return const Stream.empty();
      return ref
          .read(offlineGuardProvider.notifier)
          .watch(() => repository.watchPublicQueueProjection(queueId))
          .map((snapshot) => snapshot.data);
    }, retry: _manualRetry);

/// API-27 live Tickets of one Queue session for the desk.
final deskTicketsProvider = StreamProvider.autoDispose
    .family<List<Ticket>, DeskTicketsKey>((ref, key) {
      final repository = ref.watch(queueOpsRepositoryProvider);
      if (repository == null) return const Stream.empty();
      return ref
          .read(offlineGuardProvider.notifier)
          .watch(
            () => repository.watchActiveSessionTickets(
              orgId: key.orgId,
              queueId: key.queueId,
              sessionId: key.sessionId,
              statuses: deskTicketStatuses,
            ),
          )
          .map((snapshot) => snapshot.data);
    }, retry: _manualRetry);
