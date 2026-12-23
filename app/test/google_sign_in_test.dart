import 'dart:async';
import 'dart:ui' show CheckedState, Tristate;

import 'package:dawr/features/auth/auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/account_entry_harness.dart';
import 'support/app_harness.dart';
import 'support/flaky_auth_repository.dart';

void main() {
  group('A new Google account with a name', () {
    for (final (role, home) in [
      (AccountRole.customer, customerHome),
      (AccountRole.serviceProvider, providerHome),
    ]) {
      testWidgets('is registered as the ${role.name} chosen on Register', (
        tester,
      ) async {
        final auth = fakeAuth();
        await pumpDawrApp(tester, authRepository: auth);
        await openRegister(tester, role);
        await _tapGoogle(tester);

        expect(home, findsOneWidget);
        expect(auth.registrations, [
          (role: role, displayName: 'Dawr User', language: 'en'),
        ]);
        expect(auth.signUpEmails, isEmpty);
        await closeApp(tester);
      });
    }
  });

  group('A Google sign-in that does not complete', () {
    for (final (outcome, note) in [
      (GoogleSignInOutcome.canceled, _canceled),
      (GoogleSignInOutcome.declined, _declined),
      (GoogleSignInOutcome.failed, _failed),
    ]) {
      final isAlert = outcome == GoogleSignInOutcome.failed;

      testWidgets('leaves Register as it was when ${outcome.name}, ready to '
          'try again', (tester) async {
        final auth = fakeAuth();
        final semantics = tester.ensureSemantics();
        await pumpDawrApp(tester, authRepository: auth);
        await openRegister(tester, AccountRole.serviceProvider);
        await fillRegister(tester);
        auth.inner.nextGoogleOutcome = outcome;
        await _tapGoogle(tester);

        expect(registerScreen, findsOneWidget);
        expect(announced(tester), [note]);
        expect(alerts(tester), [if (isAlert) note]);
        expect(find.text(en.roleProviderLabel), findsOneWidget);
        expect(textIn(tester, en.nameLabel), 'Nour Hassan');
        expect(textIn(tester, en.emailLabel), testEmail);
        expect(textIn(tester, en.passwordLabel), testPassword);
        expect(isButtonEnabled(tester, en.registerProviderAction), isTrue);
        expect(auth.inner.currentUser, isNull);
        expect(auth.registrations, isEmpty);

        await _tapGoogle(tester);
        expect(providerHome, findsOneWidget);
        expect(auth.registrations.single.role, AccountRole.serviceProvider);
        semantics.dispose();
      });

      testWidgets('leaves Sign in as it was when ${outcome.name}', (
        tester,
      ) async {
        final auth = fakeAuth();
        final semantics = tester.ensureSemantics();
        await pumpDawrApp(tester, authRepository: auth);
        await tapButton(tester, en.getStartedAction);
        await chooseRole(tester, en.roleProviderLabel);
        await tapButton(tester, en.signInAction);
        await enterInField(tester, en.emailLabel, testEmail);
        await enterInField(tester, en.passwordLabel, testPassword);
        auth.inner.nextGoogleOutcome = outcome;
        await _tapGoogle(tester);

        expect(signInScreen, findsOneWidget);
        expect(announced(tester), [note]);
        expect(alerts(tester), [if (isAlert) note]);
        expect(textIn(tester, en.emailLabel), testEmail);
        expect(textIn(tester, en.passwordLabel), testPassword);
        expect(isButtonEnabled(tester, en.signInAction), isTrue);
        expect(auth.inner.currentUser, isNull);

        await _tapGoogle(tester);
        expect(roleStep, findsOneWidget);
        expect(checkedState(tester, providerCard), CheckedState.isTrue);
        semantics.dispose();
      });

      testWidgets('offers Google and email on Welcome when ${outcome.name}', (
        tester,
      ) async {
        final auth = fakeAuth();
        final semantics = tester.ensureSemantics();
        await pumpDawrApp(tester, authRepository: auth);
        expect(find.text('Sign in with email'), findsNothing);
        auth.inner.nextGoogleOutcome = outcome;
        await _tapGoogle(tester);

        expect(welcomeScreen, findsOneWidget);
        expect(announced(tester), [note]);
        expect(alerts(tester), [if (isAlert) note]);
        expect(auth.inner.currentUser, isNull);
        await tapButton(tester, 'Sign in with email');
        expect(signInScreen, findsOneWidget);

        await goBack(tester);
        await _tapGoogle(tester);
        expect(roleStep, findsOneWidget);
        semantics.dispose();
      });
    }

    testWidgets('still lets the form create an email account', (tester) async {
      final auth = fakeAuth()
        ..signUpGate = Completer<void>()
        ..inner.nextGoogleOutcome = GoogleSignInOutcome.canceled;
      await pumpDawrApp(tester, authRepository: auth);
      await openRegister(tester, AccountRole.customer);
      await fillRegister(tester);
      await _tapGoogle(tester);
      await tapButton(tester, en.registerCustomerAction);
      // The earlier result doesn't sit next to the new submission.
      expect(find.text(_canceled), findsNothing);

      auth.signUpGate!.complete();
      await tester.pumpAndSettle();
      expect(customerHome, findsOneWidget);
      expect(auth.registrations.single.displayName, 'Nour Hassan');
      await closeApp(tester);
    });

    for (final (screen, submit, open) in [
      (
        'Register',
        en.registerCustomerAction,
        (WidgetTester tester) => openRegister(tester, AccountRole.customer),
      ),
      (
        'Sign in',
        en.signInAction,
        (WidgetTester tester) => tapButton(tester, en.signInAction),
      ),
    ]) {
      testWidgets('gives way to the mistakes in the $screen form', (
        tester,
      ) async {
        final auth = fakeAuth()
          ..inner.nextGoogleOutcome = GoogleSignInOutcome.canceled;
        await pumpDawrApp(tester, authRepository: auth);
        await open(tester);
        await _tapGoogle(tester);
        expect(find.text(_canceled), findsOneWidget);

        await tapButton(tester, submit);
        expect(find.text(en.emailInvalid), findsOneWidget);
        expect(find.text(_canceled), findsNothing);
      });
    }

    testWidgets('replaces what Register was saying about its form', (
      tester,
    ) async {
      final auth = fakeAuth();
      await createAccount(auth, AccountRole.customer);
      await pumpDawrApp(tester, authRepository: auth);
      await openRegister(tester, AccountRole.customer);
      await tapButton(tester, en.registerCustomerAction);
      expect(find.text(en.emailInvalid), findsOneWidget);

      auth.inner.nextGoogleOutcome = GoogleSignInOutcome.canceled;
      await _tapGoogle(tester);
      expect(find.text(en.emailInvalid), findsNothing);
      expect(find.text(en.nameInvalid('2', '50')), findsNothing);
      expect(find.text(en.passwordInvalid('8')), findsNothing);

      await fillRegister(tester);
      await tapButton(tester, en.registerCustomerAction);
      expect(find.text(en.registerEmailRejected), findsOneWidget);
      auth.inner.nextGoogleOutcome = GoogleSignInOutcome.declined;
      await _tapGoogle(tester);
      expect(find.text(en.registerEmailRejected), findsNothing);
      expect(find.text(en.signInInsteadAction), findsNothing);
      expect(find.text(_declined), findsOneWidget);
    });

    testWidgets('replaces what Sign in was saying about its form', (
      tester,
    ) async {
      final auth = fakeAuth();
      await pumpDawrApp(tester, authRepository: auth);
      await tapButton(tester, en.signInAction);
      await tapButton(tester, en.signInAction);
      expect(find.text(en.emailInvalid), findsOneWidget);
      auth.inner.nextGoogleOutcome = GoogleSignInOutcome.canceled;
      await _tapGoogle(tester);
      expect(find.text(en.emailInvalid), findsNothing);
      expect(find.text(en.passwordInvalid('8')), findsNothing);

      await enterInField(tester, en.emailLabel, testEmail);
      await enterInField(tester, en.passwordLabel, testPassword);
      await tapButton(tester, en.signInAction);
      expect(find.text(en.signInFailed), findsOneWidget);
      expect(find.text(_canceled), findsNothing);
      auth.inner.nextGoogleOutcome = GoogleSignInOutcome.failed;
      await _tapGoogle(tester);
      expect(find.text(en.signInFailed), findsNothing);
      expect(find.text(_failed), findsOneWidget);
    });
  });

  group('A new Google account without a name', () {
    testWidgets('is asked only for a name, under the role chosen on Register', (
      tester,
    ) async {
      final auth = fakeAuth()..inner.googleSharesName = false;
      await pumpDawrApp(tester, authRepository: auth);
      await openRegister(tester, AccountRole.serviceProvider);
      await _tapGoogle(tester);

      expect(roleStep, findsOneWidget);
      expect(find.text('Add your display name'), findsOneWidget);
      expect(
        find.text(
          '$_provider didn’t share a name we can use. '
          'Enter the name Dawr should show for you.',
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          '${en.roleProviderLabel}\n${en.rolePermanentNote}',
        ),
        findsOneWidget,
      );
      expect(find.text(en.roleCustomerLabel), findsNothing);
      expect(find.text(en.signOutAction), findsNothing);
      expect(textIn(tester, en.nameLabel), isEmpty);
      expect(isButtonEnabled(tester, 'Cancel'), isTrue);
      expect(find.byTooltip('Back'), findsNothing);
      expect(auth.registrations, isEmpty);
    });

    testWidgets('takes a name of 2 to 50 characters, trimmed', (tester) async {
      final auth = fakeAuth()..inner.googleSharesName = false;
      await pumpDawrApp(tester, authRepository: auth);
      await openRegister(tester, AccountRole.customer);
      await _tapGoogle(tester);
      final error = en.nameInvalid('2', '50');

      for (final refused in ['', '   ', ' N ', 'n' * 51]) {
        await enterInField(tester, en.nameLabel, refused);
        await tapButton(tester, en.resumeAction);
        expect(find.text(error), findsOneWidget, reason: '"$refused"');
      }
      expect(auth.registrations, isEmpty);

      await enterInField(tester, en.nameLabel, 'n' * 50);
      expect(find.text(error), findsNothing);
      await enterInField(tester, en.nameLabel, '  No  ');
      await tapButton(tester, en.resumeAction);
      expect(customerHome, findsOneWidget);
      expect(auth.registrations, [
        (role: AccountRole.customer, displayName: 'No', language: 'en'),
      ]);
      await closeApp(tester);
    });

    testWidgets('accepts a name of exactly 50 characters', (tester) async {
      final auth = fakeAuth()..inner.googleSharesName = false;
      await pumpDawrApp(tester, authRepository: auth);
      await openRegister(tester, AccountRole.serviceProvider);
      await _tapGoogle(tester);
      await enterInField(tester, en.nameLabel, 'n' * 50);
      await tapButton(tester, en.resumeAction);
      expect(providerHome, findsOneWidget);
      expect(auth.registrations.single.displayName, 'n' * 50);
    });

    testWidgets('is signed out by Cancel, which forgets the role and name', (
      tester,
    ) async {
      final auth = fakeAuth()..inner.googleSharesName = false;
      await pumpDawrApp(tester, authRepository: auth);
      await openRegister(tester, AccountRole.customer);
      await _tapGoogle(tester);
      await enterInField(tester, en.nameLabel, 'Nour Hassan');
      await tapButton(tester, 'Cancel');

      expect(welcomeScreen, findsOneWidget);
      expect(auth.inner.currentUser, isNull);
      expect(auth.registrations, isEmpty);
      await tapButton(tester, en.getStartedAction);
      expect(isButtonEnabled(tester, en.continueAction), isFalse);
      expect(checkedState(tester, customerCard), CheckedState.isFalse);
    });

    testWidgets('is asked for one when Google shares one that is too long', (
      tester,
    ) async {
      final auth = fakeAuth();
      auth.inner.setActiveSession(
        user: AuthUser(
          uid: 'long_name',
          email: 'google.user@example.com',
          emailVerified: true,
          displayName: 'n' * 51,
          lastAuthAt: DateTime.utc(2026, 12, 20, 12),
        ),
      );
      await auth.inner.signOut();
      await pumpDawrApp(tester, authRepository: auth);
      await openRegister(tester, AccountRole.serviceProvider);
      await _tapGoogle(tester);

      expect(find.text('Add your display name'), findsOneWidget);
      expect(textIn(tester, en.nameLabel), 'n' * 51);
      expect(auth.registrations, isEmpty);
      await enterInField(tester, en.nameLabel, 'Nour Hassan');
      await tapButton(tester, en.resumeAction);
      expect(providerHome, findsOneWidget);
      expect(auth.registrations.single.displayName, 'Nour Hassan');
    });

    testWidgets('keeps a name already typed on Register', (tester) async {
      final auth = fakeAuth()..inner.googleSharesName = false;
      await pumpDawrApp(tester, authRepository: auth);
      await openRegister(tester, AccountRole.customer);
      await enterInField(tester, en.nameLabel, 'Nour Hassan');
      await _tapGoogle(tester);
      expect(textIn(tester, en.nameLabel), 'Nour Hassan');
    });

    testWidgets('keeps the name step when registering the name fails', (
      tester,
    ) async {
      final auth = fakeAuth()
        ..inner.googleSharesName = false
        ..registerErrors.add(unavailable);
      await pumpDawrApp(tester, authRepository: auth);
      await openRegister(tester, AccountRole.customer);
      await _tapGoogle(tester);
      await enterInField(tester, en.nameLabel, 'Nour Hassan');
      await tapButton(tester, en.resumeAction);
      expect(find.text(en.errorServiceUnavailable), findsOneWidget);
      expect(find.text('Add your display name'), findsOneWidget);

      await tapButton(tester, en.resumeAction);
      expect(customerHome, findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('gets the full step after a restart', (tester) async {
      final preferences = MemoryPreferences();
      final auth = fakeAuth()..inner.googleSharesName = false;
      await pumpDawrApp(tester, authRepository: auth, preferences: preferences);
      await openRegister(tester, AccountRole.customer);
      await _tapGoogle(tester);
      await tester.pumpWidget(const SizedBox.shrink());

      await pumpDawrApp(tester, authRepository: auth, preferences: preferences);
      expect(find.text(en.resumeTitle), findsOneWidget);
      expect(checkedState(tester, customerCard), CheckedState.isFalse);
      expect(find.text(en.signOutAction), findsOneWidget);
    });
  });

  group('An existing Google account', () {
    for (final (screen, open) in [
      ('Welcome', (WidgetTester tester) async {}),
      (
        'Register',
        (WidgetTester tester) =>
            openRegister(tester, AccountRole.serviceProvider),
      ),
      ('Sign in', (WidgetTester tester) => tapButton(tester, en.signInAction)),
    ]) {
      testWidgets('opens its saved role from $screen, whatever was picked', (
        tester,
      ) async {
        final auth = fakeAuth();
        await _createGoogleAccount(auth, AccountRole.customer);
        await pumpDawrApp(tester, authRepository: auth);
        await open(tester);
        await _tapGoogle(tester);
        expect(customerHome, findsOneWidget);
        expect(auth.registrations, isEmpty);
        await closeApp(tester);
      });
    }
  });

  group('A new Google user who has not picked a role on this screen', () {
    testWidgets('is asked for one from Welcome', (tester) async {
      final auth = fakeAuth();
      await pumpDawrApp(tester, authRepository: auth);
      await _tapGoogle(tester);
      expect(roleStep, findsOneWidget);
      expect(find.text(en.resumeTitle), findsOneWidget);
      expect(textIn(tester, en.nameLabel), 'Dawr User');
      expect(isButtonEnabled(tester, en.resumeAction), isFalse);
      expect(auth.registrations, isEmpty);
    });

    testWidgets('is asked from Sign in, with the earlier pick preselected', (
      tester,
    ) async {
      final auth = fakeAuth();
      await pumpDawrApp(tester, authRepository: auth);
      await tapButton(tester, en.getStartedAction);
      await chooseRole(tester, en.roleProviderLabel);
      await tapButton(tester, en.signInAction);
      await _tapGoogle(tester);

      expect(roleStep, findsOneWidget);
      expect(checkedState(tester, providerCard), CheckedState.isTrue);
      expect(auth.registrations, isEmpty);
      await tapButton(tester, en.resumeAction);
      expect(providerHome, findsOneWidget);
    });

    testWidgets('is asked for role and name when the account shares none', (
      tester,
    ) async {
      final auth = fakeAuth()..inner.googleSharesName = false;
      await pumpDawrApp(tester, authRepository: auth);
      await _tapGoogle(tester);
      expect(find.text(en.resumeTitle), findsOneWidget);
      expect(textIn(tester, en.nameLabel), isEmpty);
      expect(find.text(en.signOutAction), findsOneWidget);
    });
  });

  group('While Google is connecting', () {
    testWidgets('Welcome locks every way in and sends one request', (
      tester,
    ) async {
      final auth = fakeAuth()
        ..googleGate = Completer<void>()
        ..profileGate = Completer<void>();
      final semantics = tester.ensureSemantics();
      await pumpDawrApp(tester, authRepository: auth, reduceMotion: false);
      await _doubleTapGoogle(tester);

      expect(announced(tester), [_connecting]);
      expect(_isGoogleEnabled(tester), isFalse);
      expect(isButtonEnabled(tester, en.getStartedAction), isFalse);
      expect(isButtonEnabled(tester, en.signInAction), isFalse);
      expect(isButtonEnabled(tester, en.settingsTitle), isFalse);

      auth.googleGate!.complete();
      await expectStays(tester, welcomeScreen);
      auth.profileGate!.complete();
      await tester.pumpAndSettle();
      expect(roleStep, findsOneWidget);
      expect(auth.googleSignIns, 1);
      semantics.dispose();
    });

    testWidgets('Register holds the form and says so once', (tester) async {
      final auth = fakeAuth()
        ..googleGate = Completer<void>()
        ..profileGate = Completer<void>()
        ..registerGate = Completer<void>();
      final semantics = tester.ensureSemantics();
      await pumpDawrApp(tester, authRepository: auth, reduceMotion: false);
      await openRegister(tester, AccountRole.customer);
      await fillRegister(tester);
      await _doubleTapGoogle(tester);

      expect(announced(tester), [_connecting]);
      expect(_isGoogleEnabled(tester), isFalse);
      expect(isButtonEnabled(tester, en.registerCustomerAction), isFalse);
      expect(find.text(en.registerPending), findsNothing);
      await expectHeld(tester, registerScreen, submitWith: en.passwordLabel);

      auth.googleGate!.complete();
      await expectStays(tester, registerScreen);
      auth.profileGate!.complete();
      await expectStays(tester, registerScreen);
      auth.profileGate = Completer<void>();
      auth.registerGate!.complete();
      await expectStays(tester, registerScreen);
      auth.profileGate!.complete();
      await expectNoDetour(tester, until: customerHome);
      expect(auth.googleSignIns, 1);
      expect(auth.registrations, hasLength(1));
      semantics.dispose();
      await closeApp(tester);
    });

    testWidgets('Sign in holds the form and opens the saved role', (
      tester,
    ) async {
      final auth = fakeAuth()
        ..googleGate = Completer<void>()
        ..profileGate = Completer<void>();
      await _createGoogleAccount(auth, AccountRole.customer);
      final semantics = tester.ensureSemantics();
      await pumpDawrApp(tester, authRepository: auth, reduceMotion: false);
      await tapButton(tester, en.signInAction);
      await _doubleTapGoogle(tester);

      expect(announced(tester), [_connecting]);
      expect(_isGoogleEnabled(tester), isFalse);
      expect(isButtonEnabled(tester, en.signInAction), isFalse);
      expect(find.text(en.signInPending), findsNothing);
      await expectHeld(tester, signInScreen, submitWith: en.passwordLabel);

      auth.googleGate!.complete();
      await expectStays(tester, signInScreen);
      auth.profileGate!.complete();
      await expectNoDetour(tester, until: customerHome);
      expect(auth.googleSignIns, 1);
      semantics.dispose();
      await closeApp(tester);
    });
  });

  group('While an email submission is pending', () {
    testWidgets('Google is locked on Register', (tester) async {
      final auth = fakeAuth()..signUpGate = Completer<void>();
      final semantics = tester.ensureSemantics();
      await pumpDawrApp(tester, authRepository: auth);
      await openRegister(tester, AccountRole.customer);
      await fillRegister(tester);
      await tapButton(tester, en.registerCustomerAction);
      expect(_isGoogleEnabled(tester), isFalse);
      await _tapGoogle(tester);
      expect(auth.googleSignIns, 0);
      expect(announced(tester), [en.registerPending]);
      semantics.dispose();
    });

    testWidgets('Google is locked on Sign in', (tester) async {
      final auth = fakeAuth()..signInGate = Completer<void>();
      final semantics = tester.ensureSemantics();
      await pumpDawrApp(tester, authRepository: auth);
      await tapButton(tester, en.signInAction);
      await enterInField(tester, en.emailLabel, testEmail);
      await enterInField(tester, en.passwordLabel, testPassword);
      await tapButton(tester, en.signInAction);
      expect(_isGoogleEnabled(tester), isFalse);
      await _tapGoogle(tester);
      expect(auth.googleSignIns, 0);
      expect(announced(tester), [en.signInPending]);
      semantics.dispose();
    });
  });

  group('Offline', () {
    testWidgets('Google is disabled everywhere and nothing is sent later', (
      tester,
    ) async {
      final connectivity = SwitchableConnectivity();
      addTearDown(connectivity.close);
      final auth = fakeAuth();
      final semantics = tester.ensureSemantics();
      await pumpDawrApp(
        tester,
        authRepository: auth,
        connectivity: connectivity,
      );
      connectivity.online = false;
      await tester.pumpAndSettle();

      Future<void> expectDisabled() async {
        expect(_isGoogleEnabled(tester), isFalse);
        await _tapGoogle(tester);
      }

      await expectDisabled();
      await openRegister(tester, AccountRole.customer);
      await expectDisabled();
      await tapButton(tester, en.signInAction);
      await expectDisabled();

      connectivity.online = true;
      await tester.pumpAndSettle();
      expect(auth.googleSignIns, 0);
      expect(_isGoogleEnabled(tester), isTrue);
      semantics.dispose();
    });

    for (final (moment, gate) in [
      (
        'while Google is open',
        (FlakyAuthRepository auth) => auth.googleGate = Completer<void>(),
      ),
      (
        'before the profile is read',
        (FlakyAuthRepository auth) => auth.profileGate = Completer<void>(),
      ),
    ]) {
      testWidgets('losing the connection $moment never registers a role on '
          'reconnect', (tester) async {
        final connectivity = SwitchableConnectivity();
        addTearDown(connectivity.close);
        final auth = fakeAuth();
        final held = gate(auth);
        await pumpDawrApp(
          tester,
          authRepository: auth,
          connectivity: connectivity,
        );
        await openRegister(tester, AccountRole.customer);
        await _tapGoogle(tester);
        connectivity.online = false;
        await expectStays(tester, registerScreen);
        connectivity.online = true;
        await expectStays(tester, registerScreen);
        held.complete();
        await tester.pumpAndSettle();

        expect(auth.registrations, isEmpty);
        expect(roleStep, findsOneWidget);
        expect(checkedState(tester, customerCard), CheckedState.isTrue);
        expect(textIn(tester, en.nameLabel), 'Dawr User');
        await tapButton(tester, en.resumeAction);
        expect(customerHome, findsOneWidget);
        expect(auth.googleSignIns, 1);
        expect(auth.registrations, hasLength(1));
        await closeApp(tester);
      });
    }
  });

  group('After Google sign-in', () {
    testWidgets('a failed API-01 resumes at the role and Google name', (
      tester,
    ) async {
      final auth = fakeAuth()..registerErrors.add(unavailable);
      final semantics = tester.ensureSemantics();
      await pumpDawrApp(tester, authRepository: auth);
      await openRegister(tester, AccountRole.serviceProvider);
      await enterInField(tester, en.nameLabel, 'Someone Else');
      await _tapGoogle(tester);

      expect(find.text(en.resumeTitle), findsOneWidget);
      expect(announced(tester), [en.errorServiceUnavailable]);
      expect(checkedState(tester, providerCard), CheckedState.isTrue);
      expect(textIn(tester, en.nameLabel), 'Dawr User');
      await tapButton(tester, en.resumeAction);
      expect(providerHome, findsOneWidget);
      expect(auth.googleSignIns, 1);
      expect(auth.registrations, hasLength(2));
      semantics.dispose();
    });

    testWidgets('a failed profile read is not mistaken for a new account', (
      tester,
    ) async {
      final auth = fakeAuth()..profileErrors.add(unavailable);
      await pumpDawrApp(tester, authRepository: auth);
      await openRegister(tester, AccountRole.customer);
      await _tapGoogle(tester);
      expect(sessionErrorScreen, findsOneWidget);
      expect(auth.registrations, isEmpty);
    });

    testWidgets('an unexpected error reads as a failed attempt', (
      tester,
    ) async {
      final auth = fakeAuth()..googleErrors.add(StateError('synthetic'));
      final semantics = tester.ensureSemantics();
      await pumpDawrApp(tester, authRepository: auth);
      await _tapGoogle(tester);
      expect(welcomeScreen, findsOneWidget);
      expect(announced(tester), [_failed]);
      expect(alerts(tester), [_failed]);
      expect(find.textContaining('synthetic'), findsNothing);
      await _tapGoogle(tester);
      expect(roleStep, findsOneWidget);
      semantics.dispose();
    });
  });
}

/// Registers the named Google account under [role] and leaves nobody signed in.
Future<void> _createGoogleAccount(
  FlakyAuthRepository auth,
  AccountRole role,
) async {
  await auth.inner.signInWithGoogle();
  await auth.inner.registerUser(
    role: role,
    displayName: 'Dawr User',
    language: 'en',
  );
  await auth.inner.signOut();
}

Future<void> _doubleTapGoogle(WidgetTester tester) async {
  await tester.ensureVisible(_google);
  await tester.pumpAndSettle();
  await tester.tap(_google);
  await tester.tap(_google);
  await tester.pumpAndSettle();
}

/// What TalkBack is told about the Google button.
bool _isGoogleEnabled(WidgetTester tester) {
  final data = tester
      .getSemantics(find.bySemanticsLabel('Continue with $_provider'))
      .getSemanticsData();
  expect(data.flagsCollection.isButton, isTrue);
  return data.flagsCollection.isEnabled == Tristate.isTrue;
}

const _connecting = 'Connecting to $_provider…';
const _provider = '\u2066Google\u2069';
const _canceled =
    '$_provider sign-in was canceled. You’re still signed out. '
    'Try $_provider again or use your email.';
const _declined =
    '$_provider permission wasn’t granted, so you’re still signed out. '
    'Use your email or try $_provider again.';
const _failed =
    '$_provider sign-in failed. You’re still signed out. '
    'Try $_provider again or use your email.';

final _google = find.byType(GoogleSignInButton);

Future<void> _tapGoogle(WidgetTester tester) => scrollAndTap(tester, _google);
