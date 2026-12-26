/// The six-character Fallback Queue Code (R-08). Its alphabet leaves out 0, O,
/// 1, I and L, which are easy to misread on a desk sign.
library;

final _code = RegExp(r'^[A-HJ-KM-NP-Z2-9]{6}$');
final _lookAlike = RegExp('[0O1IL]');

/// What the server compares: codes are read in either case.
String normalizeQueueCode(String typed) => typed.trim().toUpperCase();

bool isQueueCode(String typed) => _code.hasMatch(normalizeQueueCode(typed));

/// The first character no code contains, or null when there is none.
String? disallowedQueueCodeCharacter(String typed) =>
    _lookAlike.firstMatch(normalizeQueueCode(typed))?[0];

/// Groups a normalized Fallback Queue Code into pairs for visual display
/// (`K7DM3A` -> `K7 DM 3A`). Callers must still copy or send the plain code.
String formatQueueCodePairs(String code) {
  final normalized = normalizeQueueCode(code);
  final pairs = <String>[];
  for (var i = 0; i < normalized.length; i += 2) {
    final end = i + 2 < normalized.length ? i + 2 : normalized.length;
    pairs.add(normalized.substring(i, end));
  }
  return pairs.join(' ');
}

/// Characters separated for letter-by-letter display or TalkBack reading
/// (`K7DM3A` -> `['K', '7', 'D', 'M', '3', 'A']`).
List<String> queueCodeCharacters(String code) =>
    normalizeQueueCode(code).split('');
