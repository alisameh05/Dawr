import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/bilingual_name.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/core/presentation/device_providers.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/core/presentation/firebase_providers.dart';
import 'package:dawr/core/presentation/localized_copy.dart';
import 'package:dawr/core/presentation/offline_guard.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/data/firebase_organization_repository.dart';
import 'package:dawr/features/organization/domain/organization_repository.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Joins localized bilingual names of active Queues matching [queueIds].
String resolveActiveQueueNames(
  List<String> queueIds,
  List<QueueConfig> activeQueues,
  AppLocalizations messages,
) {
  final names = <String>[
    for (final id in queueIds)
      if (activeQueues.where((q) => q.queueId == id && !q.archived).firstOrNull
          case final queue?)
        BilingualName(
          arabic: queue.nameAr,
          english: queue.nameEn,
        ).resolveLocalized(messages),
  ];
  return names.join(messages.localeName == 'ar' ? '، ' : ', ');
}

/// Forwards live membership changes made through the fake backend (API-04,
/// API-06, API-09, API-10) onto the in-memory `UserAccount`, as the real
/// backend does for the API-22 stream, so the router re-evaluates at once.
final membershipProfileSyncProvider = Provider<void>((ref) {
  final auth = ref.watch(authRepositoryProvider);
  if (auth is! FakeAuthRepository) return;
  final subscription = ref
      .watch(fakeBackendProvider)
      .watchMembershipChanges()
      .listen(
        (change) => auth.updateMembership(
          change.uid,
          orgId: change.orgId,
          memberRole: change.orgId == null
              ? null
              : change.isAdmin
              ? MemberRole.admin
              : MemberRole.staff,
          assignedQueueIds: change.assignedQueueIds,
        ),
      );
  ref.onDispose(subscription.cancel);
});

/// The signed-in Service Provider as the fake backend sees them, or `null` for
/// signed-out and Customer sessions.
///
/// A session whose profile already carries a membership is adopted into the
/// backend's live registry first (fake-only bridge, see
/// `FakeBackendOrganization.registerMembership`).
final providerCallerProvider = Provider<CallerIdentity?>((ref) {
  final (user, profile) = switch (ref.watch(sessionStateProvider)) {
    SessionStaff(:final user, :final profile) ||
    SessionAdmin(:final user, :final profile) ||
    SessionProviderUnverified(:final user, :final profile) ||
    SessionProviderNeedsOrg(:final user, :final profile) => (user, profile),
    _ => (null, null),
  };
  if (user == null || profile == null) return null;
  final backend = ref.watch(fakeBackendProvider);
  ref.watch(membershipProfileSyncProvider);
  final orgId = profile.orgId;
  if (orgId != null && profile.memberRole != null) {
    backend.registerMembership(
      uid: user.uid,
      displayName: profile.displayName,
      orgId: orgId,
      isAdmin: profile.memberRole == MemberRole.admin,
      assignedQueueIds: profile.assignedQueueIds,
    );
  }
  return CallerIdentity(
    uid: user.uid,
    role: CallerRole.serviceProvider,
    displayName: profile.displayName,
    emailVerified: user.emailVerified,
    lastAuthAt: user.lastAuthAt,
  );
});

/// Organization commands and reads for the signed-in Service Provider.
///
/// Defaults to the live [FirebaseOrganizationRepository]; tests and explicit
/// debug fake mode override this with `FakeOrganizationRepository`.
final organizationRepositoryProvider = Provider<OrganizationRepository?>((ref) {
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
  return FirebaseOrganizationRepository(
    firestore: FirebaseFirestore.instance,
    callableClient: ref.watch(dawrCallableClientProvider),
    currentUid: () => ref.read(authRepositoryProvider).currentUser?.uid,
    isCustomer: () => ref.read(sessionStateProvider) is SessionCustomer,
    now: () => ref.read(clockProvider).now(),
  );
});

// Failed reads stay visible until the person explicitly retries.
Duration? _manualRetry(int count, Object error) => null;

/// API-25 live Organization and its Queues visible to the caller.
final organizationAndQueuesProvider = StreamProvider.autoDispose
    .family<OrganizationAndQueues, String>((ref, orgId) {
      final repository = ref.watch(organizationRepositoryProvider);
      if (repository == null) return const Stream.empty();
      return ref
          .read(offlineGuardProvider.notifier)
          .watch(() => repository.watchOrganizationAndQueues(orgId))
          .map((snapshot) => snapshot.data);
    }, retry: _manualRetry);

/// API-25 live Organization and all Queues including archived ones
/// (`includeArchived: true`, Admin only).
final organizationAllQueuesProvider = StreamProvider.autoDispose
    .family<OrganizationAndQueues, String>((ref, orgId) {
      final repository = ref.watch(organizationRepositoryProvider);
      if (repository == null) return const Stream.empty();
      return ref
          .read(offlineGuardProvider.notifier)
          .watch(
            () => repository.watchOrganizationAndQueues(
              orgId,
              includeArchived: true,
            ),
          )
          .map((snapshot) => snapshot.data);
    }, retry: _manualRetry);

/// API-26 live Team (Admin only).
final organizationTeamProvider = StreamProvider.autoDispose
    .family<OrganizationTeam, String>((ref, orgId) {
      final repository = ref.watch(organizationRepositoryProvider);
      if (repository == null) return const Stream.empty();
      return ref
          .read(offlineGuardProvider.notifier)
          .watch(() => repository.watchOrganizationTeam(orgId))
          .map((snapshot) => snapshot.data);
    }, retry: _manualRetry);

