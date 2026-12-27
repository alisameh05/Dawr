/// The eight-character Staff invite code (R-04, API-09). Its alphabet leaves
/// out 0, O, 1 and I, and allows L (unlike six-character Fallback Queue Codes).
library;

final _inviteCode = RegExp(r'^[A-HJ-NP-Z2-9]{8}$');
final _queueLengthInviteChars = RegExp(r'^[A-HJ-NP-Z2-9]{6}$');
final _disallowed = RegExp(r'[^A-HJ-NP-Z2-9]');

/// What the server compares: trimmed and uppercased.
String normalizeInviteCode(String typed) => typed.trim().toUpperCase();

/// Whether [typed] is a valid eight-character Staff invite code.
bool isInviteCode(String typed) =>
    _inviteCode.hasMatch(normalizeInviteCode(typed));

/// Whether [typed] has six valid code characters — the length of a Fallback
/// Queue Code, which cannot be redeemed as a Staff invite.
bool isQueueLengthCode(String typed) =>
    _queueLengthInviteChars.hasMatch(normalizeInviteCode(typed));

/// The first character not allowed in a Staff invite code (in uppercase), or
/// `null` when every character is valid.
String? disallowedInviteCodeCharacter(String typed) =>
    _disallowed.firstMatch(normalizeInviteCode(typed))?[0];

/// Characters separated for letter-by-letter display or TalkBack reading
/// (`W4K9R2NP` -> `['W', '4', 'K', '9', 'R', '2', 'N', 'P']`).
List<String> inviteCodeCharacters(String code) =>
    normalizeInviteCode(code).split('');
