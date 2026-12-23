import 'dart:async';
import 'dart:ui' show CheckedState, SemanticsRole;

import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/flaky_auth_repository.dart';

void main() {
  group('Session restore', () {
    testWidgets('says that the account is being checked', (tester) async {
      final auth = _repository(signedInAs: AccountRole.customer)
        ..profileGate = Completer<void>();
      await pumpDawrApp(tester, authRepository: auth);
      expect(find.byKey(const Key('dawr_launch_marker')), findsOneWidget);
      expect(find.text('Restoring your account…'), findsOneWidget);

      auth.profileGate!.complete();
      await tester.pumpAndSettle();
      expect(_customerHome, findsOneWidget);
      await _close(tester);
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
      final auth = _repository(signedInAs: AccountRole.customer)
        ..profileErrors.addAll([_unavailable, _unavailable]);
      final semantics = tester.ensureSemantics();
      await pumpDawrApp(tester, authRepository: auth);
      expect(_sessionError, findsOneWidget);
      expect(_alerts(tester), [_en.sessionErrorBody]);
      expect(_announced(tester), [_en.sessionErrorBody]);
      semantics.dispose();
      expect(find.byKey(const Key('dawr_launch_marker')), findsNothing);

      await _tap(tester, _en.retryAction);
      expect(_sessionError, findsOneWidget);

      auth.profileGate = Completer<void>();
      await _tap(tester, _en.retryAction);
      expect(find.text('Restoring your account…'), findsOneWidget);
      auth.profileGate!.complete();
      await tester.pumpAndSettle();
      expect(_customerHome, findsOneWidget);
      await _close(tester);
    });

    testWidgets('a deep link still opens after a failed check and Retry', (
      tester,
    ) async {
      final auth = _repository(signedInAs: AccountRole.customer)
        ..profileErrors.add(_unavailable);
      await pumpDawrApp(
        tester,
        authRepository: auth,
        initialLocation: AppRoutes.customerHistory,
      );
      expect(_sessionError, findsOneWidget);

      await _tap(tester, _en.retryAction);
      expect(find.text(_en.customerHistoryPlaceholder), findsOneWidget);
      await _close(tester);
    });

    testWidgets('Sign in after a failed check opens sign-in over Welcome', (
      tester,
    ) async {
      final auth = _repository(signedInAs: AccountRole.customer)
        ..profileErrors.add(_unavailable)
        ..signOutErrors.add(_unavailable);
      await pumpDawrApp(
        tester,
        authRepository: auth,
        initialLocation: AppRoutes.customerHistory,
      );
      await _tap(tester, _en.signInAction);
      expect(_sessionError, findsOneWidget);
      expect(find.text(_en.errorServiceUnavailable), findsOneWidget);

      await _tap(tester, _en.signInAction);
      expect(_signIn, findsOneWidget);
      expect(auth.currentUser, isNull);
      await _back(tester);
      expect(_welcome, findsOneWidget);
    });

    testWidgets('a check that failed offline recovers on reconnect', (
      tester,
    ) async {
      final connectivity = SwitchableConnectivity()..online = false;
      addTearDown(connectivity.close);
      final auth = _repository(signedInAs: AccountRole.customer)
        ..profileErrors.add(_unavailable);
      await pumpDawrApp(
        tester,
        authRepository: auth,
        connectivity: connectivity,
      );
      expect(_sessionError, findsOneWidget);
      expect(_isEnabled(tester, _en.signInAction), isFalse);
      expect(find.text(_en.signInOffline), findsOneWidget);

      connectivity.online = true;
      await tester.pumpAndSettle();
      expect(_customerHome, findsOneWidget);
      await _close(tester);
    });

    testWidgets('an empty device cache does not prove there is no profile', (
      tester,
    ) async {
      final connectivity = SwitchableConnectivity();
      addTearDown(connectivity.close);
      final auth = _repository(signedIn: true)..profileFromCache = true;
      await pumpDawrApp(
        tester,
        authRepository: auth,
        connectivity: connectivity,
      );
      expect(find.text('Restoring your account…'), findsOneWidget);

      connectivity.online = false;
      await tester.pumpAndSettle();
      expect(_sessionError, findsOneWidget);

      auth.profileFromCache = false;
      connectivity.online = true;
      await tester.pumpAndSettle();
      expect(_roleStep, findsOneWidget);
    });
  });

  group('Welcome and role choice', () {
    testWidgets('Welcome switches the whole app between Arabic and English', (
      tester,
    ) async {
      final preferences = MemoryPreferences();
      await pumpDawrApp(tester, preferences: preferences);
      expect(_checked(tester, 'English'), CheckedState.isTrue);
      expect(_checked(tester, 'العربية'), CheckedState.isFalse);

      await tester.tap(find.text('العربية'));
      await tester.pumpAndSettle();
      expect(find.text('ابدأ الآن'), findsOneWidget);
      expect(Directionality.of(tester.element(_welcome)), TextDirection.rtl);
      expect(_checked(tester, 'العربية'), CheckedState.isTrue);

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
      expect(find.text(_en.settingsSaveFailed), findsOneWidget);
      expect(find.text('Get started'), findsOneWidget);
    });

    testWidgets('Get started asks for a permanent role before Continue', (
      tester,
    ) async {
      final connectivity = SwitchableConnectivity()..online = false;
      addTearDown(connectivity.close);
      // Choosing sends nothing, so it works offline.
      await pumpDawrApp(tester, connectivity: connectivity);
      await _tap(tester, 'Get started');
      expect(_roleStep, findsOneWidget);
      expect(
        find.textContaining('can’t change after registration'),
        findsOneWidget,
      );
      expect(_isEnabled(tester, 'Continue'), isFalse);

      await _choose(tester, _en.roleCustomerLabel);
      expect(_checked(tester, _customerCard), CheckedState.isTrue);
      expect(_checked(tester, _providerCard), CheckedState.isFalse);
      await _choose(tester, _en.roleProviderLabel);
      expect(_checked(tester, _customerCard), CheckedState.isFalse);
      expect(_checked(tester, _providerCard), CheckedState.isTrue);

      await _tap(tester, 'Continue');
      expect(_register, findsOneWidget);
      expect(find.text(_en.roleProviderLabel), findsOneWidget);
      expect(find.text('Permanent account type'), findsOneWidget);

      await _back(tester);
      expect(_checked(tester, _providerCard), CheckedState.isTrue);
      await _back(tester);
      expect(_welcome, findsOneWidget);
    });

    testWidgets('moving between forms never grows the way back', (
      tester,
    ) async {
      await pumpDawrApp(tester);
      // Without a role, Create account asks for one first.
      await _tap(tester, _en.signInAction);
      expect(_signIn, findsOneWidget);
      await _tap(tester, _en.createAccountAction);
      expect(_roleStep, findsOneWidget);
      await _tap(tester, _en.signInAction);
      await _tap(tester, _en.createAccountAction);
      expect(_roleStep, findsOneWidget);
      await _back(tester);
      expect(_welcome, findsOneWidget);

      // With one, the forms replace each other above the role choice.
      await _tap(tester, _en.getStartedAction);
      await _choose(tester, _en.roleCustomerLabel);
      await _tap(tester, _en.continueAction);
      for (var round = 0; round < 2; round++) {
        await _tap(tester, _en.signInAction);
        expect(_signIn, findsOneWidget);
        await _tap(tester, _en.createAccountAction);
        expect(_register, findsOneWidget);
        expect(find.text(_en.roleCustomerLabel), findsOneWidget);
      }
      await _back(tester);
      expect(_roleStep, findsOneWidget);
      await _back(tester);
      expect(_welcome, findsOneWidget);
    });

    testWidgets('registration without a role starts at the role choice', (
      tester,
    ) async {
      await pumpDawrApp(tester, initialLocation: AppRoutes.register);
      expect(_register, findsNothing);
      expect(_roleStep, findsOneWidget);
    });

    testWidgets('the role and name survive a language change in Settings', (
      tester,
    ) async {
      await pumpDawrApp(tester);
      await _openRegister(tester, AccountRole.serviceProvider);
      await _enter(tester, _en.nameLabel, 'Mona Ali');
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('العربية'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      expect(_register, findsOneWidget);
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
      final auth = _repository();
      await pumpDawrApp(tester, authRepository: auth);
      await _tap(tester, _en.signInAction);
      await _enter(tester, _en.emailLabel, 'nour@');
      expect(find.text('Enter a valid email address.'), findsNothing);

      await _tap(tester, _en.signInAction);
      expect(find.text('Enter a valid email address.'), findsOneWidget);
      expect(
        find.text('Enter a password of at least 8 characters.'),
        findsOneWidget,
      );
      expect(_alerts(tester), [
        'Enter a valid email address.',
        'Enter a password of at least 8 characters.',
      ]);
      // Only the mistake the person is taken to is read out.
      expect(_announced(tester), ['Enter a valid email address.']);

      await _enter(tester, _en.emailLabel, 'nour@example.com');
      expect(find.text('Enter a valid email address.'), findsNothing);
      await _enter(tester, _en.passwordLabel, 'password');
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
      final auth = _repository()
        ..signInGate = Completer<void>()
        ..profileGate = Completer<void>();
      await _createAccount(auth, AccountRole.customer);
      final semantics = tester.ensureSemantics();
      await pumpDawrApp(tester, authRepository: auth, reduceMotion: false);
      await _tap(tester, _en.signInAction);
      await _enter(tester, _en.emailLabel, ' $_email ');
      await _enter(tester, _en.passwordLabel, _password);

      final submit = _button(_en.signInAction);
      await tester.tap(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(_isEnabled(tester, 'Signing in…'), isFalse);
      expect(_announced(tester), ['Signing in…']);
      await _expectHeld(tester, _signIn, submitWith: _en.passwordLabel);

      auth.signInGate!.complete();
      await _expectStays(tester, _signIn);
      auth.profileGate!.complete();
      await _expectNoDetour(tester, until: _customerHome);
      expect(auth.signInEmails, [_email]);
      expect(auth.registrations, isEmpty);
      semantics.dispose();
      await _close(tester);
    });

    testWidgets('a wrong email and a wrong password read the same', (
      tester,
    ) async {
      final auth = _repository();
      await _createAccount(auth, AccountRole.customer);
      final semantics = tester.ensureSemantics();
      await pumpDawrApp(tester, authRepository: auth);
      await _tap(tester, _en.signInAction);
      const neutral =
          'Incorrect email or password. Check your details and try again.';
      for (final (email, password) in [
        ('unknown@example.com', _password),
        (_email, 'wrong-password'),
      ]) {
        await _enter(tester, _en.emailLabel, email);
        await _enter(tester, _en.passwordLabel, password);
        await _tap(tester, _en.signInAction);
        expect(find.text(neutral), findsOneWidget);
        expect(_announced(tester), [neutral]);
        expect(find.text(_en.errorUnauthenticated), findsNothing);
        expect(find.text(email), findsOneWidget);
        expect(_textIn(tester, _en.passwordLabel), password);
      }

      await _enter(tester, _en.passwordLabel, _password);
      await _tap(tester, _en.signInAction);
      expect(_customerHome, findsOneWidget);
      semantics.dispose();
      await _close(tester);
    });

    testWidgets('other failures use the shared messages', (tester) async {
      final auth = _repository()
        ..signInErrors.addAll([_unavailable, StateError('synthetic')]);
      await pumpDawrApp(tester, authRepository: auth);
      await _tap(tester, _en.signInAction);
      await _enter(tester, _en.emailLabel, _email);
      await _enter(tester, _en.passwordLabel, _password);
      await _tap(tester, _en.signInAction);
      expect(find.text(_en.errorServiceUnavailable), findsOneWidget);
      await _tap(tester, _en.signInAction);
      expect(find.text(_en.errorServiceUnavailable), findsNothing);
      expect(find.text(_en.errorGeneric), findsOneWidget);
      expect(find.textContaining('synthetic'), findsNothing);
    });

    testWidgets('the saved role wins over the one just picked', (tester) async {
      final auth = _repository();
      await _createAccount(auth, AccountRole.customer);
      await pumpDawrApp(tester, authRepository: auth);
      await _tap(tester, _en.getStartedAction);
      await _choose(tester, _en.roleProviderLabel);
      await _tap(tester, _en.signInAction);
      await _enter(tester, _en.emailLabel, _email);
      await _enter(tester, _en.passwordLabel, _password);
      await _tap(tester, _en.signInAction);
      expect(_customerHome, findsOneWidget);
      expect(auth.registrations, isEmpty);
      await _close(tester);
    });

    testWidgets('a dropped connection keeps the form pending until the role '
        'is known', (tester) async {
      final connectivity = SwitchableConnectivity();
      addTearDown(connectivity.close);
      final auth = _repository()..profileGate = Completer<void>();
      await _createAccount(auth, AccountRole.customer);
      await pumpDawrApp(
        tester,
        authRepository: auth,
        connectivity: connectivity,
      );
      await _tap(tester, _en.signInAction);
      await _enter(tester, _en.emailLabel, _email);
      await _enter(tester, _en.passwordLabel, _password);
      await _tap(tester, _en.signInAction);
      connectivity.online = false;
      await tester.pumpAndSettle();
      expect(_signIn, findsOneWidget);

      connectivity.online = true;
      auth.profileGate!.complete();
      await tester.pumpAndSettle();
      expect(_customerHome, findsOneWidget);
      expect(auth.signInEmails, hasLength(1));
      await _close(tester);
    });
  });

  group('Register', () {
    testWidgets('explains each invalid field before sending anything', (
      tester,
    ) async {
      final auth = _repository();
      final semantics = tester.ensureSemantics();
      await pumpDawrApp(tester, authRepository: auth);
      await _openRegister(tester, AccountRole.customer);
      await _enter(tester, _en.nameLabel, ' N ');
      await _enter(tester, _en.emailLabel, 'nour');
      await _enter(tester, _en.passwordLabel, '1234567');
      await _tap(tester, _en.registerCustomerAction);

      const nameError = 'Enter a name of 2 to 50 characters.';
      expect(find.text(nameError), findsOneWidget);
      expect(find.text('Enter a valid email address.'), findsOneWidget);
      expect(
        find.text('Enter a password of at least 8 characters.'),
        findsOneWidget,
      );
      expect(_announced(tester), [nameError]);

      await _enter(tester, _en.nameLabel, 'n' * 51);
      expect(find.text(nameError), findsOneWidget);
      await _enter(tester, _en.nameLabel, 'n' * 50);
      expect(find.text(nameError), findsNothing);
      expect(auth.signUpEmails, isEmpty);
      semantics.dispose();
    });

    for (final (role, action, home) in [
      (AccountRole.customer, 'Create Customer account', _customerHome),
      (
        AccountRole.serviceProvider,
        'Create Service Provider account',
        _providerHome,
      ),
    ]) {
      testWidgets('takes a ${role.name} home without showing the role step', (
        tester,
      ) async {
        final auth = _repository()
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
        await _openRegister(tester, role);
        await _fillRegister(tester);
        final submit = _button(action);
        await tester.ensureVisible(submit);
        await tester.pumpAndSettle();
        await tester.tap(submit);
        await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(_isEnabled(tester, 'Creating account…'), isFalse);
        expect(_announced(tester), ['Creating account…']);
        await _expectHeld(tester, _register, submitWith: _en.passwordLabel);

        auth.signUpGate!.complete();
        await _expectStays(tester, _register);
        expect(auth.currentUser, isNotNull);
        expect(auth.registrations, isEmpty);

        auth.profileGate!.complete();
        await _expectStays(tester, _register);
        expect(auth.registrations, [
          (role: role, displayName: 'Nour Hassan', language: 'en'),
        ]);

        // Hold the new profile back once more after API-01 has answered.
        auth.profileGate = Completer<void>();
        auth.registerGate!.complete();
        await _expectStays(tester, _register);
        auth.profileGate!.complete();
        await _expectNoDetour(tester, until: home);
        expect(auth.signUpEmails, [_email]);
        expect(auth.registrations, hasLength(1));
        semantics.dispose();
        await _close(tester);
      });
    }

    testWidgets('sends the language the app is shown in', (tester) async {
      final auth = _repository();
      await pumpDawrApp(tester, authRepository: auth);
      await _openRegister(tester, AccountRole.customer);
      await _fillRegister(tester);
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('العربية'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await _tap(tester, 'إنشاء حساب عميل');
      expect(_customerHome, findsOneWidget);
      expect(auth.registrations.single.language, 'ar');
      await _close(tester);
    });

    testWidgets('an account that already has a profile keeps its role', (
      tester,
    ) async {
      final auth = _repository()..signUpFindsAccount = true;
      await _createAccount(auth, AccountRole.customer);
      await pumpDawrApp(tester, authRepository: auth);
      await _openRegister(tester, AccountRole.serviceProvider);
      await _fillRegister(tester);
      await _tap(tester, _en.registerProviderAction);
      expect(_customerHome, findsOneWidget);
      expect(auth.registrations, isEmpty);
      await _close(tester);
    });

    testWidgets(
      'an email that is taken is met with sign-in, keeping the role',
      (tester) async {
        final auth = _repository();
        await _createAccount(auth, AccountRole.customer);
        auth.signUpEmails.clear();
        final semantics = tester.ensureSemantics();
        await pumpDawrApp(tester, authRepository: auth);
        await _openRegister(tester, AccountRole.serviceProvider);
        await _fillRegister(tester);
        await _tap(tester, _en.registerProviderAction);

        const neutral =
            'We couldn’t create an account with this email. '
            'Try signing in instead.';
        expect(find.text(neutral), findsOneWidget);
        expect(_announced(tester), [neutral]);
        expect(_textIn(tester, _en.nameLabel), 'Nour Hassan');
        expect(_textIn(tester, _en.emailLabel), _email);
        expect(_textIn(tester, _en.passwordLabel), _password);

        await _tap(tester, 'Sign in instead');
        expect(_signIn, findsOneWidget);
        await _tap(tester, _en.createAccountAction);
        expect(_register, findsOneWidget);
        expect(find.text(_en.roleProviderLabel), findsOneWidget);
        expect(_textIn(tester, _en.nameLabel), 'Nour Hassan');
        semantics.dispose();
      },
    );

    testWidgets('a refused password is explained at its field', (tester) async {
      final auth = _repository()
        ..signUpErrors.add(
          const ApiFailure(
            errorCode: 'invalid_input',
            params: {'field': 'password'},
          ),
        );
      final semantics = tester.ensureSemantics();
      await pumpDawrApp(tester, authRepository: auth);
      await _openRegister(tester, AccountRole.customer);
      await _fillRegister(tester);
      await _tap(tester, _en.registerCustomerAction);
      const refused = 'This password can’t be used. Choose a different one.';
      expect(find.text(refused), findsOneWidget);
      expect(_announced(tester), [refused]);
      await _enter(tester, _en.passwordLabel, 'another-password');
      expect(find.text(refused), findsNothing);
      semantics.dispose();
    });

    testWidgets('being signed out elsewhere frees the form', (tester) async {
      final auth = _repository()..profileGate = Completer<void>();
      await pumpDawrApp(tester, authRepository: auth);
      await _openRegister(tester, AccountRole.customer);
      await _fillRegister(tester);
      await _tap(tester, _en.registerCustomerAction);
      expect(_isEnabled(tester, _en.registerPending), isFalse);
      await auth.inner.signOut();
      await tester.pumpAndSettle();
      expect(_isEnabled(tester, _en.registerCustomerAction), isTrue);
      expect(auth.registrations, isEmpty);
    });

    testWidgets('a failed profile read is not mistaken for a new account', (
      tester,
    ) async {
      final auth = _repository()..profileErrors.add(_unavailable);
      await pumpDawrApp(tester, authRepository: auth);
      await _openRegister(tester, AccountRole.customer);
      await _fillRegister(tester);
      await _tap(tester, _en.registerCustomerAction);
      expect(_sessionError, findsOneWidget);
      expect(auth.registrations, isEmpty);

      // The check then succeeds and the person continues where they were.
      await _tap(tester, _en.retryAction);
      expect(_roleStep, findsOneWidget);
      expect(_checked(tester, _customerCard), CheckedState.isTrue);
      expect(_textIn(tester, _en.nameLabel), 'Nour Hassan');
    });
  });

  group('Finish registration', () {
    testWidgets('a failed API-01 resumes at the role and name', (tester) async {
      final auth = _repository()..registerErrors.add(_unavailable);
      final semantics = tester.ensureSemantics();
      await pumpDawrApp(tester, authRepository: auth);
      await _openRegister(tester, AccountRole.serviceProvider);
      await _fillRegister(tester);
      await _tap(tester, _en.registerProviderAction);

      expect(_roleStep, findsOneWidget);
      expect(find.text('Finish setting up your account'), findsOneWidget);
      expect(_announced(tester), [_en.errorServiceUnavailable]);
      expect(_checked(tester, _providerCard), CheckedState.isTrue);
      expect(_textIn(tester, _en.nameLabel), 'Nour Hassan');
      expect(find.byTooltip('Back'), findsNothing);

      auth.registerGate = Completer<void>();
      final submit = _button('Finish registration');
      await tester.ensureVisible(submit);
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(_announced(tester), ['Creating account…']);
      expect(_isEnabled(tester, _en.signOutAction), isFalse);
      await _expectHeld(tester, _roleStep, submitWith: _en.nameLabel);

      auth.profileGate = Completer<void>();
      auth.registerGate!.complete();
      await tester.pumpAndSettle();
      expect(_isEnabled(tester, 'Creating account…'), isFalse);
      auth.profileGate!.complete();
      await tester.pumpAndSettle();
      expect(_providerHome, findsOneWidget);
      expect(auth.signUpEmails, hasLength(1));
      expect(auth.registrations, hasLength(2));
      semantics.dispose();
    });

    testWidgets('an API-01 whose answer was lost still opens the role', (
      tester,
    ) async {
      final auth = _repository()..lostRegisterResponses.add(_unavailable);
      await pumpDawrApp(tester, authRepository: auth);
      await _openRegister(tester, AccountRole.customer);
      await _fillRegister(tester);
      await _tap(tester, _en.registerCustomerAction);
      expect(_customerHome, findsOneWidget);
      expect(auth.registrations, hasLength(1));
      await _close(tester);
    });

    testWidgets('a restart resumes without remembering the role', (
      tester,
    ) async {
      final preferences = MemoryPreferences();
      final auth = _repository()..registerErrors.add(_unavailable);
      await pumpDawrApp(tester, authRepository: auth, preferences: preferences);
      await _openRegister(tester, AccountRole.customer);
      await _fillRegister(tester);
      await _tap(tester, _en.registerCustomerAction);
      expect(_roleStep, findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());

      await pumpDawrApp(tester, authRepository: auth, preferences: preferences);
      expect(_roleStep, findsOneWidget);
      expect(_checked(tester, _customerCard), CheckedState.isFalse);
      expect(_checked(tester, _providerCard), CheckedState.isFalse);
      expect(_textIn(tester, _en.nameLabel), isEmpty);
      expect(_isEnabled(tester, _en.resumeAction), isFalse);

      await _choose(tester, _en.roleCustomerLabel);
      await _tap(tester, _en.resumeAction);
      expect(find.text(_en.nameInvalid('2', '50')), findsOneWidget);
      expect(auth.registrations, hasLength(1));
      await _enter(tester, _en.nameLabel, '  Nour Hassan ');
      await _tap(tester, _en.resumeAction);
      expect(_customerHome, findsOneWidget);
      expect(auth.signUpEmails, hasLength(1));
      expect(auth.registrations.last.displayName, 'Nour Hassan');
      await _close(tester);
    });

    testWidgets('signing in to an unfinished account resumes it', (
      tester,
    ) async {
      final auth = _repository();
      await auth.inner.signUpWithEmail(email: _email, password: _password);
      await auth.inner.signOut();
      await pumpDawrApp(tester, authRepository: auth);
      await _tap(tester, _en.signInAction);
      await _enter(tester, _en.emailLabel, _email);
      await _enter(tester, _en.passwordLabel, _password);
      await _tap(tester, _en.signInAction);
      expect(_roleStep, findsOneWidget);
      expect(find.text('Finish setting up your account'), findsOneWidget);
      expect(auth.registrations, isEmpty);
    });

    testWidgets('a new Google account is offered its own name', (tester) async {
      final auth = _repository();
      await pumpDawrApp(tester, authRepository: auth);
      final google = find.byType(GoogleSignInButton);
      await tester.ensureVisible(google);
      await tester.tap(google);
      await tester.pumpAndSettle();
      expect(_textIn(tester, _en.nameLabel), 'Dawr User');
      await _choose(tester, _en.roleProviderLabel);
      await _tap(tester, _en.resumeAction);
      expect(_providerHome, findsOneWidget);
    });

    for (final (step, screen, start) in [
      (
        'registering',
        _register,
        (WidgetTester tester, FlakyAuthRepository auth) async {
          await _openRegister(tester, AccountRole.customer);
          await _fillRegister(tester);
          await _tap(tester, _en.registerCustomerAction);
        },
      ),
      (
        'finishing',
        _roleStep,
        (WidgetTester tester, FlakyAuthRepository auth) async {
          await auth.inner.signInWithGoogle();
          await tester.pumpAndSettle();
          await _choose(tester, _en.roleCustomerLabel);
          await _tap(tester, _en.resumeAction);
        },
      ),
    ]) {
      testWidgets('a profile read that fails while $step holds the form until '
          'it recovers', (tester) async {
        final connectivity = SwitchableConnectivity();
        addTearDown(connectivity.close);
        final auth = _repository()..registerGate = Completer<void>();
        await pumpDawrApp(
          tester,
          authRepository: auth,
          connectivity: connectivity,
        );
        await start(tester, auth);
        expect(auth.registrations, hasLength(1));
        auth.failOpenProfileReads(_refused);
        await _expectStays(tester, screen);
        expect(_isEnabled(tester, _en.registerPending), isFalse);

        // Reconnecting reads the profile again.
        connectivity.online = false;
        await _expectStays(tester, screen);
        connectivity.online = true;
        await _expectStays(tester, screen);
        expect(_isEnabled(tester, _en.registerPending), isFalse);

        auth.registerGate!.complete();
        await tester.pumpAndSettle();
        expect(_customerHome, findsOneWidget);
        expect(auth.registrations, hasLength(1));
        await _close(tester);
      });

      testWidgets('a profile read that fails while $step is reported once '
          'API-01 returns', (tester) async {
        final auth = _repository()..registerGate = Completer<void>();
        await pumpDawrApp(tester, authRepository: auth);
        await start(tester, auth);
        auth.failOpenProfileReads(_refused);
        await _expectStays(tester, screen);

        auth.registerGate!.complete();
        await tester.pumpAndSettle();
        expect(_sessionError, findsOneWidget);
        await _tap(tester, _en.retryAction);
        expect(_customerHome, findsOneWidget);
        expect(auth.registrations, hasLength(1));
        await _close(tester);
      });
    }

    testWidgets('an empty cache on reconnect does not interrupt the step', (
      tester,
    ) async {
      final connectivity = SwitchableConnectivity();
      addTearDown(connectivity.close);
      final auth = _repository(signedIn: true);
      await pumpDawrApp(
        tester,
        authRepository: auth,
        connectivity: connectivity,
      );
      await _enter(tester, _en.nameLabel, 'Nour Hassan');
      connectivity.online = false;
      await _expectStays(tester, _roleStep);

      auth
        ..emptyCacheFirst = true
        ..profileGate = Completer<void>();
      connectivity.online = true;
      await _expectStays(tester, _roleStep);
      auth.profileGate!.complete();
      await _expectStays(tester, _roleStep);
      expect(_textIn(tester, _en.nameLabel), 'Nour Hassan');
      expect(find.byKey(const Key('offline_banner')), findsNothing);
    });

    testWidgets('signing out forgets the role and name', (tester) async {
      final auth = _repository()..registerErrors.add(_unavailable);
      await pumpDawrApp(tester, authRepository: auth);
      await _openRegister(tester, AccountRole.customer);
      await _fillRegister(tester);
      await _tap(tester, _en.registerCustomerAction);
      await _tap(tester, _en.signOutAction);
      expect(_welcome, findsOneWidget);
      await _tap(tester, _en.getStartedAction);
      expect(_isEnabled(tester, _en.continueAction), isFalse);
      expect(_checked(tester, _customerCard), CheckedState.isFalse);
    });
  });

  group('Offline', () {
    testWidgets('forms are locked with a reason and send nothing later', (
      tester,
    ) async {
      final connectivity = SwitchableConnectivity();
      addTearDown(connectivity.close);
      final auth = _repository();
      final semantics = tester.ensureSemantics();
      await pumpDawrApp(
        tester,
        authRepository: auth,
        connectivity: connectivity,
      );
      await _openRegister(tester, AccountRole.customer);
      await _fillRegister(tester);
      connectivity.online = false;
      await tester.pumpAndSettle();
      expect(_isEnabled(tester, _en.registerCustomerAction), isFalse);
      expect(
        find.text(
          'You’re offline. Connect to the internet to create your account.',
        ),
        findsOneWidget,
      );
      // The app's own banner is the only announcement.
      expect(_announced(tester).single, startsWith('Offline'));
      await _submitFromKeyboard(tester, _en.passwordLabel);
      await _tap(tester, _en.registerCustomerAction);

      await _tap(tester, _en.signInAction);
      expect(_isEnabled(tester, _en.signInAction), isFalse);
      expect(
        find.text('You’re offline. Connect to the internet to sign in.'),
        findsOneWidget,
      );
      await _enter(tester, _en.emailLabel, _email);
      await _enter(tester, _en.passwordLabel, _password);
      await _submitFromKeyboard(tester, _en.passwordLabel);

      connectivity.online = true;
      await tester.pumpAndSettle();
      expect(auth.signUpEmails, isEmpty);
      expect(auth.signInEmails, isEmpty);
      expect(_isEnabled(tester, _en.signInAction), isTrue);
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
        final auth = _repository();
        final held = gate(auth);
        await pumpDawrApp(
          tester,
          authRepository: auth,
          connectivity: connectivity,
        );
        await _openRegister(tester, AccountRole.customer);
        await _fillRegister(tester);
        await _tap(tester, _en.registerCustomerAction);
        connectivity.online = false;
        await _expectStays(tester, _register);
        expect(_isEnabled(tester, _en.registerPending), isFalse);
        held.complete();
        await tester.pumpAndSettle();
        expect(auth.registrations, isEmpty);

        connectivity.online = true;
        await tester.pumpAndSettle();
        expect(auth.registrations, isEmpty);
        expect(_roleStep, findsOneWidget);
        expect(_checked(tester, _customerCard), CheckedState.isTrue);

        await _tap(tester, _en.resumeAction);
        expect(_customerHome, findsOneWidget);
        expect(auth.signUpEmails, hasLength(1));
        expect(auth.registrations, hasLength(1));
        await _close(tester);
      });
    }

    testWidgets('a connection that returns mid-submission still needs a tap', (
      tester,
    ) async {
      final connectivity = SwitchableConnectivity();
      addTearDown(connectivity.close);
      final auth = _repository()..signUpGate = Completer<void>();
      await pumpDawrApp(
        tester,
        authRepository: auth,
        connectivity: connectivity,
      );
      await _openRegister(tester, AccountRole.customer);
      await _fillRegister(tester);
      await _tap(tester, _en.registerCustomerAction);
      connectivity.online = false;
      await tester.pumpAndSettle();
      connectivity.online = true;
      await tester.pumpAndSettle();
      auth.signUpGate!.complete();
      await tester.pumpAndSettle();
      expect(auth.registrations, isEmpty);
      expect(_roleStep, findsOneWidget);
    });

    testWidgets('finishing registration waits for a tap after reconnecting', (
      tester,
    ) async {
      final connectivity = SwitchableConnectivity();
      addTearDown(connectivity.close);
      final auth = _repository(signedIn: true);
      await pumpDawrApp(
        tester,
        authRepository: auth,
        connectivity: connectivity,
      );
      connectivity.online = false;
      await tester.pumpAndSettle();
      // Choosing is not sending, so the role can be picked meanwhile.
      await _choose(tester, _en.roleCustomerLabel);
      await _enter(tester, _en.nameLabel, 'Nour Hassan');
      expect(_isEnabled(tester, _en.resumeAction), isFalse);
      expect(find.text(_en.resumeOffline), findsOneWidget);
      await _submitFromKeyboard(tester, _en.nameLabel);

      connectivity.online = true;
      await tester.pumpAndSettle();
      expect(auth.registrations, isEmpty);
      expect(_isEnabled(tester, _en.resumeAction), isTrue);
    });
  });
}

final _now = DateTime.utc(2026, 12, 20, 12);
final _en = lookupAppLocalizations(const Locale('en'));
const _email = 'nour@example.com';
const _password = 'password123';
const _unavailable = ApiFailure(errorCode: 'service_unavailable');
const _refused = ApiFailure(errorCode: 'forbidden_role');

final _welcome = find.byKey(const Key('dawr_welcome_screen'));
final _roleStep = find.byKey(const Key('dawr_role_selection'));
final _register = find.byKey(const Key('dawr_register'));
final _signIn = find.byKey(const Key('dawr_sign_in'));
final _sessionError = find.byKey(const Key('dawr_session_error'));
final _launch = find.byKey(const Key('dawr_launch_marker'));
final _customerHome = find.byKey(const Key('dawr_customer_shell'));
final _providerHome = find.byKey(const Key('dawr_provider_onboarding'));

/// A fake that starts signed out, signed in without a profile ([signedIn]) or
/// signed in to a registered account ([signedInAs]).
FlakyAuthRepository _repository({
  bool signedIn = false,
  AccountRole? signedInAs,
}) {
  final inner = FakeAuthRepository(
    clock: FixedClock(_now),
    initialUser: signedIn || signedInAs != null
        ? AuthUser(uid: 'u1', email: 'nour@example.com', lastAuthAt: _now)
        : null,
    initialProfile: signedInAs == null ? null : _profile('u1', signedInAs),
  );
  addTearDown(inner.dispose);
  return FlakyAuthRepository(inner);
}

/// Registers [_email] under [role] and leaves nobody signed in.
Future<void> _createAccount(FlakyAuthRepository auth, AccountRole role) async {
  await auth.inner.signUpWithEmail(email: _email, password: _password);
  await auth.inner.registerUser(
    role: role,
    displayName: 'Nour Hassan',
    language: 'en',
  );
  await auth.inner.signOut();
}

UserAccount _profile(String uid, AccountRole role) => UserAccount(
  uid: uid,
  role: role,
  displayName: 'Nour Hassan',
  language: 'en',
  orgId: null,
  memberRole: null,
  assignedQueueIds: const [],
  hasFcmToken: false,
  createdAt: _now,
  updatedAt: _now,
);

/// Role cards read their name and what the role is for as one control.
final _customerCard = '${_en.roleCustomerLabel}\n${_en.roleCustomerBody}';
final _providerCard = '${_en.roleProviderLabel}\n${_en.roleProviderBody}';

CheckedState _checked(WidgetTester tester, String label) {
  final data = tester
      .getSemantics(find.bySemanticsLabel(label))
      .getSemanticsData();
  expect(data.flagsCollection.isInMutuallyExclusiveGroup, isTrue);
  return data.flagsCollection.isChecked;
}

Future<void> _choose(WidgetTester tester, String role) async {
  await tester.ensureVisible(find.text(role));
  await tester.tap(find.text(role));
  await tester.pumpAndSettle();
}

/// Goes from Welcome to the registration form for [role].
Future<void> _openRegister(WidgetTester tester, AccountRole role) async {
  await _tap(tester, _en.getStartedAction);
  await _choose(
    tester,
    role == AccountRole.customer
        ? _en.roleCustomerLabel
        : _en.roleProviderLabel,
  );
  await _tap(tester, _en.continueAction);
}

Future<void> _fillRegister(WidgetTester tester) async {
  await _enter(tester, _en.nameLabel, '  Nour Hassan ');
  await _enter(tester, _en.emailLabel, _email);
  await _enter(tester, _en.passwordLabel, _password);
}

String _textIn(WidgetTester tester, String label) =>
    tester.widget<TextField>(findField(label)).controller!.text.trim();

/// What TalkBack would read out for the current screen's status.
List<String> _announced(WidgetTester tester) => [
  for (final node
      in find.semantics
          .byPredicate((node) => node.flagsCollection.isLiveRegion)
          .evaluate())
    node.label,
];

/// Errors marked as alerts, whether or not they are read out unasked.
List<String> _alerts(WidgetTester tester) {
  final labels = <String>[];
  bool collect(SemanticsNode node) {
    if (node.label.isNotEmpty) labels.add(node.label);
    node.visitChildren(collect);
    return true;
  }

  find.semantics
      .byPredicate((node) => node.role == SemanticsRole.alert)
      .evaluate()
      .forEach(collect);
  return labels;
}

/// Presses the keyboard's action while [label]'s field has focus.
Future<void> _submitFromKeyboard(WidgetTester tester, String label) async {
  await tester.showKeyboard(findField(label));
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

/// A pending [screen] can't be left, edited or reached by the keyboard.
Future<void> _expectHeld(
  WidgetTester tester,
  Finder screen, {
  required String submitWith,
}) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  final settings = find.text('Settings');
  await tester.ensureVisible(settings);
  await tester.tap(settings);
  await tester.pumpAndSettle();
  expect(screen, findsOneWidget);
  expect(find.text(_en.settingsAppearance), findsNothing);
  final field = findField(submitWith);
  expect(tester.widget<TextField>(field).enabled, isFalse);
}

/// Steps through frames, checking that no other screen takes over [screen].
Future<void> _expectStays(WidgetTester tester, Finder screen) async {
  for (var frame = 0; frame < 30; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
    expect(screen, findsOneWidget);
    for (final other in [_roleStep, _launch, _sessionError, _signIn]) {
      if (other != screen) expect(other, findsNothing);
    }
  }
}

/// Steps from a form to [until], checking that neither the role step nor the
/// launch screen shows in any frame.
Future<void> _expectNoDetour(
  WidgetTester tester, {
  required Finder until,
}) async {
  for (var frame = 0; frame < 60; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
    expect(_roleStep, findsNothing);
    expect(_launch, findsNothing);
  }
  expect(until, findsOneWidget);
}

Future<void> _enter(WidgetTester tester, String label, String text) async {
  await tester.enterText(findField(label), text);
  await tester.pump();
}

/// Taps the button labeled [label], scrolling to it first.
Future<void> _tap(WidgetTester tester, String label) async {
  final button = _button(label);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Finder _button(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
);

bool _isEnabled(WidgetTester tester, String label) =>
    tester.widget<ButtonStyleButton>(_button(label)).enabled;

Future<void> _back(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Back'));
  await tester.pumpAndSettle();
}

/// Ends timers owned by a signed-in Customer's live Tickets.
Future<void> _close(WidgetTester tester) =>
    tester.pumpWidget(const SizedBox.shrink());

final class _ReadOnlyPreferences implements PreferencesStore {
  @override
  Future<String?> readString(String key) async => null;

  @override
  Future<void> writeString(String key, String? value) async =>
      throw Exception('write failed');
}