/// Transient outcome banner shown on the Queue directory after create, edit,
/// or a `queue_cap_reached` race.
sealed class QueueDirectoryNotice {
  const QueueDirectoryNotice();
}

final class QueueDirectoryCreated extends QueueDirectoryNotice {
  const QueueDirectoryCreated(this.queueName);

  final String queueName;
}

final class QueueDirectorySaved extends QueueDirectoryNotice {
  const QueueDirectorySaved(this.queueName);

  final String queueName;
}

final class QueueDirectoryArchived extends QueueDirectoryNotice {
  const QueueDirectoryArchived(this.queueName);

  final String queueName;
}

final class QueueDirectoryLimitRace extends QueueDirectoryNotice {
  const QueueDirectoryLimitRace();
}

final queueDirectoryNoticeProvider =
    NotifierProvider<QueueDirectoryNoticeController, QueueDirectoryNotice?>(
      QueueDirectoryNoticeController.new,
    );

final class QueueDirectoryNoticeController
    extends Notifier<QueueDirectoryNotice?> {
  @override
  QueueDirectoryNotice? build() => null;

  void set(QueueDirectoryNotice? notice) => state = notice;

  void clear() => state = null;
}

/// Queue ID whose codes screen should show the one-time "created and starts
/// Closed" banner right after creating the Organization's first Queue.
final queueCodesCreatedNoticeProvider =
    NotifierProvider<QueueCodesCreatedNoticeController, String?>(
      QueueCodesCreatedNoticeController.new,
    );

final class QueueCodesCreatedNoticeController extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? queueId) => state = queueId;

  void clear() => state = null;
}

/// One-time confirmation banner shown on Admin Overview after saving edits to
/// the Organization (API-05).
final organizationUpdatedNoticeProvider =
    NotifierProvider<OrganizationUpdatedNoticeController, bool>(
      OrganizationUpdatedNoticeController.new,
    );

final class OrganizationUpdatedNoticeController extends Notifier<bool> {
  @override
  bool build() {
    // Reset whenever the signed-in user or Organization changes so a notice
    // from one session never leaks into the next.
    ref.watch(
      sessionStateProvider.select(
        (session) => (session.profile?.uid, session.profile?.orgId),
      ),
    );
    return false;
  }

  void markUpdated() => state = true;

  void clear() => state = false;
}

/// Confirmed code returned directly by API-13 (or a fresh server check) held
/// until the independent API-25 stream catches up or advances past it. Shared
/// by `QueueCodesScreen` and `QueuePosterScreen` so navigating immediately
/// after a replacement never renders or exports the retired code.
final class ConfirmedCodeOverride {
  const ConfirmedCodeOverride({
    required this.fallbackCode,
    required this.qrUrl,
    required this.replacedCode,
    required this.updatedAt,
  });

  final String fallbackCode;
  final String qrUrl;
  final String? replacedCode;
  final DateTime updatedAt;

  bool supersedes(QueueConfig streamQueue) =>
      streamQueue.fallbackCode != fallbackCode &&
      (streamQueue.fallbackCode == replacedCode ||
          streamQueue.updatedAt.isBefore(updatedAt));
}

/// Returns [streamQueue] with [override] applied when it still supersedes the
/// stream snapshot.
QueueConfig applyConfirmedCodeOverride(
  QueueConfig streamQueue,
  ConfirmedCodeOverride? override,
) {
  if (override == null || !override.supersedes(streamQueue)) {
    return streamQueue;
  }
  return QueueConfig(
    queueId: streamQueue.queueId,
    orgId: streamQueue.orgId,
    nameAr: streamQueue.nameAr,
    nameEn: streamQueue.nameEn,
    prefix: streamQueue.prefix,
    fallbackCode: override.fallbackCode,
    qrUrl: override.qrUrl,
    status: streamQueue.status,
    archived: streamQueue.archived,
    defaultServiceMinutes: streamQueue.defaultServiceMinutes,
    alertThreshold: streamQueue.alertThreshold,
    graceTimerMinutes: streamQueue.graceTimerMinutes,
    capacityCap: streamQueue.capacityCap,
    effectiveAvgServiceMinutes: streamQueue.effectiveAvgServiceMinutes,
    currentSessionId: streamQueue.currentSessionId,
    createdAt: streamQueue.createdAt,
    updatedAt: override.updatedAt,
  );
}

final confirmedCodeOverridesProvider =
    NotifierProvider<
      ConfirmedCodeOverridesController,
      Map<String, ConfirmedCodeOverride>
    >(ConfirmedCodeOverridesController.new);

final class ConfirmedCodeOverridesController
    extends Notifier<Map<String, ConfirmedCodeOverride>> {
  @override
  Map<String, ConfirmedCodeOverride> build() {
    ref.watch(
      sessionStateProvider.select(
        (session) => (session.profile?.uid, session.profile?.orgId),
      ),
    );
    return const {};
  }

  void set(String queueId, ConfirmedCodeOverride override) {
    state = {...state, queueId: override};
  }

  void clear(String queueId) {
    if (!state.containsKey(queueId)) return;
    final next = Map<String, ConfirmedCodeOverride>.of(state)..remove(queueId);
    state = next;
  }
}
