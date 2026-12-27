import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/presentation/organization_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What the last status check of an [OrganizationDeletionUnconfirmed] found.
enum OrganizationDeletionCheck { none, running, failed }

/// State machine for deleting the Admin's Organization (R-03, API-06, SC-03).
sealed class OrganizationDeletionState {
  const OrganizationDeletionState();

  /// The Admin session kept visible by the router while deletion is pending or
  /// unconfirmed, so the screen never flashes onboarding before the outcome is
  /// known.
  SessionState? get heldSession => null;
}

/// Nothing is under way. Carries how the last attempt ended if it left the
/// Organization in place.
final class OrganizationDeletionIdle extends OrganizationDeletionState {
  const OrganizationDeletionIdle({this.refusal, this.stillExists = false});

  final Object? refusal;
  final bool stillExists;
}

/// API-06 `deleteOrganization` is in flight; navigation is locked.
final class OrganizationDeletionPending extends OrganizationDeletionState {
  const OrganizationDeletionPending(
    this.heldSession, {
    required this.orgId,
    required this.venueName,
  });

  @override
  final SessionState heldSession;
  final String orgId;
  final BilingualName venueName;
}

/// API-06 failed with an unconfirmed outcome; never retried automatically.
final class OrganizationDeletionUnconfirmed extends OrganizationDeletionState {
  const OrganizationDeletionUnconfirmed(
    this.heldSession, {
    required this.orgId,
    required this.venueName,
    this.check = OrganizationDeletionCheck.none,
  });

  @override
  final SessionState heldSession;
  final String orgId;
  final BilingualName venueName;
  final OrganizationDeletionCheck check;
}

/// Deletion succeeded. Survives the session change to no Organization until
/// the Admin leaves the receipt screen.
final class OrganizationDeletionReceipt extends OrganizationDeletionState {
  const OrganizationDeletionReceipt({
    required this.orgId,
    required this.venueName,
    required this.removedStaffCount,
    required this.archivedQueueCount,
  });

  final String orgId;
  final BilingualName venueName;

  /// Null when deletion was confirmed via status check after a lost reply.
  final int? removedStaffCount;

  /// Null when deletion was confirmed via status check after a lost reply.
  final int? archivedQueueCount;
}

final organizationDeletionProvider =
    NotifierProvider<OrganizationDeletionController, OrganizationDeletionState>(
      OrganizationDeletionController.new,
    );

