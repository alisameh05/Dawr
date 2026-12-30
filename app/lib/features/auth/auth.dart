/// Public exports for the auth feature.
library;

export 'package:dawr/features/auth/data/fake_auth_repository.dart';
export 'package:dawr/features/auth/data/firebase_auth_repository.dart';
export 'package:dawr/features/auth/data/google_sign_in_adapter.dart';
export 'package:dawr/features/auth/domain/auth_models.dart';
export 'package:dawr/features/auth/domain/auth_repository.dart';
export 'package:dawr/features/auth/domain/auth_validation.dart';
export 'package:dawr/features/auth/domain/recent_sign_in.dart';
export 'package:dawr/features/auth/domain/role_routes.dart';
export 'package:dawr/features/auth/domain/session_state.dart';
export 'package:dawr/features/auth/presentation/account_deletion.dart';
export 'package:dawr/features/auth/presentation/account_entry.dart';
export 'package:dawr/features/auth/presentation/account_form.dart'
    show AccountFieldErrors, DisplayNameField, PasswordField, isRejectedField;
export 'package:dawr/features/auth/presentation/auth_providers.dart';
export 'package:dawr/features/auth/presentation/deletion_sign_in_view.dart';
export 'package:dawr/features/auth/presentation/email_verification_screen.dart';
export 'package:dawr/features/auth/presentation/google_sign_in_button.dart';
export 'package:dawr/features/auth/presentation/onboarding_screens.dart';
export 'package:dawr/features/auth/presentation/password_reset_screen.dart';
export 'package:dawr/features/auth/presentation/register_screen.dart';
export 'package:dawr/features/auth/presentation/role_selection_screen.dart';
export 'package:dawr/features/auth/presentation/session_error_screen.dart';
export 'package:dawr/features/auth/presentation/sign_in_screen.dart';
export 'package:dawr/features/auth/presentation/sign_out_button.dart';
export 'package:dawr/features/auth/presentation/welcome_screen.dart';
