import 'package:dawr/features/auth/domain/auth_models.dart';

final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
final _controlCharacter = RegExp(r'[\x00-\x1F\x7F]');

/// Whether [email] looks deliverable once surrounding spaces are removed.
bool isValidEmail(String email) => _email.hasMatch(email.trim());

/// Whether [password] is long enough. Spaces count, so it is never trimmed.
bool isValidPassword(String password) =>
    password.length >= AuthContractLimits.minPasswordLength;

/// Whether API-01 and API-02 accept [displayName].
///
/// Counts UTF-16 units after trimming and refuses control characters, as the
/// backend does, so a name that passes here is not refused there.
bool isValidDisplayName(String displayName) {
  final length = displayName.trim().length;
  return length >= AuthContractLimits.minDisplayNameLength &&
      length <= AuthContractLimits.maxDisplayNameLength &&
      !_controlCharacter.hasMatch(displayName);
}