/// Sends API-06 `deleteOrganization`, holds the session while pending or
/// unconfirmed, verifies live server state on unknown outcomes, and retains
/// the receipt across the transition to no Organization.
final class OrganizationDeletionController
    extends Notifier<OrganizationDeletionState> {
  String? _ownerUid;

  @override
  OrganizationDeletionState build() {
    ref.listen(authStateProvider.select((auth) => auth.value?.uid), (_, uid) {
      if (uid == null || (_ownerUid != null && uid != _ownerUid)) {
        _ownerUid = uid;
        scheduleMicrotask(() {
          if (ref.mounted) state = const OrganizationDeletionIdle();
        });
      } else {
        _ownerUid = uid;
      }
    });
    _ownerUid = ref.read(authStateProvider).value?.uid;
    return const OrganizationDeletionIdle();
  }

  /// Sends API-06 once. Does nothing if busy, offline, not Admin, or phrase
  /// does not exactly match `DELETE`.
  Future<void> submit({
    required String orgId,
    required BilingualName venueName,
    required String confirmPhrase,
  }) async {
    final session = ref.read(accountSessionProvider);
    final profile = session.profile;
    if (state is! OrganizationDeletionIdle ||
        session is! SessionAdmin ||
        profile == null ||
        profile.orgId != orgId ||
        confirmPhrase != AuthContractLimits.deleteConfirmPhrase ||
        !ref.read(offlineGuardProvider).canMutate) {
      return;
    }
    final repo = ref.read(organizationRepositoryProvider);
    if (repo == null) return;

    _ownerUid = profile.uid;
    state = OrganizationDeletionPending(
      session,
      orgId: orgId,
      venueName: venueName,
    );

    final DeleteOrganizationResult result;
    try {
      result = await repo.deleteOrganization(
        orgId: orgId,
        confirmPhrase: confirmPhrase,
      );
    } on Object catch (failure) {
      if (!_holds(session)) return;
      state = isUnconfirmed(failure)
          ? OrganizationDeletionUnconfirmed(
              session,
              orgId: orgId,
              venueName: venueName,
            )
          : OrganizationDeletionIdle(refusal: failure);
      return;
    }
    await _showReceipt(
      session: session,
      orgId: orgId,
      venueName: venueName,
      removedStaffCount: result.removedStaffCount,
      archivedQueueCount: result.archivedQueueCount,
    );
  }

  /// Checks live server profile state after an unconfirmed deletion without
  /// sending API-06 again.
  Future<void> checkStatus() async {
    final unconfirmed = state;
    if (unconfirmed is! OrganizationDeletionUnconfirmed ||
        unconfirmed.check == OrganizationDeletionCheck.running ||
        ref.read(offlineGuardProvider).isOffline) {
      return;
    }
    final session = unconfirmed.heldSession;
    final uid = session.profile?.uid;
    if (uid == null) return;

    void show(OrganizationDeletionCheck check) =>
        state = OrganizationDeletionUnconfirmed(
          session,
          orgId: unconfirmed.orgId,
          venueName: unconfirmed.venueName,
          check: check,
        );

    show(OrganizationDeletionCheck.running);
    final UserAccount? profile;
    try {
      profile = await _untilCutOff(
        (cutOff) => _askServer(
          ref.read(authRepositoryProvider).watchUserProfile(uid),
          cutOff,
        ),
      );
    } on Object {
      if (_holds(session)) show(OrganizationDeletionCheck.failed);
      return;
    }
    if (!_holds(session)) return;
    if (profile == null || profile.orgId != unconfirmed.orgId) {
      // Ensure the profile stream refreshes when the server confirms removal
      // before the local stream has emitted the updated profile.
      ref.invalidate(userProfileProvider);
      await _showReceipt(
        session: session,
        orgId: unconfirmed.orgId,
        venueName: unconfirmed.venueName,
        removedStaffCount: null,
        archivedQueueCount: null,
      );
      return;
    }
    state = const OrganizationDeletionIdle(stillExists: true);
  }

  /// Forgets the receipt once the Admin leaves it.
  void dismissReceipt() {
    if (state is OrganizationDeletionReceipt) {
      state = const OrganizationDeletionIdle();
    }
  }

  Future<void> _showReceipt({
    required SessionState session,
    required String orgId,
    required BilingualName venueName,
    required int? removedStaffCount,
    required int? archivedQueueCount,
  }) async {
    await accountSessionAfter(
      ref,
      (s) =>
          s is SessionProviderNeedsOrg ||
          s is SessionProviderUnverified ||
          s is SessionSignedOut,
    );
    if (!_holds(session)) return;
    state = OrganizationDeletionReceipt(
      orgId: orgId,
      venueName: venueName,
      removedStaffCount: removedStaffCount,
      archivedQueueCount: archivedQueueCount,
    );
  }

  bool _holds(SessionState session) =>
      ref.mounted && identical(state.heldSession, session);

  Future<UserAccount?> _askServer(
    Stream<LiveSnapshot<UserAccount?>> read,
    Future<Never> cutOff,
  ) async {
    final answer = Completer<UserAccount?>();
    void fail(Object error) {
      if (!answer.isCompleted) answer.completeError(error);
    }

    final subscription = read.listen(
      (snapshot) {
        if (answer.isCompleted) return;
        if (!snapshot.isFromCache) return answer.complete(snapshot.data);
        if (snapshot.serverAttempted) fail(_unavailable);
      },
      onError: fail,
      onDone: () => fail(_unavailable),
    );
    try {
      return await Future.any([answer.future, cutOff]);
    } finally {
      unawaited(subscription.cancel());
    }
  }

  Future<T> _untilCutOff<T>(
    Future<T> Function(Future<Never> cutOff) check,
  ) async {
    final cutOff = Completer<Never>();
    void end() {
      if (!cutOff.isCompleted) cutOff.completeError(_unavailable);
    }

    cutOff.future.ignore();
    final stops = [
      ref.listen(offlineGuardProvider, (_, next) {
        if (next.isOffline) end();
      }).close,
      listenSelf((_, _) => end()),
      ref.onDispose(end),
    ];
    try {
      return await check(cutOff.future);
    } finally {
      for (final stop in stops) {
        stop();
      }
    }
  }
}

const _unavailable = ApiFailure(errorCode: 'service_unavailable');
