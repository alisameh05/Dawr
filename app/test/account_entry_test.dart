import 'dart:async';
import 'dart:ui' show CheckedState;

import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/account_entry_harness.dart';
import 'support/app_harness.dart';
import 'support/flaky_auth_repository.dart';

void main() {
  group('Session restore', () {
    testWidgets('says that the account is being checked', (tester) async {
      final auth = fakeAuth(signedInAs: AccountRole.customer)
        ..profileGate = Completer<void>();
      await pumpDawrApp(tester, authRepository: auth);
      expect(find.byKey(const Key('dawr_launch_marker')), findsOneWidget);
      expect(find.text('Restoring your account…'), findsOneWidget);

      auth.profileGate!.complete();
      await tester.pumpAndSettle();
      expect(customerHome, findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('checking the account does not move the mark', (tester) async {
      final logo = find.bySemanticsLabel('Dawr logo');
      await pumpDawrApp(
        tester,
        authRepository: PendingAuthRepository(),
        settle: false,
        textScale: 2,
      );
      expect(find.text('Restoring your account…'), findsNothing);
      final before = tester.getCenter(logo);
      await tester.pumpAndSettle();
      expect(find.text('Restoring your account…'), findsOneWidget);
      expect(tester.getCenter(logo), before);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed check offers Retry, which checks again', (
      tester,
    ) async {
      final auth = fakeAuth(signedInAs: AccountRole.customer)
        ..profileErrors.addAll([unavailable, unavailable]);
      final semantics = tester.ensureSemantics();
      await pumpDawrApp(tester, authRepository: auth);
      expect(sessionErrorScreen, findsOneWidget);
      expect(alerts(tester), [en.sessionErrorBody]);
      expect(announced(tester), [en.sessionErrorBody]);
      semantics.dispose();
      expect(find.byKey(const Key('dawr_launch_marker')), findsNothing);

      await tapButton(tester, en.retryAction);
      expect(sessionErrorScreen, findsOneWidget);

      auth.profileGate = Completer<void>();
      await tapButton(tester, en.retryAction);
      expect(find.text('Restoring your account…'), findsOneWidget);
      auth.profileGate!.complete();
      await tester.pumpAndSettle();
      expect(customerHome, findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('a deep link still opens after a failed check and Retry', (
      tester,
    ) async {
      final auth = fakeAuth(signedInAs: AccountRole.customer)
        ..profileErrors.add(unavailable);
      await pumpDawrApp(
        tester,
        authRepository: auth,
        initialLocation: AppRoutes.customerHistory,
      );
      expect(sessionErrorScreen, findsOneWidget);

      await tapButton(tester, en.retryAction);
      expect(find.text(en.customerHistoryPlaceholder), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('Sign in after a failed check opens sign-in over Welcome', (
      tester,
    ) async {
      final auth = fakeAuth(signedInAs: AccountRole.customer)
        ..profileErrors.add(unavailable)
        ..signOutErrors.add(unavailable);
      await pumpDawrApp(
        tester,
        authRepository: auth,
        initialLocation: AppRoutes.customerHistory,
      );
      await tapButton(tester, en.signInAction);
      expect(sessionErrorScreen, findsOneWidget);
      expect(find.text(en.errorServiceUnavailable), findsOneWidget);

      await tapButton(tester, en.signInAction);
      expect(signInScreen, findsOneWidget);
      expect(auth.currentUser, isNull);
      await goBack(tester);
      expect(welcomeScreen, findsOneWidget);
    });

    testWidgets('a check that failed offline recovers on reconnect', (
      tester,
    ) async {
      final connectivity = SwitchableConnectivity()..online = false;
      addTearDown(connectivity.close);
      final auth = fakeAuth(signedInAs: AccountRole.customer)
        ..profileErrors.add(unavailable);
      await pumpDawrApp(
        tester,
        authRepository: auth,
        connectivity: connectivity,
      );
      expect(sessionErrorScreen, findsOneWidget);
      expect(isButtonEnabled(tester, en.signInAction), isFalse);
      expect(find.text(en.signInOffline), findsOneWidget);

      connectivity.online = true;
      await tester.pumpAndSettle();
      expect(customerHome, findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('an empty device cache does not prove there is no profile', (
      tester,
    ) async {
      final connectivity = SwitchableConnectivity();
      addTearDown(connectivity.close);
      final auth = fakeAuth(signedIn: true)..profileFromCache = true;
      await pumpDawrApp(
        tester,
        authRepository: auth,
        connectivity: connectivity,
      );
      expect(find.text('Restoring your account…'), findsOneWidget);

      connectivity.online = false;
      await tester.pumpAndSettle();
      expect(sessionErrorScreen, findsOneWidget);

      auth.profileFromCache = false;
      connectivity.online = true;
      await tester.pumpAndSettle();
      expect(roleStep, findsOneWidget);
    });
  });

  group('Welcome and role choice', () {
    testWidgets('Welcome switches the whole app between Arabic and English', (
      tester,
    ) async {
      final preferences = MemoryPreferences();
      await pumpDawrApp(tester, preferences: preferences);
      expect(checkedState(tester, 'English'), CheckedState.isTrue);
      expect(checkedState(tester, 'العربية'), CheckedState.isFalse);

      await tester.tap(find.text('العربية'));
      await tester.pumpAndSettle();
      expect(find.text('ابدأ الآن'), findsOneWidget);
      expect(
        Directionality.of(tester.element(welcomeScreen)),
        TextDirection.rtl,
      );
      expect(checkedState(tester, 'العربية'), CheckedState.isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      await pumpDawrApp(tester, preferences: preferences);
      expect(find.text('ابدأ الآن'), findsOneWidget);
    });

    testWidgets('a language that could not be saved is reverted and said so', (
      tester,
    ) async {
      await pumpDawrApp(tester, preferences: _ReadOnlyPreferences());
      await tester.tap(find.text('العربية'));
      await tester.pumpAndSettle();
      expect(find.text(en.settingsSaveFailed), findsOneWidget);
      expect(find.text('Get started'), findsOneWidget);
    });

    testWidgets('Get started asks for a permanent role before Continue', (
      tester,
    ) async {
      final connectivity = SwitchableConnectivity()..online = false;
      addTearDown(connectivity.close);
      // Choosing sends nothing, so it works offline.
      await pumpDawrApp(tester, connectivity: connectivity);
      await tapButton(tester, 'Get started');
      expect(roleStep, findsOneWidget);
      expect(
        find.textContaining('can’t change after registration'),
        findsOneWidget,
      );
      expect(isButtonEnabled(tester, 'Continue'), isFalse);

      await chooseRole(tester, en.roleCustomerLabel);
      expect(checkedState(tester, customerCard), CheckedState.isTrue);
      expect(checkedState(tester, providerCard), CheckedState.isFalse);
      await chooseRole(tester, en.roleProviderLabel);
      expect(checkedState(tester, customerCard), CheckedState.isFalse);
      expect(checkedState(tester, providerCard), CheckedState.isTrue);

      await tapButton(tester, 'Continue');
      expect(registerScreen, findsOneWidget);
      expect(find.text(en.roleProviderLabel), findsOneWidget);
      expect(find.text('Permanent account type'), findsOneWidget);

      await goBack(tester);
      expect(checkedState(tester, providerCard), CheckedState.isTrue);
      await goBack(tester);
      expect(welcomeScreen, findsOneWidget);
    });

    testWidgets('moving between forms never grows the way back', (
      tester,
    ) async {
      await pumpDawrApp(tester);
      // Without a role, Create account asks for one first.
      await tapButton(tester, en.signInAction);
      expect(signInScreen, findsOneWidget);
      await tapButton(tester, en.createAccountAction);
      expect(roleStep, findsOneWidget);
      await tapButton(tester, en.signInAction);
      await tapButton(tester, en.createAccountAction);
      expect(roleStep, findsOneWidget);
      await goBack(tester);
      expect(welcomeScreen, findsOneWidget);

      // With one, the forms replace each other above the role choice.
      await tapButton(tester, en.getStartedAction);
      await chooseRole(tester, en.roleCustomerLabel);
      await tapButton(tester, en.continueAction);
      for (var round = 0; round < 2; round++) {
        await tapButton(tester, en.signInAction);
        expect(signInScreen, findsOneWidget);
        await tapButton(tester, en.createAccountAction);
        expect(registerScreen, findsOneWidget);
        expect(find.text(en.roleCustomerLabel), findsOneWidget);
      }
      await goBack(tester);
      expect(roleStep, findsOneWidget);
      await goBack(tester);
      expect(welcomeScreen, findsOneWidget);
    });

    testWidgets('registration without a role starts at the role choice', (
      tester,
    ) async {
      await pumpDawrApp(tester, initialLocation: AppRoutes.register);
      expect(registerScreen, findsNothing);
      expect(roleStep, findsOneWidget);
    });

    testWidgets('the role and name survive a language change in Settings', (
      tester,
    ) async {
      await pumpDawrApp(tester);
      await openRegister(tester, AccountRole.serviceProvider);
      await enterInField(tester, en.nameLabel, 'Mona Ali');
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('العربية'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      expect(registerScreen, findsOneWidget);
      expect(find.text('مقدّم خدمة'), findsOneWidget);
      expect(find.text('Mona Ali'), findsOneWidget);
      expect(find.text('إنشاء حساب مقدّم خدمة'), findsOneWidget);
    });
  });

  group('Sign in', () {
    testWidgets('explains each invalid field before sending anything', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final auth = fakeAuth();
      await pumpDawrApp(tester, authRepository: auth);
      await tapButton(tester, en.signInAction);
      await enterInField(tester, en.emailLabel, 'nour@');
      expect(find.text('Enter a valid email address.'), findsNothing);

      await tapButton(tester, en.signInAction);
      expect(find.text('Enter a valid email address.'), findsOneWidget);
      expect(
        find.text('Enter a password of at least 8 characters.'),
        findsOneWidget,
      );
      expect(alerts(tester), [
        'Enter a valid email address.',
        'Enter a password of at least 8 characters.',
      ]);
      // Only the mistake the person is taken to is read out.
      expect(announced(tester), ['Enter a valid email address.']);

      await enterInField(tester, en.emailLabel, 'nour@example.com');
      expect(find.text('Enter a valid email address.'), findsNothing);
      await enterInField(tester, en.passwordLabel, 'password');
      expect(
        find.text('Enter a password of at least 8 characters.'),
        findsNothing,
      );
      expect(auth.signInEmails, isEmpty);
      semantics.dispose();
    });

    testWidgets('locks once while pending, then opens the saved role', (
      tester,
    ) async {
      final auth = fakeAuth()
        ..signInGate = Completer<void>()
        ..profileGate = Completer<void>();
      await createAccount(auth, AccountRole.customer);
      final semantics = tester.ensureSemantics();
      await pumpDawrApp(tester, authRepository: auth, reduceMotion: false);
      await tapButton(tester, en.signInAction);
      await enterInField(tester, en.emailLabel, ' $testEmail ');
      await enterInField(tester, en.passwordLabel, testPassword);

      final submit = buttonLabeled(en.signInAction);
      await tester.tap(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(isButtonEnabled(tester, 'Signing in…'), isFalse);
      expect(announced(tester), ['Signing in…']);
      await expectHeld(tester, signInScreen, submitWith: en.passwordLabel);

      auth.signInGate!.complete();
      await expectStays(tester, signInScreen);
      auth.profileGate!.complete();
      await expectNoDetour(tester, until: customerHome);
      expect(auth.signInEmails, [testEmail]);
      expect(auth.registrations, isEmpty);
      semantics.dispose();
      await closeApp(tester);
    });

    testWidgets('a wrong email and a wrong password read the same', (
      tester,
    ) async {
      final auth = fakeAuth();
      await createAccount(auth, AccountRole.customer);
      final semantics = tester.ensureSemantics();
      await pumpDawrApp(tester, authRepository: auth);
      await tapButton(tester, en.signInAction);
      const neutral =
          'Incorrect email or password. Check your details and try again.';
      for (final (email, password) in [
        ('unknown@example.com', testPassword),
        (testEmail, 'wrong-password'),
      ]) {
        await enterInField(tester, en.emailLabel, email);
        await enterInField(tester, en.passwordLabel, password);
        await tapButton(tester, en.signInAction);
        expect(find.text(neutral), findsOneWidget);
        expect(announced(tester), [neutral]);
        expect(find.text(en.errorUnauthenticated), findsNothing);
        expect(find.text(email), findsOneWidget);
        expect(textIn(tester, en.passwordLabel), password);
      }

      await enterInField(tester, en.passwordLabel, testPassword);
      await tapButton(tester, en.signInAction);
      expect(customerHome, findsOneWidget);
      semantics.dispose();
      await closeApp(tester);
    });

    testWidgets('other failures use the shared messages', (tester) async {
      final auth = fakeAuth()
        ..signInErrors.addAll([unavailable, StateError('synthetic')]);
      await pumpDawrApp(tester, authRepository: auth);
      await tapButton(tester, en.signInAction);
      await enterInField(tester, en.emailLabel, testEmail);
      await enterInField(tester, en.passwordLabel, testPassword);
      await tapButton(tester, en.signInAction);
      expect(find.text(en.errorServiceUnavailable), findsOneWidget);
      await tapButton(tester, en.signInAction);
      expect(find.text(en.errorServiceUnavailable), findsNothing);
      expect(find.text(en.errorGeneric), findsOneWidget);
      expect(find.textContaining('synthetic'), findsNothing);
    });

    testWidgets('the saved role wins over the one just picked', (tester) async {
      final auth = fakeAuth();
      await createAccount(auth, AccountRole.customer);
      await pumpDawrApp(tester, authRepository: auth);
      await tapButton(tester, en.getStartedAction);
      await chooseRole(tester, en.roleProviderLabel);
      await tapButton(tester, en.signInAction);
      await enterInField(tester, en.emailLabel, testEmail);
      await enterInField(tester, en.passwordLabel, testPassword);
      await tapButton(tester, en.signInAction);
      expect(customerHome, findsOneWidget);
      expect(auth.registrations, isEmpty);
      await closeApp(tester);
    });

    testWidgets('a dropped connection keeps the form pending until the role '
        'is known', (tester) async {
      final connectivity = SwitchableConnectivity();
      addTearDown(connectivity.close);
      final auth = fakeAuth()..profileGate = Completer<void>();
      await createAccount(auth, AccountRole.customer);
      await pumpDawrApp(
        tester,
        authRepository: auth,
        connectivity: connectivity,
      );
      await tapButton(tester, en.signInAction);
      await enterInField(tester, en.emailLabel, testEmail);
      await enterInField(tester, en.passwordLabel, testPassword);
      await tapButton(tester, en.signInAction);
      connectivity.online = false;
      await tester.pumpAndSettle();
      expect(signInScreen, findsOneWidget);

      connectivity.online = true;
      auth.profileGate!.complete();
      await tester.pumpAndSettle();
      expect(customerHome, findsOneWidget);
      expect(auth.signInEmails, hasLength(1));
      await closeApp(tester);
    });
  });

  group('Register', () {
    testWidgets('explains each invalid field before sending anything', (
      tester,
    ) async {
      final auth = fakeAuth();
      final semantics = tester.ensureSemantics();
      await pumpDawrApp(tester, authRepository: auth);
      await openRegister(tester, AccountRole.customer);
      await enterInField(tester, en.nameLabel, ' N ');
      await enterInField(tester, en.emailLabel, 'nour');
      await enterInField(tester, en.passwordLabel, '1234567');
      await tapButton(tester, en.registerCustomerAction);

      const nameError = 'Enter a name of 2 to 50 characters.';
      expect(find.text(nameError), findsOneWidget);
      expect(find.text('Enter a valid email address.'), findsOneWidget);
      expect(
        find.text('Enter a password of at least 8 characters.'),
        findsOneWidget,
      );
      expect(announced(tester), [nameError]);

      await enterInField(tester, en.nameLabel, 'n' * 51);
      expect(find.text(nameError), findsOneWidget);
      await enterInField(tester, en.nameLabel, 'n' * 50);
      expect(find.text(nameError), findsNothing);
      expect(auth.signUpEmails, isEmpty);
      semantics.dispose();
    });

    for (final (role, action, home) in [
      (AccountRole.customer, 'Create Customer account', customerHome),
      (
        AccountRole.serviceProvider,
        'Create Service Provider account',
        verificationScreen,
      ),
    ]) {
      testWidgets('takes a ${role.name} home without showing the role step', (
        tester,
      ) async {
        final auth = fakeAuth()
          ..signUpGate = Completer<void>()
          ..profileGate = Completer<void>()
          ..registerGate = Completer<void>();
        final semantics = tester.ensureSemantics();
        await pumpDawrApp(
          tester,
          authRepository: auth,
          reduceMotion: false,
          preferences: MemoryPreferences({'display.language': 'en'}),
        );
        await openRegister(tester, role);
        await fillRegister(tester);
        final submit = buttonLabeled(action);
        await tester.ensureVisible(submit);
        await tester.pumpAndSettle();
        await tester.tap(submit);
        await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(isButtonEnabled(tester, 'Creating account…'), isFalse);
        expect(announced(tester), ['Creating account…']);
        await expectHeld(tester, registerScreen, submitWith: en.passwordLabel);

        auth.signUpGate!.complete();
        await expectStays(tester, registerScreen);
        expect(auth.currentUser, isNotNull);
        expect(auth.registrations, isEmpty);

        auth.profileGate!.complete();
        await expectStays(tester, registerScreen);
        expect(auth.registrations, [
          (role: role, displayName: 'Nour Hassan', language: 'en'),
        ]);

        // Hold the new profile back once more after API-01 has answered.
        auth.profileGate = Completer<void>();
        auth.registerGate!.complete();
        await expectStays(tester, registerScreen);
        auth.profileGate!.complete();
        await expectNoDetour(tester, until: home);
        expect(auth.signUpEmails, [testEmail]);
        expect(auth.registrations, hasLength(1));
        semantics.dispose();
        await closeApp(tester);
      });
    }

    testWidgets('sends the language the app is shown in', (tester) async {
      final auth = fakeAuth();
      await pumpDawrApp(tester, authRepository: auth);
      await openRegister(tester, AccountRole.customer);
      await fillRegister(tester);
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('العربية'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tapButton(tester, 'إنشاء حساب عميل');
      expect(customerHome, findsOneWidget);
      expect(auth.registrations.single.language, 'ar');
      await closeApp(tester);
    });

    testWidgets('an account that already has a profile keeps its role', (
      tester,
    ) async {
      final auth = fakeAuth()..signUpFindsAccount = true;
      await createAccount(auth, AccountRole.customer);
      await pumpDawrApp(tester, authRepository: auth);
      await openRegister(tester, AccountRole.serviceProvider);
      await fillRegister(tester);
      await tapButton(tester, en.registerProviderAction);
      expect(customerHome, findsOneWidget);
      expect(auth.registrations, isEmpty);
      await closeApp(tester);
    });

    testWidgets(
      'an email that is taken is met with sign-in, keeping the role',
      (tester) async {
        final auth = fakeAuth();
        await createAccount(auth, AccountRole.customer);
        auth.signUpEmails.clear();
        final semantics = tester.ensureSemantics();
        await pumpDawrApp(tester, authRepository: auth);
        await openRegister(tester, AccountRole.serviceProvider);
        await fillRegister(tester);
        await tapButton(tester, en.registerProviderAction);

        const neutral =
            'We couldn’t create an account with this email. '
            'Try signing in or resetting your password.';
        expect(find.text(neutral), findsOneWidget);
        expect(announced(tester), [neutral]);
        expect(textIn(tester, en.nameLabel), 'Nour Hassan');
        expect(textIn(tester, en.emailLabel), testEmail);
        expect(textIn(tester, en.passwordLabel), testPassword);

        await tapButton(tester, 'Sign in instead');
        expect(signInScreen, findsOneWidget);
        await tapButton(tester, en.createAccountAction);
        expect(registerScreen, findsOneWidget);
        expect(find.text(en.roleProviderLabel), findsOneWidget);
        expect(textIn(tester, en.nameLabel), 'Nour Hassan');
        semantics.dispose();
      },
    );

    testWidgets('an email that is taken can lead to a password reset, then '
        'Sign in', (tester) async {
      final auth = fakeAuth();
      await createAccount(auth, AccountRole.customer);
      await pumpDawrApp(tester, authRepository: auth);
      await openRegister(tester, AccountRole.serviceProvider);
      expect(find.text('Forgot password?'), findsNothing);
      await fillRegister(tester);
      await tapButton(tester, en.registerProviderAction);

      await tapButton(tester, 'Forgot password?');
      expect(resetScreen, findsOneWidget);
      await tapButton(tester, en.backToSignInAction);
      expect(signInScreen, findsOneWidget);
      await goBack(tester);
      expect(roleStep, findsOneWidget);
      expect(checkedState(tester, providerCard), CheckedState.isTrue);
    });

    testWidgets('a refused password is explained at its field', (tester) async {
      final auth = fakeAuth()
        ..signUpErrors.add(
          const ApiFailure(
            errorCode: 'invalid_input',
            params: {'field': 'password'},
          ),
        );
      final semantics = tester.ensureSemantics();
      await pumpDawrApp(tester, authRepository: auth);
      await openRegister(tester, AccountRole.customer);
      await fillRegister(tester);
      await tapButton(tester, en.registerCustomerAction);
      const refused = 'This password can’t be used. Choose a different one.';
      expect(find.text(refused), findsOneWidget);
      expect(announced(tester), [refused]);
      await enterInField(tester, en.passwordLabel, 'another-password');
      expect(find.text(refused), findsNothing);
      semantics.dispose();
    });

    testWidgets('being signed out elsewhere frees the form', (tester) async {
      final auth = fakeAuth()..profileGate = Completer<void>();
      await pumpDawrApp(tester, authRepository: auth);
      await openRegister(tester, AccountRole.customer);
      await fillRegister(tester);
      await tapButton(tester, en.registerCustomerAction);
      expect(isButtonEnabled(tester, en.registerPending), isFalse);
      await auth.inner.signOut();
      await tester.pumpAndSettle();
      expect(isButtonEnabled(tester, en.registerCustomerAction), isTrue);
      expect(auth.registrations, isEmpty);
    });

    testWidgets('a failed profile read is not mistaken for a new account', (
      tester,
    ) async {
      final auth = fakeAuth()..profileErrors.add(unavailable);
      await pumpDawrApp(tester, authRepository: auth);
      await openRegister(tester, AccountRole.customer);
      await fillRegister(tester);
      await tapButton(tester, en.registerCustomerAction);
      expect(sessionErrorScreen, findsOneWidget);
      expect(auth.registrations, isEmpty);

      // The check then succeeds and the person continues where they were.
      await tapButton(tester, en.retryAction);
      expect(roleStep, findsOneWidget);
      expect(checkedState(tester, customerCard), CheckedState.isTrue);
      expect(textIn(tester, en.nameLabel), 'Nour Hassan');
    });
  });

  group('Finish registration', () {
    testWidgets('a failed API-01 resumes at the role and name', (tester) async {
      final auth = fakeAuth()..registerErrors.add(unavailable);
      final semantics = tester.ensureSemantics();
      await pumpDawrApp(tester, authRepository: auth);
      await openRegister(tester, AccountRole.serviceProvider);
      await fillRegister(tester);
      await tapButton(tester, en.registerProviderAction);

      expect(roleStep, findsOneWidget);
      expect(find.text('Finish setting up your account'), findsOneWidget);
      expect(announced(tester), [en.errorServiceUnavailable]);
      expect(checkedState(tester, providerCard), CheckedState.isTrue);
      expect(textIn(tester, en.nameLabel), 'Nour Hassan');
      expect(find.byTooltip('Back'), findsNothing);

      auth.registerGate = Completer<void>();
      final submit = buttonLabeled('Finish registration');
      await tester.ensureVisible(submit);
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(announced(tester), ['Creating account…']);
      expect(isButtonEnabled(tester, en.signOutAction), isFalse);
      await expectHeld(tester, roleStep, submitWith: en.nameLabel);

      auth.profileGate = Completer<void>();
      auth.registerGate!.complete();
      await tester.pumpAndSettle();
      expect(isButtonEnabled(tester, 'Creating account…'), isFalse);
      auth.profileGate!.complete();
      await tester.pumpAndSettle();
      expect(verificationScreen, findsOneWidget);
      expect(auth.signUpEmails, hasLength(1));
      expect(auth.registrations, hasLength(2));
      semantics.dispose();
    });

    testWidgets('an API-01 whose answer was lost still opens the role', (
      tester,
    ) async {
      final auth = fakeAuth()..lostRegisterResponses.add(unavailable);
      await pumpDawrApp(tester, authRepository: auth);
      await openRegister(tester, AccountRole.customer);
      await fillRegister(tester);
      await tapButton(tester, en.registerCustomerAction);
      expect(customerHome, findsOneWidget);
      expect(auth.registrations, hasLength(1));
      await closeApp(tester);
    });

    testWidgets('a restart resumes without remembering the role', (
      tester,
    ) async {
      final preferences = MemoryPreferences();
      final auth = fakeAuth()..registerErrors.add(unavailable);
      await pumpDawrApp(tester, authRepository: auth, preferences: preferences);
      await openRegister(tester, AccountRole.customer);
      await fillRegister(tester);
      await tapButton(tester, en.registerCustomerAction);
      expect(roleStep, findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());

      await pumpDawrApp(tester, authRepository: auth, preferences: preferences);
      expect(roleStep, findsOneWidget);
      expect(checkedState(tester, customerCard), CheckedState.isFalse);
      expect(checkedState(tester, providerCard), CheckedState.isFalse);
      expect(textIn(tester, en.nameLabel), isEmpty);
      expect(isButtonEnabled(tester, en.resumeAction), isFalse);

      await chooseRole(tester, en.roleCustomerLabel);
      await tapButton(tester, en.resumeAction);
      expect(find.text(en.nameInvalid('2', '50')), findsOneWidget);
      expect(auth.registrations, hasLength(1));
      await enterInField(tester, en.nameLabel, '  Nour Hassan ');
      await tapButton(tester, en.resumeAction);
      expect(customerHome, findsOneWidget);
      expect(auth.signUpEmails, hasLength(1));
      expect(auth.registrations.last.displayName, 'Nour Hassan');
      await closeApp(tester);
    });

    testWidgets('signing in to an unfinished account resumes it', (
      tester,
    ) async {
      final auth = fakeAuth();
      await auth.inner.signUpWithEmail(
        email: testEmail,
        password: testPassword,
      );
      await auth.inner.signOut();
      await pumpDawrApp(tester, authRepository: auth);
      await tapButton(tester, en.signInAction);
      await enterInField(tester, en.emailLabel, testEmail);
      await enterInField(tester, en.passwordLabel, testPassword);
      await tapButton(tester, en.signInAction);
      expect(roleStep, findsOneWidget);
      expect(find.text('Finish setting up your account'), findsOneWidget);
      expect(auth.registrations, isEmpty);
    });

    testWidgets('a new Google account is offered its own name', (tester) async {
      final auth = fakeAuth();
      await pumpDawrApp(tester, authRepository: auth);
      final google = find.byType(GoogleSignInButton);
      await tester.ensureVisible(google);
      await tester.tap(google);
      await tester.pumpAndSettle();
      expect(textIn(tester, en.nameLabel), 'Dawr User');
      await chooseRole(tester, en.roleProviderLabel);
      await tapButton(tester, en.resumeAction);
      expect(providerHome, findsOneWidget);
    });

    for (final (step, screen, start) in [
      (
        'registering',
        registerScreen,
        (WidgetTester tester, FlakyAuthRepository auth) async {
          await openRegister(tester, AccountRole.customer);
          await fillRegister(tester);
          await tapButton(tester, en.registerCustomerAction);
        },
      ),
      (
        'finishing',
        roleStep,
        (WidgetTester tester, FlakyAuthRepository auth) async {
          await auth.inner.signInWithGoogle();
          await tester.pumpAndSettle();
          await chooseRole(tester, en.roleCustomerLabel);
          await tapButton(tester, en.resumeAction);
        },
      ),
    ]) {
      testWidgets('a profile read that fails while $step holds the form until '
          'it recovers', (tester) async {
        final connectivity = SwitchableConnectivity();
        addTearDown(connectivity.close);
        final auth = fakeAuth()..registerGate = Completer<void>();
        await pumpDawrApp(
          tester,
          authRepository: auth,
          connectivity: connectivity,
        );
        await start(tester, auth);
        expect(auth.registrations, hasLength(1));
        auth.failOpenProfileReads(_refused);
        await expectStays(tester, screen);
        expect(isButtonEnabled(tester, en.registerPending), isFalse);

        // Reconnecting reads the profile again.
        connectivity.online = false;
        await expectStays(tester, screen);
        connectivity.online = true;
        await expectStays(tester, screen);
        expect(isButtonEnabled(tester, en.registerPending), isFalse);

        auth.registerGate!.complete();
        await tester.pumpAndSettle();
        expect(customerHome, findsOneWidget);
        expect(auth.registrations, hasLength(1));
        await closeApp(tester);
      });

      testWidgets('a profile read that fails while $step is reported once '
          'API-01 returns', (tester) async {
        final auth = fakeAuth()..registerGate = Completer<void>();
        await pumpDawrApp(tester, authRepository: auth);
        await start(tester, auth);
        auth.failOpenProfileReads(_refused);
        await expectStays(tester, screen);

        auth.registerGate!.complete();
        await tester.pumpAndSettle();
        expect(sessionErrorScreen, findsOneWidget);
        await tapButton(tester, en.retryAction);
        expect(customerHome, findsOneWidget);
        expect(auth.registrations, hasLength(1));
        await closeApp(tester);
      });
    }

    testWidgets('an empty cache on reconnect does not interrupt the step', (
      tester,
    ) async {
      final connectivity = SwitchableConnectivity();
      addTearDown(connectivity.close);
      final auth = fakeAuth(signedIn: true);
      await pumpDawrApp(
        tester,
        authRepository: auth,
        connectivity: connectivity,
      );
      await enterInField(tester, en.nameLabel, 'Nour Hassan');
      connectivity.online = false;
      await expectStays(tester, roleStep);

      auth
        ..emptyCacheFirst = true
        ..profileGate = Completer<void>();
      connectivity.online = true;
      await expectStays(tester, roleStep);
      auth.profileGate!.complete();
      await expectStays(tester, roleStep);
      expect(textIn(tester, en.nameLabel), 'Nour Hassan');
      expect(find.byKey(const Key('offline_banner')), findsNothing);
    });

    testWidgets('signing out forgets the role and name', (tester) async {
      final auth = fakeAuth()..registerErrors.add(unavailable);
      await pumpDawrApp(tester, authRepository: auth);
      await openRegister(tester, AccountRole.customer);
      await fillRegister(tester);
      await tapButton(tester, en.registerCustomerAction);
      await tapButton(tester, en.signOutAction);
      expect(welcomeScreen, findsOneWidget);
      await tapButton(tester, en.getStartedAction);
      expect(isButtonEnabled(tester, en.continueAction), isFalse);
      expect(checkedState(tester, customerCard), CheckedState.isFalse);
    });
  });

  group('Offline', () {
    testWidgets('forms are locked with a reason and send nothing later', (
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
      await openRegister(tester, AccountRole.customer);
      await fillRegister(tester);
      connectivity.online = false;
      await tester.pumpAndSettle();
      expect(isButtonEnabled(tester, en.registerCustomerAction), isFalse);
      expect(
        find.text(
          'You’re offline. Connect to the internet to create your account.',
        ),
        findsOneWidget,
      );
      // The app's own banner is the only announcement.
      expect(announced(tester).single, startsWith('Offline'));
      await _submitFromKeyboard(tester, en.passwordLabel);
      await tapButton(tester, en.registerCustomerAction);

      await tapButton(tester, en.signInAction);
      expect(isButtonEnabled(tester, en.signInAction), isFalse);
      expect(
        find.text('You’re offline. Connect to the internet to sign in.'),
        findsOneWidget,
      );
      await enterInField(tester, en.emailLabel, testEmail);
      await enterInField(tester, en.passwordLabel, testPassword);
      await _submitFromKeyboard(tester, en.passwordLabel);

      connectivity.online = true;
      await tester.pumpAndSettle();
      expect(auth.signUpEmails, isEmpty);
      expect(auth.signInEmails, isEmpty);
      expect(isButtonEnabled(tester, en.signInAction), isTrue);
      semantics.dispose();
    });

    for (final (moment, gate) in [
      (
        'while the account is created',
        (FlakyAuthRepository auth) => auth.signUpGate = Completer<void>(),
      ),
      (
        'before the profile is read',
        (FlakyAuthRepository auth) => auth.profileGate = Completer<void>(),
      ),
    ]) {
      testWidgets('losing the connection $moment never registers a role '
          'on reconnect', (tester) async {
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
        await fillRegister(tester);
        await tapButton(tester, en.registerCustomerAction);
        connectivity.online = false;
        await expectStays(tester, registerScreen);
        expect(isButtonEnabled(tester, en.registerPending), isFalse);
        held.complete();
        await tester.pumpAndSettle();
        expect(auth.registrations, isEmpty);

        connectivity.online = true;
        await tester.pumpAndSettle();
        expect(auth.registrations, isEmpty);
        expect(roleStep, findsOneWidget);
        expect(checkedState(tester, customerCard), CheckedState.isTrue);

        await tapButton(tester, en.resumeAction);
        expect(customerHome, findsOneWidget);
        expect(auth.signUpEmails, hasLength(1));
        expect(auth.registrations, hasLength(1));
        await closeApp(tester);
      });
    }

    testWidgets('a connection that returns mid-submission still needs a tap', (
      tester,
    ) async {
      final connectivity = SwitchableConnectivity();
      addTearDown(connectivity.close);
      final auth = fakeAuth()..signUpGate = Completer<void>();
      await pumpDawrApp(
        tester,
        authRepository: auth,
        connectivity: connectivity,
      );
      await openRegister(tester, AccountRole.customer);
      await fillRegister(tester);
      await tapButton(tester, en.registerCustomerAction);
      connectivity.online = false;
      await tester.pumpAndSettle();
      connectivity.online = true;
      await tester.pumpAndSettle();
      auth.signUpGate!.complete();
      await tester.pumpAndSettle();
      expect(auth.registrations, isEmpty);
      expect(roleStep, findsOneWidget);
    });

    testWidgets('finishing registration waits for a tap after reconnecting', (
      tester,
    ) async {
      final connectivity = SwitchableConnectivity();
      addTearDown(connectivity.close);
      final auth = fakeAuth(signedIn: true);
      await pumpDawrApp(
        tester,
        authRepository: auth,
        connectivity: connectivity,
      );
      connectivity.online = false;
      await tester.pumpAndSettle();
      // Choosing is not sending, so the role can be picked meanwhile.
      await chooseRole(tester, en.roleCustomerLabel);
      await enterInField(tester, en.nameLabel, 'Nour Hassan');
      expect(isButtonEnabled(tester, en.resumeAction), isFalse);
      expect(find.text(en.resumeOffline), findsOneWidget);
      await _submitFromKeyboard(tester, en.nameLabel);

      connectivity.online = true;
      await tester.pumpAndSettle();
      expect(auth.registrations, isEmpty);
      expect(isButtonEnabled(tester, en.resumeAction), isTrue);
    });
  });
}

const _refused = ApiFailure(errorCode: 'forbidden_role');

/// Presses the keyboard's action while [label]'s field has focus.
Future<void> _submitFromKeyboard(WidgetTester tester, String label) async {
  await tester.showKeyboard(findField(label));
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

final class _ReadOnlyPreferences implements PreferencesStore {
  @override
  Future<String?> readString(String key) async => null;

  @override
  Future<void> writeString(String key, String? value) async =>
      throw Exception('write failed');
}
