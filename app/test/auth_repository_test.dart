import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/auth_repository_contract.dart';
import 'support/fake_provider_fixture.dart';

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
    createRepository: () async {
      late final FixedClock clock;
      late final FakeBackend backend;
      final venues = await createFakeProviderFixture(
        createBackend: (shared) {
          clock = shared;
          return backend = FakeBackend(clock: shared);
        },
      );
      final repo = FakeAuthRepository(clock: clock, backend: () => backend);
      return (
        repository: repo,
        venues: venues,
        asCustomer: () => FakeCustomerTicketRepository(
          backend: backend,
          customerUid: repo.currentUser!.uid,
          displayLabel: () => 'Nour Hassan',
        ),
        asProvider: () {
          final user = repo.currentUser!;
          return fakeProviderSession(
            backend,
            CallerIdentity(
              uid: user.uid,
              role: CallerRole.serviceProvider,
              displayName: 'Nour Hassan',
              emailVerified: user.emailVerified,
              lastAuthAt: user.lastAuthAt,
            ),
          );
        },
        advanceClock: venues.advanceClock,
        seedProfile: (String uid, UserAccount profile) async {
          repo.setUserProfile(uid, profile);
        },
        updateMembership:
            (
              String uid, {
              String? orgId,
              MemberRole? memberRole,
              List<String> assignedQueueIds = const [],
            }) async {
              repo.updateMembership(
                uid,
                orgId: orgId,
                memberRole: memberRole,
                assignedQueueIds: assignedQueueIds,
              );
            },
        passwordResetRecipients: () => repo.passwordResetRecipients,
        verificationRecipients: () => repo.verificationRecipients,
        verifyEmail: (String email) async => repo.markEmailVerified(email),
        arrangeGoogle: (GoogleSignInOutcome outcome, {bool sharesName = true}) {
          repo
            ..nextGoogleOutcome = outcome
            ..googleSharesName = sharesName;
        },
        dispose: () async {
          await repo.dispose();
          await venues.dispose();
        },
      );
    },
  );
}
