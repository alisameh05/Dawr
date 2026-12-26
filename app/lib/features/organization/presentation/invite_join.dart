import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/presentation/organization_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Periodic tick used only while an invite rate-limit countdown is active.
final inviteCountdownClockProvider = StreamProvider.autoDispose<DateTime>((
  ref,
) {
  final clock = ref.watch(clockProvider);
  return Stream.periodic(const Duration(seconds: 1), (_) => clock.now());
});

/// Outcome of reading the live profile after an unconfirmed redemption or
/// `already_in_organization`.
enum InviteMembershipCheck { none, running, failed }

/// State machine for redeeming a Staff invite code (R-04, API-09, SC-01).
sealed class InviteJoinState {
  const InviteJoinState({this.rateLimitDeadline});

  /// Until when the current account may not submit another invite code.
  final DateTime? rateLimitDeadline;

  /// The pre-Organization session held by the router until the outcome is
  /// handled, so the screen never flashes the desk before showing its result.
  SessionState? get heldSession => null;

  /// The last submitted code kept across Back/reopen while its outcome is
  /// checked or after a check found no membership.
  String? get keptCode => null;
}

/// Ready to enter or submit a code. Carries a non-rate-limit refusal or the
/// result of a live check that confirmed no Organization membership yet.
final class InviteJoinIdle extends InviteJoinState {
  const InviteJoinIdle({
    super.rateLimitDeadline,
    this.failure,
    this.notMemberAfterCheck = false,
    this.preservedCode,
  });

  final ApiFailure? failure;
  final bool notMemberAfterCheck;
  final String? preservedCode;

  @override
  String? get keptCode => preservedCode;
}

/// `redeemStaffInvite` is in flight.
final class InviteJoinPending extends InviteJoinState {
  const InviteJoinPending(this.heldSession, {super.rateLimitDeadline});

  @override
  final SessionState heldSession;
}

/// The call failed with an unknown outcome; the typed code is kept and nothing
/// is retried automatically.
final class InviteJoinUnconfirmed extends InviteJoinState {
  const InviteJoinUnconfirmed(
    this.session, {
    required this.submittedCode,
    super.rateLimitDeadline,
    this.check = InviteMembershipCheck.none,
    this.holdRouter = true,
  });

  final SessionState session;
  final String submittedCode;
  final InviteMembershipCheck check;
  final bool holdRouter;

  @override
  SessionState? get heldSession => holdRouter ? session : null;

  @override
  String? get keptCode => submittedCode;
}

/// The server reported `already_in_organization`. Keeps the message visible
/// until the person chooses to return to their current Organization.
final class InviteJoinAlreadyInOrg extends InviteJoinState {
  const InviteJoinAlreadyInOrg(
    this.session, {
    required this.submittedCode,
    super.rateLimitDeadline,
    this.check = InviteMembershipCheck.none,
    this.holdRouter = true,
  });

  final SessionState session;
  final String submittedCode;
  final InviteMembershipCheck check;
  final bool holdRouter;

  @override
  SessionState? get heldSession => holdRouter ? session : null;

  @override
  String? get keptCode => submittedCode;
}

/// Redemption succeeded. Survives the session change to [SessionStaff] until
/// the person leaves the receipt screen for the desk (or loses membership).
final class InviteJoinReceipt extends InviteJoinState {
  const InviteJoinReceipt({
    required this.organization,
    required this.assignedQueueIds,
  });

  final Organization organization;
  final List<String> assignedQueueIds;
}

/// Time left until [deadline], clamped at zero.
Duration inviteTimeLeft(DateTime? deadline, Clock clock) {
  final left = deadline?.difference(clock.now()) ?? Duration.zero;
  return left.isNegative ? Duration.zero : left;
}

final inviteJoinProvider =
    NotifierProvider<InviteJoinController, InviteJoinState>(
      InviteJoinController.new,
    );

/// Coordinates Staff invite redemption (API-09), per-account rate-limit
/// cooldowns, live membership checks, and the post-join receipt.
final class InviteJoinController extends Notifier<InviteJoinState> {
  String? _ownerUid;

