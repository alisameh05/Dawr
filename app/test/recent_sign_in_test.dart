import 'package:dawr/features/auth/auth.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final signedInAt = DateTime.utc(2026, 12, 20, 12);

  for (final (age, recent) in [
    (Duration.zero, true),
    (const Duration(seconds: 299), true),
    (const Duration(seconds: 300), true),
    (const Duration(seconds: 300, microseconds: 1), false),
    (const Duration(seconds: 301), false),
    // A device clock behind the server's.
    (const Duration(seconds: -5), true),
  ]) {
    test('a sign-in $age ago is ${recent ? 'recent' : 'too old'}', () {
      expect(isRecentSignIn(signedInAt, signedInAt.add(age)), recent);
    });
  }
}
