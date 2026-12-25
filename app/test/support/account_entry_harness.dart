import 'dart:ui' show CheckedState, SemanticsRole;

import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_harness.dart';
import 'flaky_auth_repository.dart';

/// What the account-entry tests share: a fake to start from, the screens they
/// move between and the steps a person takes on them.
final testNow = DateTime.utc(2026, 12, 20, 12);
final en = lookupAppLocalizations(const Locale('en'));
final ar = lookupAppLocalizations(const Locale('ar'));
const testEmail = 'nour@example.com';
const testPassword = 'password123';
const unavailable = ApiFailure(errorCode: 'service_unavailable');
final welcomeScreen = find.byKey(const Key('dawr_welcome_screen'));
final roleStep = find.byKey(const Key('dawr_role_selection'));
final registerScreen = find.byKey(const Key('dawr_register'));
final signInScreen = find.byKey(const Key('dawr_sign_in'));
final sessionErrorScreen = find.byKey(const Key('dawr_session_error'));
final launchScreen = find.byKey(const Key('dawr_launch_marker'));
final customerHome = find.byKey(const Key('dawr_customer_shell'));
final providerHome = find.byKey(const Key('dawr_provider_onboarding'));
final resetScreen = find.byKey(const Key('dawr_password_reset'));
final verificationScreen = find.byKey(const Key('dawr_email_verification'));

/// A fake that starts signed out, signed in without a profile ([signedIn]) or
/// signed in to a registered account ([signedInAs]).
FlakyAuthRepository fakeAuth({bool signedIn = false, AccountRole? signedInAs}) {
  final inner = FakeAuthRepository(
    clock: FixedClock(testNow),
    initialUser: signedIn || signedInAs != null
        ? AuthUser(uid: 'u1', email: 'nour@example.com', lastAuthAt: testNow)
        : null,
    initialProfile: signedInAs == null ? null : _profile('u1', signedInAs),
  );
  addTearDown(inner.dispose);
  return FlakyAuthRepository(inner);
}

/// Registers [testEmail] under [role] and leaves nobody signed in.
Future<void> createAccount(FlakyAuthRepository auth, AccountRole role) async {
  await auth.inner.signUpWithEmail(email: testEmail, password: testPassword);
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
  createdAt: testNow,
  updatedAt: testNow,
);

/// Role cards read their name and what the role is for as one control.
final customerCard = '${en.roleCustomerLabel}\n${en.roleCustomerBody}';
final providerCard = '${en.roleProviderLabel}\n${en.roleProviderBody}';

CheckedState checkedState(WidgetTester tester, String label) {
  final data = tester
      .getSemantics(find.bySemanticsLabel(label))
      .getSemanticsData();
  expect(data.flagsCollection.isInMutuallyExclusiveGroup, isTrue);
  return data.flagsCollection.isChecked;
}

Future<void> chooseRole(WidgetTester tester, String role) async {
  await tester.ensureVisible(find.text(role));
  await tester.tap(find.text(role));
  await tester.pumpAndSettle();
}

/// Goes from Welcome to the registration form for [role].
Future<void> openRegister(WidgetTester tester, AccountRole role) async {
  await tapButton(tester, en.getStartedAction);
  await chooseRole(
    tester,
    role == AccountRole.customer ? en.roleCustomerLabel : en.roleProviderLabel,
  );
  await tapButton(tester, en.continueAction);
}

Future<void> fillRegister(WidgetTester tester) async {
  await enterInField(tester, en.nameLabel, '  Nour Hassan ');
  await enterInField(tester, en.emailLabel, testEmail);
  await enterInField(tester, en.passwordLabel, testPassword);
}

String textIn(WidgetTester tester, String label) =>
    tester.widget<TextField>(findField(label)).controller!.text.trim();

/// What TalkBack would read out for the current screen's status.
List<String> announced(WidgetTester tester) => [
  for (final node
      in find.semantics
          .byPredicate((node) => node.flagsCollection.isLiveRegion)
          .evaluate())
    node.label,
];

/// Every status read out from [act] on, frame by frame.
Future<List<String>> heard(
  WidgetTester tester,
  Future<Object?> Function() act,
) async {
  final heard = <String>[];
  var live = announced(tester);
  await act();
  for (var frame = 0; frame < 30; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
    final now = announced(tester);
    heard.addAll(now.where((status) => !live.contains(status)));
    live = now;
  }
  return heard;
}

/// Errors marked as alerts, whether or not they are read out unasked.
List<String> alerts(WidgetTester tester) {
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

/// A pending [screen] can't be left, edited or reached by the keyboard.
Future<void> expectHeld(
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
  expect(find.text(en.settingsAppearance), findsNothing);
  final field = findField(submitWith);
  expect(tester.widget<TextField>(field).enabled, isFalse);
}

/// Steps through frames, checking that no other screen takes over [screen].
Future<void> expectStays(WidgetTester tester, Finder screen) async {
  for (var frame = 0; frame < 30; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
    expect(screen, findsOneWidget);
    for (final other in [
      roleStep,
      launchScreen,
      sessionErrorScreen,
      signInScreen,
    ]) {
      if (other != screen) expect(other, findsNothing);
    }
  }
}

/// Steps from a form to [until], checking that neither the role step nor the
/// launch screen shows in any frame.
Future<void> expectNoDetour(
  WidgetTester tester, {
  required Finder until,
}) async {
  for (var frame = 0; frame < 60; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
    expect(roleStep, findsNothing);
    expect(launchScreen, findsNothing);
  }
  expect(until, findsOneWidget);
}

Future<void> enterInField(
  WidgetTester tester,
  String label,
  String text,
) async {
  await tester.enterText(findField(label), text);
  await tester.pump();
}

/// Taps the button labeled [label], scrolling to it first.
Future<void> tapButton(WidgetTester tester, String label) async {
  final button = buttonLabeled(label);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Finder buttonLabeled(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
);

bool isButtonEnabled(WidgetTester tester, String label) =>
    tester.widget<ButtonStyleButton>(buttonLabeled(label)).enabled;

Future<void> goBack(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Back'));
  await tester.pumpAndSettle();
}

/// Ends timers owned by a signed-in Customer's live Tickets.
Future<void> closeApp(WidgetTester tester) =>
    tester.pumpWidget(const SizedBox.shrink());