  @override
  InviteJoinState build() {
    ref.listen(authStateProvider.select((auth) => auth.value?.uid), (_, uid) {
      if (uid == null || (_ownerUid != null && uid != _ownerUid)) {
        _ownerUid = uid;
        scheduleMicrotask(() {
          if (ref.mounted) state = const InviteJoinIdle();
        });
      } else {
        _ownerUid = uid;
      }
    });
    _ownerUid = ref.read(authStateProvider).value?.uid;
    return const InviteJoinIdle();
  }

  /// Sends API-09 once for [rawCode]. No-op when offline, busy, rate-limited,
  /// or invalid.
  Future<void> submit(String rawCode) async {
    final current = state;
    final session = ref.read(accountSessionProvider);
    final profile = session.profile;
    final clock = ref.read(clockProvider);
    if (current is! InviteJoinIdle ||
        profile == null ||
        session is! SessionProviderNeedsOrg ||
        !ref.read(offlineGuardProvider).canMutate ||
        inviteTimeLeft(current.rateLimitDeadline, clock) > Duration.zero) {
      return;
    }
    final code = normalizeInviteCode(rawCode);
    if (!isInviteCode(code)) return;
    final repo = ref.read(organizationRepositoryProvider);
    if (repo == null) return;

    final uid = profile.uid;
    _ownerUid = uid;
    // The guard above guarantees any prior rate-limit deadline has elapsed.
    state = InviteJoinPending(session);

    try {
      final result = await repo.redeemStaffInvite(code);
      if (!_holds(session)) return;
      state = InviteJoinReceipt(
        organization: result.organization,
        assignedQueueIds: List.unmodifiable(result.assignedQueueIds),
      );
    } on ApiFailure catch (failure) {
      if (!_holds(session)) return;
      if (failure.errorCode == 'rate_limited') {
        final deadline = _deadlineFrom(failure, clock);
        state = deadline != null
            ? InviteJoinIdle(rateLimitDeadline: deadline)
            : InviteJoinIdle(failure: failure);
        return;
      }
      if (failure.errorCode == 'already_in_organization') {
        state = InviteJoinAlreadyInOrg(session, submittedCode: code);
        return;
      }
      if (isUnconfirmed(failure)) {
        state = InviteJoinUnconfirmed(session, submittedCode: code);
        return;
      }
      state = InviteJoinIdle(failure: failure);
    } catch (_) {
      if (!_holds(session)) return;
      state = InviteJoinUnconfirmed(session, submittedCode: code);
    }
  }

  /// Reads live profile state after an unconfirmed redemption without sending
  /// API-09 again.
  Future<void> checkMembership() async {
    final current = state;
    if (current is! InviteJoinUnconfirmed ||
        current.check == InviteMembershipCheck.running ||
        ref.read(offlineGuardProvider).isOffline) {
      return;
    }
    await _runMembershipCheck(
      session: current.session,
      deadline: current.rateLimitDeadline,
      setRunning: () => state = InviteJoinUnconfirmed(
        current.session,
        submittedCode: current.submittedCode,
        rateLimitDeadline: current.rateLimitDeadline,
        check: InviteMembershipCheck.running,
      ),
      setFailed: () => state = InviteJoinUnconfirmed(
        current.session,
        submittedCode: current.submittedCode,
        rateLimitDeadline: current.rateLimitDeadline,
        check: InviteMembershipCheck.failed,
      ),
      setNoOrg: () => state = InviteJoinIdle(
        rateLimitDeadline: current.rateLimitDeadline,
        notMemberAfterCheck: true,
        preservedCode: current.submittedCode,
      ),
    );
  }

  /// Returns to the caller's existing Organization after
  /// `already_in_organization`, reading live state first if the local profile
  /// has not updated yet.
  Future<void> goToCurrentOrganization() async {
    final current = state;
    if (current is! InviteJoinAlreadyInOrg ||
        current.check == InviteMembershipCheck.running) {
      return;
    }
    final liveSession = ref.read(accountSessionProvider);
    if (liveSession is SessionStaff || liveSession is SessionAdmin) {
      state = InviteJoinIdle(rateLimitDeadline: current.rateLimitDeadline);
      return;
    }
    if (ref.read(offlineGuardProvider).isOffline) return;
    await _runMembershipCheck(
      session: current.session,
      deadline: current.rateLimitDeadline,
      setRunning: () => state = InviteJoinAlreadyInOrg(
        current.session,
        submittedCode: current.submittedCode,
        rateLimitDeadline: current.rateLimitDeadline,
        check: InviteMembershipCheck.running,
      ),
      setFailed: () => state = InviteJoinAlreadyInOrg(
        current.session,
        submittedCode: current.submittedCode,
        rateLimitDeadline: current.rateLimitDeadline,
        check: InviteMembershipCheck.failed,
      ),
      setNoOrg: () => state = InviteJoinIdle(
        rateLimitDeadline: current.rateLimitDeadline,
        notMemberAfterCheck: true,
        preservedCode: current.submittedCode,
      ),
    );
  }

