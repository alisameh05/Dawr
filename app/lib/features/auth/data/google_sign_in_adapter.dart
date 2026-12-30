import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// Result of one native Google Sign-In attempt before Firebase credential
/// exchange (`EXT-01`).
sealed class GoogleSignInAttempt {
  const GoogleSignInAttempt();
}

/// Native Google Sign-In succeeded and returned an ID token for Firebase Auth.
final class GoogleSignInTokens extends GoogleSignInAttempt {
  const GoogleSignInTokens({required this.idToken, this.accessToken});

  final String idToken;
  final String? accessToken;
}

/// Native Google Sign-In did not complete with a usable token.
final class GoogleSignInStopped extends GoogleSignInAttempt {
  const GoogleSignInStopped(this.outcome);

  final GoogleSignInOutcome outcome;
}

/// Thin platform seam over `google_sign_in` 7.x so outcomes are testable
/// without native Credential Manager UI.
abstract interface class GoogleSignInAdapter {
  Future<GoogleSignInAttempt> authenticate();

  Future<void> signOut();

  Future<void> disconnect();
}

/// Production [GoogleSignInAdapter] backed by `GoogleSignIn.instance` (7.x).
final class PlatformGoogleSignInAdapter implements GoogleSignInAdapter {
  PlatformGoogleSignInAdapter({GoogleSignIn? client, this.serverClientId})
    : _client = client ?? GoogleSignIn.instance;

  final GoogleSignIn _client;
  final String? serverClientId;
  Future<void>? _initializing;

  Future<void> _ensureInitialized() {
    return _initializing ??= _client.initialize(
      serverClientId: _normalizedServerClientId,
    );
  }

  String? get _normalizedServerClientId {
    final trimmed = serverClientId?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed;
  }

  @override
  Future<GoogleSignInAttempt> authenticate() async {
    try {
      await _ensureInitialized();
      final account = await _client.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        return const GoogleSignInStopped(GoogleSignInOutcome.declined);
      }
      return GoogleSignInTokens(idToken: idToken);
    } on GoogleSignInException catch (error) {
      return GoogleSignInStopped(mapGoogleSignInException(error));
    } catch (_) {
      return const GoogleSignInStopped(GoogleSignInOutcome.failed);
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _ensureInitialized();
      await _client.signOut();
    } catch (_) {
      // Sign-out must never block clearing the local Firebase Auth session.
    }
  }

  @override
  Future<void> disconnect() async {
    try {
      await _ensureInitialized();
      await _client.disconnect();
    } catch (_) {
      // Best-effort cleanup only.
    }
  }
}

/// Maps `google_sign_in` 7.x exceptions onto canonical [GoogleSignInOutcome]s
/// without exposing raw SDK descriptions to users (`EXT-01`).
GoogleSignInOutcome mapGoogleSignInException(GoogleSignInException error) =>
    switch (error.code) {
      GoogleSignInExceptionCode.canceled ||
      GoogleSignInExceptionCode.interrupted => GoogleSignInOutcome.canceled,
      GoogleSignInExceptionCode.clientConfigurationError ||
      GoogleSignInExceptionCode.providerConfigurationError ||
      GoogleSignInExceptionCode.uiUnavailable ||
      GoogleSignInExceptionCode.userMismatch ||
      GoogleSignInExceptionCode.unknownError => _classifyUnknownGoogleFailure(
        error,
      ),
    };

GoogleSignInOutcome _classifyUnknownGoogleFailure(GoogleSignInException error) {
  final description = error.description?.toLowerCase() ?? '';
  if (description.contains('permission') ||
      description.contains('scope') ||
      description.contains('consent') ||
      description.contains('declined') ||
      description.contains('denied')) {
    return GoogleSignInOutcome.declined;
  }
  return GoogleSignInOutcome.failed;
}
