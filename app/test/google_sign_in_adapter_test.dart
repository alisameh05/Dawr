import 'package:dawr/features/auth/data/google_sign_in_adapter.dart';
import 'package:dawr/features/auth/domain/auth_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';

void main() {
  group('mapGoogleSignInException', () {
    test('maps canceled and interrupted to canceled', () {
      expect(
        mapGoogleSignInException(
          const GoogleSignInException(code: GoogleSignInExceptionCode.canceled),
        ),
        GoogleSignInOutcome.canceled,
      );
      expect(
        mapGoogleSignInException(
          const GoogleSignInException(
            code: GoogleSignInExceptionCode.interrupted,
          ),
        ),
        GoogleSignInOutcome.canceled,
      );
    });

    test('maps permission/scope/consent denials to declined', () {
      expect(
        mapGoogleSignInException(
          const GoogleSignInException(
            code: GoogleSignInExceptionCode.unknownError,
            description: 'User declined requested scope permission',
          ),
        ),
        GoogleSignInOutcome.declined,
      );
    });

    test(
      'maps configuration, unavailable UI, mismatch, and unknown to failed',
      () {
        for (final code in [
          GoogleSignInExceptionCode.clientConfigurationError,
          GoogleSignInExceptionCode.providerConfigurationError,
          GoogleSignInExceptionCode.uiUnavailable,
          GoogleSignInExceptionCode.userMismatch,
          GoogleSignInExceptionCode.unknownError,
        ]) {
          expect(
            mapGoogleSignInException(GoogleSignInException(code: code)),
            GoogleSignInOutcome.failed,
            reason: code.name,
          );
        }
      },
    );
  });
}
