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
  const sent = 'Verification link sent. Check your inbox and spam folder.';
  const unsent =
      'We couldn’t send the verification link. Resend it to try again.';
  const resend = 'Resend verification link';

  group('Registration', () {
    testWidgets('a Service Provider is sent one link and reads the notice', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final auth = fakeAuth();
      await pumpDawrApp(tester, authRepository: auth);
      await _register(tester, AccountRole.serviceProvider);

      expect(verificationScreen, findsOneWidget);
      expect(providerHome, findsNothing);
      expect(find.text('Verify your email'), findsOneWidget);
      expect(
        find.text(
          'Check your inbox at \u2066nour@example.com\u2069 and open the '
          'verification link before creating or joining an organization.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Management tools unlock after verification.'),
        findsOneWidget,
      );
      expect(announced(tester), [
        'Verification link sent. Check your inbox and spam folder.',
      ]);
      expect(auth.verificationSends, 1);
      expect(auth.inner.verificationRecipients, [testEmail]);
      semantics.dispose();
    });

    testWidgets('a Customer is sent nothing', (tester) async {
      final auth = fakeAuth();
      await pumpDawrApp(tester, authRepository: auth);
      await _register(tester, AccountRole.customer);
      expect(customerHome, findsOneWidget);
      expect(auth.verificationSends, 0);
      await closeApp(tester);
    });

    testWidgets(
      'a failed API-01 sends nothing until the resumed one succeeds',
      (tester) async {
        final auth = fakeAuth()..registerErrors.add(unavailable);
        await pumpDawrApp(tester, authRepository: auth);
        await _register(tester, AccountRole.serviceProvider);
        expect(roleStep, findsOneWidget);
        expect(auth.verificationSends, 0);

        await tapButton(tester, en.resumeAction);
        expect(verificationScreen, findsOneWidget);
        expect(find.text(sent), findsOneWidget);
        expect(auth.verificationSends, 1);
      },
    );

    testWidgets('a failed API-01 resumed as a Customer sends nothing', (
      tester,
    ) async {
      final auth = fakeAuth()..registerErrors.add(unavailable);
      await pumpDawrApp(tester, authRepository: auth);
      await _register(tester, AccountRole.serviceProvider);

      await chooseRole(tester, en.roleCustomerLabel);
      await tapButton(tester, en.resumeAction);
      expect(customerHome, findsOneWidget);
      expect(auth.verificationSends, 0);
      await closeApp(tester);
    });

    testWidgets('an API-01 whose answer was lost says no link was sent', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final auth = fakeAuth()..lostRegisterResponses.add(unavailable);
      await pumpDawrApp(tester, authRepository: auth);
      await _register(tester, AccountRole.serviceProvider);

      expect(verificationScreen, findsOneWidget);
      expect(announced(tester), [unsent]);
      expect(alerts(tester), [unsent]);
      expect(auth.verificationSends, 0);

      await tapButton(tester, resend);
      expect(announced(tester), [sent]);
      expect(auth.inner.verificationRecipients, [testEmail]);
      semantics.dispose();
    });

    for (final (step, isResumed, isLost) in [
      ('registering', false, false),
      ('registering, when it is lost', false, true),
      ('finishing registration', true, false),
      ('finishing registration, when it is lost', true, true),
    ]) {
      testWidgets('the notice waits for the API-01 answer while $step', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        final auth = fakeAuth();
        if (isResumed) auth.registerErrors.add(unavailable);
        await pumpDawrApp(tester, authRepository: auth);
        auth.registerReplyGate = Completer<void>();
        if (isLost) auth.lostRegisterResponses.add(unavailable);
        await _register(tester, AccountRole.serviceProvider);
        if (isResumed) await tapButton(tester, en.resumeAction);

        // The profile is there already, and acting on the notice now would
        // cross the link that registration still has to send.
        await expectStays(tester, isResumed ? roleStep : registerScreen);
        expect(isButtonEnabled(tester, en.registerPending), isFalse);
        if (isResumed) {
          expect(checkedState(tester, providerCard), CheckedState.isTrue);
        }
        expect(auth.verificationSends, 0);

        auth.registerReplyGate!.complete();
        await tester.pumpAndSettle();
        expect(verificationScreen, findsOneWidget);
        expect(announced(tester), [isLost ? unsent : sent]);
        expect(auth.verificationSends, isLost ? 0 : 1);
        semantics.dispose();
      });
    }

    testWidgets('a connection lost on the way sends nothing on reconnect', (
      tester,
    ) async {
      final connectivity = SwitchableConnectivity();
      addTearDown(connectivity.close);
      final auth = fakeAuth()..registerGate = Completer<void>();
      await pumpDawrApp(
        tester,
        authRepository: auth,
        connectivity: connectivity,
      );
      await _register(tester, AccountRole.serviceProvider);

      connectivity.online = false;
      await tester.pumpAndSettle();
      connectivity.online = true;
      await tester.pumpAndSettle();
      auth.registerGate!.complete();
      await tester.pumpAndSettle();

      expect(verificationScreen, findsOneWidget);
      expect(find.text(unsent), findsOneWidget);
      expect(auth.verificationSends, 0);
    });

    testWidgets('a connection lost before API-01 is owned up to if the account '
        'turns out to be registered', (tester) async {
      final connectivity = SwitchableConnectivity();
      addTearDown(connectivity.close);
      final auth = fakeAuth()
        ..signUpFindsAccount = true
        ..signUpGate = Completer<void>();
      await createAccount(auth, AccountRole.serviceProvider);
      await pumpDawrApp(
        tester,
        authRepository: auth,
        connectivity: connectivity,
      );
      await _register(tester, AccountRole.serviceProvider);

      connectivity.online = false;
      await tester.pumpAndSettle();
      connectivity.online = true;
      await tester.pumpAndSettle();
      auth.signUpGate!.complete();
      await tester.pumpAndSettle();

      expect(verificationScreen, findsOneWidget);
      expect(find.text(unsent), findsOneWidget);
      expect(auth.verificationSends, 0);
      expect(auth.registrations, isEmpty);
    });
  });

  group('Who is held', () {
    testWidgets('an unverified provider signing in again, with nothing sent', (
      tester,
    ) async {
      final auth = fakeAuth();
      await createAccount(auth, AccountRole.serviceProvider);
      await pumpDawrApp(tester, authRepository: auth);
      await _signIn(tester);

      expect(verificationScreen, findsOneWidget);
      expect(find.text(sent), findsNothing);
      expect(find.text(unsent), findsNothing);
      expect(auth.verificationSends, 0);
    });

    testWidgets('a provider following a link to onboarding', (tester) async {
      final auth = fakeAuth();
      await auth.inner.signUpWithEmail(
        email: testEmail,
        password: testPassword,
      );
      await auth.inner.registerUser(
        role: AccountRole.serviceProvider,
        displayName: 'Nour Hassan',
        language: 'en',
      );
      await pumpDawrApp(
        tester,
        authRepository: auth,
        initialLocation: AppRoutes.providerOnboarding,
      );
      expect(verificationScreen, findsOneWidget);
      expect(providerHome, findsNothing);
    });

    testWidgets('not a Google provider', (tester) async {
      final auth = fakeAuth();
      await pumpDawrApp(tester, authRepository: auth);
      await openRegister(tester, AccountRole.serviceProvider);
      await tester.ensureVisible(find.byType(GoogleSignInButton));
      await tester.tap(find.byType(GoogleSignInButton));
      await tester.pumpAndSettle();
      expect(providerHome, findsOneWidget);
      expect(auth.verificationSends, 0);
    });

    for (final (memberRole, shell) in [
      (MemberRole.staff, const Key('dawr_staff_shell')),
      (MemberRole.admin, const Key('dawr_admin_shell')),
    ]) {
      testWidgets('not an unverified ${memberRole.name}', (tester) async {
        final auth = fakeAuth();
        await createAccount(auth, AccountRole.serviceProvider);
        final user = await auth.inner.signInWithEmail(
          email: testEmail,
          password: testPassword,
        );
        auth.inner.updateMembership(
          user.uid,
          orgId: 'org_1',
          memberRole: memberRole,
        );
        await pumpDawrApp(tester, authRepository: auth);
        expect(find.byKey(shell), findsOneWidget);
        expect(verificationScreen, findsNothing);
        await closeApp(tester);
      });
    }
  });

  group('Settings', () {
    testWidgets('an unverified provider has their account there and comes back '
        'to the notice', (tester) async {
      final auth = fakeAuth();
      await pumpDawrApp(tester, authRepository: auth);
      await _register(tester, AccountRole.serviceProvider);
      await tapVisible(tester, find.text('Settings'));
      expect(textIn(tester, en.nameLabel), 'Nour Hassan');

      await tapVisible(tester, find.text('Privacy policy'));
      await tapVisible(tester, find.byType(BackButton));
      await tapVisible(tester, find.text('العربية'));
      expect(auth.profileUpdates, [(displayName: null, language: 'ar')]);

      await tapVisible(tester, find.byType(BackButton));
      expect(verificationScreen, findsOneWidget);
      expect(find.text('أكّد بريدك الإلكتروني'), findsOneWidget);
      expect(auth.verificationSends, 1);
    });

    testWidgets('signing out there leaves for Welcome', (tester) async {
      final auth = fakeAuth();
      await pumpDawrApp(tester, authRepository: auth);
      await _register(tester, AccountRole.serviceProvider);
      await tapVisible(tester, find.text('Settings'));
      await tapButton(tester, 'Sign out');
      expect(welcomeScreen, findsOneWidget);
      expect(auth.currentUser, isNull);
    });
  });

  group('Resend', () {
    testWidgets('sends one link at a time and keeps Sign out available', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final auth = fakeAuth()..verificationGate = Completer<void>();
      await pumpDawrApp(tester, authRepository: auth);
      await _register(tester, AccountRole.serviceProvider);

      // The first link is still on its way, and the form didn't wait for it.
      expect(verificationScreen, findsOneWidget);
      expect(announced(tester), ['Sending verification link…']);
      expect(isButtonEnabled(tester, 'Check again'), isFalse);
      expect(isButtonEnabled(tester, resend), isFalse);
      expect(isButtonEnabled(tester, en.signOutAction), isTrue);

      auth.verificationGate!.complete();
      await tester.pumpAndSettle();
      auth.verificationGate = Completer<void>();
      final button = buttonLabeled(resend);
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(announced(tester), ['Sending verification link…']);
      auth.verificationGate!.complete();
      await tester.pumpAndSettle();
      expect(announced(tester), [sent]);
      expect(auth.verificationSends, 2);
      semantics.dispose();
    });

    testWidgets('a failed send is explained and retried by hand', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final auth = fakeAuth()
        ..verificationErrors.addAll([
          unavailable,
          const ApiFailure(
            errorCode: 'rate_limited',
            params: {'retryAfterSeconds': 30},
          ),
        ]);
      await pumpDawrApp(tester, authRepository: auth);
      await _register(tester, AccountRole.serviceProvider);
      expect(announced(tester), [unsent]);
      expect(alerts(tester), [unsent]);

      await tapButton(tester, resend);
      const limited = 'Too many attempts. Try again in 30 seconds.';
      expect(announced(tester), [limited]);
      expect(alerts(tester), [limited]);
      expect(auth.verificationSends, 2);

      await tapButton(tester, resend);
      expect(announced(tester), [sent]);
      semantics.dispose();
    });

    testWidgets('offline, both actions wait and nothing is sent later', (
      tester,
    ) async {
      final connectivity = SwitchableConnectivity();
      addTearDown(connectivity.close);
      final auth = fakeAuth();
      await pumpDawrApp(
        tester,
        authRepository: auth,
        connectivity: connectivity,
      );
      await _register(tester, AccountRole.serviceProvider);

      connectivity.online = false;
      await tester.pumpAndSettle();
      const offline =
          'You’re offline. Connect to the internet to verify your email. '
          'Nothing is sent automatically.';
      expect(find.text(offline), findsOneWidget);
      expect(isButtonEnabled(tester, 'Check again'), isFalse);
      expect(isButtonEnabled(tester, resend), isFalse);

      connectivity.online = true;
      await tester.pumpAndSettle();
      expect(find.text(offline), findsNothing);
      expect(isButtonEnabled(tester, resend), isTrue);
      expect(auth.verificationSends, 1);
      expect(auth.refreshes, 0);
    });

    testWidgets('a send still pending at Sign out says nothing to the next '
        'account', (tester) async {
      final semantics = tester.ensureSemantics();
      final auth = fakeAuth();
      await auth.inner.signUpWithEmail(
        email: 'mona@example.com',
        password: testPassword,
      );
      await auth.inner.registerUser(
        role: AccountRole.serviceProvider,
        displayName: 'Mona Ali',
        language: 'en',
      );
      await auth.inner.signOut();
      auth.verificationGate = Completer<void>();
      auth.verificationErrors.add(unavailable);
      await pumpDawrApp(tester, authRepository: auth);
      await _register(tester, AccountRole.serviceProvider);

      await tapButton(tester, en.signOutAction);
      expect(welcomeScreen, findsOneWidget);
      await _signIn(tester, email: 'mona@example.com');
      expect(verificationScreen, findsOneWidget);
      expect(announced(tester), isEmpty);
      expect(isButtonEnabled(tester, resend), isTrue);

      auth.verificationGate!.complete();
      await tester.pumpAndSettle();
      expect(announced(tester), isEmpty);
      expect(find.text(unsent), findsNothing);
      semantics.dispose();
    });
  });

  group('Check again', () {
    const notYet =
        'Your email isn’t verified yet. Open the link in the email, then '
        'check again.';

    testWidgets('says so while the email is still unverified, without ever '
        'leaving the notice', (tester) async {
      final semantics = tester.ensureSemantics();
      final auth = fakeAuth();
      await pumpDawrApp(tester, authRepository: auth, reduceMotion: false);
      await _register(tester, AccountRole.serviceProvider);

      // Reading the account again must not wait on the profile again.
      auth
        ..profileGate = Completer<void>()
        ..refreshGate = Completer<void>();
      final check = buttonLabeled('Check again');
      await tester.ensureVisible(check);
      await tester.pumpAndSettle();
      await tester.tap(check);
      await tester.tap(check);
      await tester.pumpAndSettle();
      expect(announced(tester), ['Checking verification…']);
      expect(isButtonEnabled(tester, 'Check again'), isFalse);
      expect(isButtonEnabled(tester, 'Resend verification link'), isFalse);
      expect(isButtonEnabled(tester, en.signOutAction), isTrue);

      auth.refreshGate!.complete();
      await expectStays(tester, verificationScreen);
      expect(announced(tester), [notYet]);
      expect(isButtonEnabled(tester, 'Check again'), isTrue);
      expect(auth.refreshes, 1);
      semantics.dispose();
    });

    testWidgets('moves on once the link was opened', (tester) async {
      final auth = fakeAuth();
      await pumpDawrApp(tester, authRepository: auth, reduceMotion: false);
      await _register(tester, AccountRole.serviceProvider);

      auth.inner.markEmailVerified(testEmail);
      await tester.pumpAndSettle();
      // The app can't see that by itself.
      expect(verificationScreen, findsOneWidget);

      auth.profileGate = Completer<void>();
      await tester.ensureVisible(buttonLabeled('Check again'));
      await tester.pumpAndSettle();
      await tester.tap(buttonLabeled('Check again'));
      await expectNoDetour(tester, until: providerHome);
      await tester.pumpAndSettle();
      expect(verificationScreen, findsNothing);
    });

    testWidgets('a failed check is explained and retried by hand', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final auth = fakeAuth()..refreshErrors.add(unavailable);
      await pumpDawrApp(tester, authRepository: auth);
      await _register(tester, AccountRole.serviceProvider);

      await tapButton(tester, 'Check again');
      expect(announced(tester), [en.errorServiceUnavailable]);
      expect(alerts(tester), [en.errorServiceUnavailable]);
      expect(auth.refreshes, 1);

      await tapButton(tester, 'Check again');
      expect(announced(tester), [notYet]);
      expect(auth.refreshes, 2);
      semantics.dispose();
    });
  });
}

/// Registers [testEmail] under [role] from Welcome.
Future<void> _register(WidgetTester tester, AccountRole role) async {
  await openRegister(tester, role);
  await fillRegister(tester);
  await tapButton(
    tester,
    role == AccountRole.customer
        ? en.registerCustomerAction
        : en.registerProviderAction,
  );
}

/// Signs in from Welcome.
Future<void> _signIn(WidgetTester tester, {String email = testEmail}) async {
  await tapButton(tester, en.signInAction);
  await enterInField(tester, en.emailLabel, email);
  await enterInField(tester, en.passwordLabel, testPassword);
  await tapButton(tester, en.signInAction);
}
