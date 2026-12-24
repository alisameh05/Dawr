import 'package:dawr/features/auth/data/fake_auth_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/auth_repository_contract.dart';

void main() {
  // A network promises no order, so this holds the fake alone to it.
  test(
    'the fake takes as long to reset an unknown email as a known one',
    () async {
      final repo = FakeAuthRepository(
        clock: FixedClock(DateTime.utc(2026, 12, 20, 12)),
      );
      addTearDown(repo.dispose);
      await repo.signUpWithEmail(
        email: 'nour@example.com',
        password: 'password123',
      );
      await repo.signOut();

      for (final order in [
        ['nour@example.com', 'nobody@example.com'],
        ['nobody@example.com', 'nour@example.com'],
      ]) {
        final finished = <String>[];
        await Future.wait([
          for (final email in order)
            repo.sendPasswordResetEmail(email).then((_) => finished.add(email)),
        ]);
        expect(finished, order);
      }
    },
  );

  defineAuthRepositoryContract(
    name: 'Fake',
    createRepository: () {
      final clock = FixedClock(DateTime.utc(2026, 12, 20, 12));
      final repo = FakeAuthRepository(clock: clock);
      return (
        repository: repo,
        advanceClock: (duration) async {
          clock.time = clock.time.add(duration);
        },
        seedProfile: (uid, profile) async {
          repo.setUserProfile(uid, profile);
        },
        updateMembership:
            (
              uid, {
              String? orgId,
              memberRole,
              List<String> assignedQueueIds = const [],
            }) async {
              repo.updateMembership(
                uid,
                orgId: orgId,
                memberRole: memberRole,
                assignedQueueIds: assignedQueueIds,
              );
            },
        passwordResetRecipients: () =>
            List.unmodifiable(repo.passwordResetRecipients),
        verificationRecipients: () => repo.verificationRecipients,
        verifyEmail: (email) async => repo.markEmailVerified(email),
        arrangeGoogle: (outcome, {bool sharesName = true}) {
          repo
            ..nextGoogleOutcome = outcome
            ..googleSharesName = sharesName;
        },
        dispose: repo.dispose,
      );
    },
  );
}
