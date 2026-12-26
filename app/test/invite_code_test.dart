import 'package:dawr/core/domain/invite_code.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('R-04 invite code is trimmed, uppercased and allows L', () {
    expect(normalizeInviteCode('  w4l9r2np \n'), 'W4L9R2NP');
    expect(isInviteCode(' w4l9r2np '), isTrue);
    expect(isInviteCode('W4K9R2NP'), isTrue);
    expect(isInviteCode('W4L9R2N'), isFalse);
    expect(isInviteCode('W4L9R2NPX'), isFalse);
    expect(isInviteCode('W4L9-2NP'), isFalse);
    expect(isInviteCode(''), isFalse);
  });

  test('six valid code characters are flagged as Queue-code length', () {
    expect(isQueueLengthCode(' k7m4p9 '), isTrue);
    expect(isQueueLengthCode('K7L4P9'), isTrue);
    expect(isQueueLengthCode('W4L9R2NP'), isFalse);
    expect(isQueueLengthCode('K7M4P'), isFalse);
    expect(isQueueLengthCode('K704P9'), isFalse);
  });

  test('disallowed characters are named in uppercase, never flagging L', () {
    for (final (typed, named) in [
      ('0', '0'),
      ('w4o', 'O'),
      ('AB1O', '1'),
      ('i', 'I'),
      ('w4l-r2np', '-'),
      ('w4l9 r2np', ' '),
    ]) {
      expect(disallowedInviteCodeCharacter(typed), named, reason: typed);
      expect(isInviteCode(typed), isFalse);
    }
    expect(disallowedInviteCodeCharacter('w4l9r2np'), isNull);
  });
}
