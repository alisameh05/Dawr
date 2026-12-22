import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/data/fake_auth_repository.dart';
import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:dawr/features/auth/domain/auth_repository.dart';
import 'package:dawr/features/auth/domain/session_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Replaceable authentication repository provider (EXT-01, AD-11).
///
/// Defaults to an in-memory [FakeAuthRepository] in SPEC-3.1; SPEC-4.1
/// overrides this with the Firebase Auth + Cloud Functions implementation.
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final repo = FakeAuthRepository(clock: ref.watch(clockProvider));
  ref.onDispose(repo.dispose);
  return repo;
});

/// Live stream of the signed-in [AuthUser], or `null` when signed out.
final authStateProvider = StreamProvider<AuthUser?>((ref) {
  return ref.watch(authRepositoryProvider).watchAuthState();
});

/// Live API-22 stream of the signed-in user's own [UserAccount] profile.
final userProfileProvider = StreamProvider<UserAccount?>(
  (ref) {
    final authAsync = ref.watch(authStateProvider);
    final user = authAsync.value;
    if (user == null) return Stream.value(null);
    final repository = ref.watch(authRepositoryProvider);
    return ref
        .read(offlineGuardProvider.notifier)
        .watch(() => repository.watchUserProfile(user.uid))
        .map((snapshot) => snapshot.data);
  },
  retry: (count, error) {
    if (error is ApiFailure && error.errorCode == 'service_unavailable') {
      return ProviderContainer.defaultRetry(count, error);
    }
    return null;
  },
);

/// Derived role/membership session state used by `go_router` guards.
final sessionStateProvider = Provider<SessionState>((ref) {
  final authAsync = ref.watch(authStateProvider);
  final user = authAsync.value;
  final profileAsync = ref.watch(userProfileProvider);
  // Treat a profile belonging to a previously signed-in user as loading while
  // the new uid's stream attaches, avoiding a transient needs-role flash.
  final hasStaleProfile =
      user != null &&
      profileAsync.hasValue &&
      profileAsync.value != null &&
      profileAsync.value!.uid != user.uid;
  return deriveSessionState(
    authLoading: !authAsync.hasValue && authAsync.isLoading,
    user: user,
    profileLoading:
        user != null &&
        (profileAsync.isLoading || hasStaleProfile || profileAsync.hasError),
    profile: profileAsync.value,
  );
});
