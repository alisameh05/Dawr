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
