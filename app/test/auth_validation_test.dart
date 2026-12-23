import 'package:dawr/features/auth/auth.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (email, valid) in [
    ('nour@example.com', true),
    ('  nour@example.com ', true),
    ('nour.hassan+dawr@mail.example.com', true),
    ('', false),
    ('nour', false),
    ('nour@', false),
    ('nour@example', false),
    ('@example.com', false),
    ('nour hassan@example.com', false),
    ('nour@@example.com', false),
  ]) {
    test('"$email" is ${valid ? 'a valid' : 'an invalid'} email', () {
      expect(isValidEmail(email), valid);
    });
  }

  test('a password needs 8 characters and keeps its spaces', () {
    expect(isValidPassword('1234567'), isFalse);
    expect(isValidPassword('12345678'), isTrue);
    expect(isValidPassword(' 123456 '), isTrue);
  });

  test('a name needs 2 to 50 characters after trimming', () {
    expect(isValidDisplayName(' N '), isFalse);
    expect(isValidDisplayName(' نو '), isTrue);
    expect(isValidDisplayName(' ${'n' * 50} '), isTrue);
    expect(isValidDisplayName('n' * 51), isFalse);
    // The backend counts UTF-16 units and refuses control characters.
    expect(isValidDisplayName('👋'), isTrue);
    expect(isValidDisplayName('Nour\nHassan'), isFalse);
  });
}
