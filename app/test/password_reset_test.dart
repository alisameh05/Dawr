import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/account_entry_harness.dart';
import 'support/app_harness.dart';
import 'support/flaky_auth_repository.dart';

void main() {
  const sentBody =
      'If an account matches that email, you’ll receive a reset link. Check '
      'your inbox and spam folder.';

  testWidgets('registered and unregistered emails read the same', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final auth = fakeAuth();
    await createAccount(auth, AccountRole.customer);
    await pumpDawrApp(tester, authRepository: auth);
    await tapButton(tester, en.signInAction);

    final readings = <(List<String>, List<String>)>[];
    for (final email in [testEmail, 'nobody@example.com']) {
      await tapButton(tester, 'Forgot password?');
      expect(resetScreen, findsOneWidget);
      expect(find.text('Reset your password'), findsOneWidget);
      await enterInField(tester, en.emailLabel, ' $email ');
      await tapButton(tester, 'Send reset link');

      expect(find.text('Check your email'), findsOneWidget);
      expect(find.text(sentBody), findsOneWidget);
      expect(find.textContaining(email), findsNothing);
      readings.add((announced(tester), alerts(tester)));
      await tapButton(tester, 'Back to sign in');
      expect(signInScreen, findsOneWidget);
    }

    expect(readings.first.$1, [sentBody]);
    expect(readings.first.$2, isEmpty);
    expect(readings.last.$1, [sentBody]);
    expect(readings.last.$2, isEmpty);
    expect(auth.resetEmails, [testEmail, 'nobody@example.com']);
    semantics.dispose();
  });

  testWidgets('a pending request is sent once and holds the form', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final auth = fakeAuth()..resetGate = Completer<void>();
    await pumpDawrApp(tester, authRepository: auth, reduceMotion: false);
    await _openReset(tester);
    await enterInField(tester, en.emailLabel, testEmail);

    final submit = buttonLabeled('Send reset link');
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(announced(tester), ['Sending…']);
    expect(isButtonEnabled(tester, 'Sending…'), isFalse);
    expect(isButtonEnabled(tester, 'Back to sign in'), isFalse);
    expect(textIn(tester, en.emailLabel), testEmail);
    await expectHeld(tester, resetScreen, submitWith: en.emailLabel);

    auth.resetGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Check your email'), findsOneWidget);
    expect(auth.resetEmails, [testEmail]);
    semantics.dispose();
  });

  testWidgets('an invalid email is explained at its field and not sent', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final auth = fakeAuth();
    await pumpDawrApp(tester, authRepository: auth);
    await _openReset(tester);
    await enterInField(tester, en.emailLabel, 'nour@');
    await tapButton(tester, 'Send reset link');

    expect(announced(tester), [en.emailInvalid]);
    expect(alerts(tester), [en.emailInvalid]);
    expect(textIn(tester, en.emailLabel), 'nour@');
    expect(auth.resetEmails, isEmpty);

    await enterInField(tester, en.emailLabel, testEmail);
    expect(find.text(en.emailInvalid), findsNothing);
    semantics.dispose();
  });

  testWidgets('every failure reads the same and waits for Retry', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final errors = <Object>[
      unavailable,
      const ApiFailure(errorCode: 'not_found'),
      const ApiFailure(errorCode: 'unauthenticated'),
      const ApiFailure(
        errorCode: 'rate_limited',
        params: {'retryAfterSeconds': 30},
      ),
      StateError('synthetic'),
    ];
    final auth = fakeAuth()..resetErrors.addAll(errors);
    await pumpDawrApp(tester, authRepository: auth);
    await _openReset(tester);
    await enterInField(tester, en.emailLabel, testEmail);
    const neutral =
        'We couldn’t send your reset request right now. Please try again.';

    var action = 'Send reset link';
    for (var attempt = 1; attempt <= 5; attempt++) {
      await tapButton(tester, action);
      action = 'Retry';
      expect(announced(tester), [neutral]);
      expect(alerts(tester), [neutral]);
      expect(textIn(tester, en.emailLabel), testEmail);
      expect(auth.resetEmails, hasLength(attempt));
    }
    await tapButton(tester, 'Retry');
    expect(find.text('Check your email'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('an email the server refuses is explained at its field', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final auth = fakeAuth()
      ..resetErrors.add(
        const ApiFailure(
          errorCode: 'invalid_input',
          params: {'field': 'email'},
        ),
      );
    await pumpDawrApp(tester, authRepository: auth);
    await _openReset(tester);
    await enterInField(tester, en.emailLabel, testEmail);
    await tapButton(tester, 'Send reset link');

    expect(announced(tester), [en.emailInvalid]);
    expect(textIn(tester, en.emailLabel), testEmail);
    expect(buttonLabeled('Send reset link'), findsOneWidget);
    await enterInField(tester, en.emailLabel, 'mona@example.com');
    expect(find.text(en.emailInvalid), findsNothing);
    semantics.dispose();
  });

  testWidgets('offline keeps the email and sends nothing on reconnect', (
    tester,
  ) async {
    final connectivity = SwitchableConnectivity();
    addTearDown(connectivity.close);
    final auth = fakeAuth();
    await pumpDawrApp(tester, authRepository: auth, connectivity: connectivity);
    await _openReset(tester);
    await enterInField(tester, en.emailLabel, testEmail);
    connectivity.online = false;
    await tester.pumpAndSettle();
    const offline =
        'You’re offline. Connect to the internet to request a link. Nothing '
        'is sent automatically.';
    expect(find.text(offline), findsOneWidget);
    expect(isButtonEnabled(tester, 'Send reset link'), isFalse);
    // The keyboard can't get past the disabled button.
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    connectivity.online = true;
    await tester.pumpAndSettle();
    expect(find.text(offline), findsNothing);
    expect(textIn(tester, en.emailLabel), testEmail);
    expect(isButtonEnabled(tester, 'Send reset link'), isTrue);
    expect(auth.resetEmails, isEmpty);
  });

  testWidgets('the confirmation starts at its title, however far the form was '
      'scrolled', (tester) async {
    await pumpDawrApp(
      tester,
      authRepository: fakeAuth(),
      textScale: 2,
      viewport: const Size(360, 640),
    );
    await _openReset(tester);
    await enterInField(tester, en.emailLabel, testEmail);
    await tapButton(tester, 'Send reset link');
    expect(find.text('Check your email').hitTestable(), findsOneWidget);
  });

  testWidgets('the keyboard action sends the request', (tester) async {
    final auth = fakeAuth();
    await pumpDawrApp(tester, authRepository: auth);
    await _openReset(tester);
    await enterInField(tester, en.emailLabel, testEmail);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Check your email'), findsOneWidget);
    expect(auth.resetEmails, [testEmail]);
  });

  testWidgets('what was typed on Sign in is still there on the way back', (
    tester,
  ) async {
    await pumpDawrApp(tester, authRepository: fakeAuth());
    await tapButton(tester, en.signInAction);
    await enterInField(tester, en.emailLabel, testEmail);
    await enterInField(tester, en.passwordLabel, testPassword);
    await tapButton(tester, 'Forgot password?');
    // Nothing is carried over.
    expect(textIn(tester, en.emailLabel), isEmpty);

    await tapButton(tester, 'Back to sign in');
    expect(textIn(tester, en.emailLabel), testEmail);
    expect(textIn(tester, en.passwordLabel), testPassword);
  });

  testWidgets('a link straight to reset returns to Sign in over Welcome', (
    tester,
  ) async {
    await pumpDawrApp(
      tester,
      authRepository: fakeAuth(),
      initialLocation: AppRoutes.passwordReset,
    );
    expect(resetScreen, findsOneWidget);
    await tapButton(tester, 'Back to sign in');
    expect(signInScreen, findsOneWidget);
    await goBack(tester);
    expect(welcomeScreen, findsOneWidget);
  });

  testWidgets('a signed-in account is sent home from reset', (tester) async {
    await pumpDawrApp(
      tester,
      authRepository: fakeAuth(signedInAs: AccountRole.customer),
      initialLocation: AppRoutes.passwordReset,
    );
    expect(customerHome, findsOneWidget);
    expect(resetScreen, findsNothing);
    await closeApp(tester);
  });
}

Future<void> _openReset(WidgetTester tester) async {
  await tapButton(tester, en.signInAction);
  await tapButton(tester, 'Forgot password?');
}
