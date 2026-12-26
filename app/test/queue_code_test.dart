import 'package:dawr/core/domain/queue_code.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('R-08 a code is trimmed and read in either case', () {
    expect(normalizeQueueCode('  k7m4p9 \n'), 'K7M4P9');
    expect(isQueueCode(' k7m4p9 '), isTrue);
    expect(isQueueCode('K7M4P'), isFalse);
    expect(isQueueCode('K7M4P99'), isFalse);
    expect(isQueueCode('K7M-P9'), isFalse);
    expect(isQueueCode(''), isFalse);
  });

  test('the first look-alike character is named in uppercase', () {
    for (final (typed, named) in [
      ('0', '0'),
      ('k7o', 'O'),
      ('AB1O', '1'),
      ('i', 'I'),
      ('abcl', 'L'),
    ]) {
      expect(disallowedQueueCodeCharacter(typed), named, reason: typed);
      expect(isQueueCode(typed), isFalse);
    }
    expect(disallowedQueueCodeCharacter('k7m4p9'), isNull);
    expect(disallowedQueueCodeCharacter('K-'), isNull);
  });

  test('formats code into LTR pairs and individual characters', () {
    expect(formatQueueCodePairs('k7dm3a'), 'K7 DM 3A');
    expect(queueCodeCharacters('k7dm3a'), ['K', '7', 'D', 'M', '3', 'A']);
  });
}