  /// Releases the router hold and clears stale refusal messages when the join
  /// screen is left. Active rate-limit countdowns and unconfirmed codes stay.
  void onLeaveScreen() {
    final current = state;
    final live = ref.read(accountSessionProvider);
    final isMember = live is SessionStaff || live is SessionAdmin;
    switch (current) {
      case InviteJoinIdle(:final rateLimitDeadline)
          when current.failure != null || current.notMemberAfterCheck:
        state = InviteJoinIdle(rateLimitDeadline: rateLimitDeadline);
      case InviteJoinUnconfirmed():
        state = isMember
            ? InviteJoinIdle(rateLimitDeadline: current.rateLimitDeadline)
            : InviteJoinUnconfirmed(
                current.session,
                submittedCode: current.submittedCode,
                rateLimitDeadline: current.rateLimitDeadline,
                holdRouter: false,
              );
      case InviteJoinAlreadyInOrg():
        state = isMember
            ? InviteJoinIdle(rateLimitDeadline: current.rateLimitDeadline)
            : InviteJoinAlreadyInOrg(
                current.session,
                submittedCode: current.submittedCode,
                rateLimitDeadline: current.rateLimitDeadline,
                holdRouter: false,
              );
      case InviteJoinIdle() || InviteJoinPending() || InviteJoinReceipt():
        break;
    }
  }

  /// Clears transient error/check messages when the person edits the code.
  /// Never clears an active rate-limit deadline.
  void clearFeedback() {
    final current = state;
    if (current is InviteJoinIdle &&
        (current.failure != null ||
            current.notMemberAfterCheck ||
            current.preservedCode != null)) {
      state = InviteJoinIdle(rateLimitDeadline: current.rateLimitDeadline);
    }
  }

  /// Forgets the post-join receipt once the person leaves it.
  void dismissReceipt() {
    if (state is InviteJoinReceipt) state = const InviteJoinIdle();
  }

  Future<void> _runMembershipCheck({
    required SessionState session,
    required DateTime? deadline,
    required void Function() setRunning,
    required void Function() setFailed,
    required void Function() setNoOrg,
  }) async {
    final uid = session.profile?.uid;
    if (uid == null) return;
    setRunning();
    final UserAccount? profile;
    try {
      profile = await _untilCutOff(
        (cutOff) => _askServer(
          ref.read(authRepositoryProvider).watchUserProfile(uid),
          cutOff,
        ),
      );
    } catch (_) {
      if (_holds(session)) setFailed();
      return;
    }
    if (!_holds(session)) return;
    if (profile != null && profile.orgId != null) {
      final live = ref.read(accountSessionProvider);
      if (live.profile?.orgId != profile.orgId) {
        ref.invalidate(userProfileProvider);
        final SessionState settled;
        try {
          settled = await _untilCutOff(
            (cutOff) => Future.any([
              accountSessionAfter(
                ref,
                (s) =>
                    s is SessionStaff ||
                    s is SessionAdmin ||
                    s is SessionCheckFailed,
              ),
              cutOff,
            ]),
          );
        } catch (_) {
          if (_holds(session)) setFailed();
          return;
        }
        if (settled is SessionCheckFailed) {
          if (_holds(session)) setFailed();
          return;
        }
      }
      if (_holds(session)) state = InviteJoinIdle(rateLimitDeadline: deadline);
      return;
    }
    setNoOrg();
  }

  bool _holds(SessionState session) =>
      ref.mounted && identical(state.heldSession, session);

  DateTime? _deadlineFrom(ApiFailure failure, Clock clock) =>
      switch (failure.params) {
        {'retryAfterSeconds': final int seconds} when seconds > 0 =>
          clock.now().add(Duration(seconds: seconds)),
        _ => null,
      };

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
