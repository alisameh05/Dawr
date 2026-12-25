import 'package:dawr/features/auth/domain/auth_models.dart';

/// How long a sign-in allows API-03 without signing in again (SC-03).
const recentSignInWindow = Duration(
  seconds: AuthContractLimits.maxReauthAgeSeconds,
);

/// Whether someone who signed in at [lastAuthAt] may still delete their
/// account at [now]. The last moment of the window counts.
bool isRecentSignIn(DateTime lastAuthAt, DateTime now) =>
    now.difference(lastAuthAt) <= recentSignInWindow;
