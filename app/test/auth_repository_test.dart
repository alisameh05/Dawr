import 'package:dawr/features/auth/data/fake_auth_repository.dart';

import 'support/app_harness.dart';
import 'support/auth_repository_contract.dart';

void main() {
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
