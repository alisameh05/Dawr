import 'dart:async';

import 'package:dawr/app.dart';
import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/data/fake_connectivity.dart';
import 'package:dawr/dev/dev_scenario_panel.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:dawr/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';

void main() {
  testWidgets('The debug build opens the panel from its own entry point', (
    tester,
  ) async {
    const connectivity = 'dev.fluttercommunity.plus/connectivity';
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger
      ..setMockMethodCallHandler(
        const MethodChannel(connectivity),
        (_) async => ['wifi'],
      )
      ..setMockStreamHandler(
        const EventChannel('${connectivity}_status'),
        MockStreamHandler.inline(onListen: (_, _) {}),
      );
    final messages = lookupAppLocalizations(const Locale('en'));
    await tester.pumpWidget(
      dawrRoot(
        const BuildInformation(number: 1),
        runtimeConfig: const DawrRuntimeConfig(mode: DawrRuntimeMode.fake),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dawr_welcome_screen')), findsOneWidget);
    expect(_panel, findsNothing);

    await tester.tap(find.bySemanticsLabel(messages.devScenariosOpen));
    await tester.pumpAndSettle();
    await _tapInPanel(tester, messages.devOffline);
    expect(find.byKey(const Key('offline_banner')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final brightness in Brightness.values) {
    for (final language in ['en', 'ar']) {
      for (final scale in [1.0, 2.0]) {
        testWidgets(
          'Every control is reachable at ${brightness.name} $language ${scale}x',
          (tester) async {
            final semantics = tester.ensureSemantics();
            final messages = lookupAppLocalizations(Locale(language));
            await _pumpWithPanel(
              tester,
              messages,
              brightness: brightness,
              textScale: scale,
            );
            for (final label in [
              messages.devRoleSignedOut,
              messages.devRoleNewAccount,
              messages.devRoleCustomer,
              messages.devRoleNewProvider,
              messages.devRoleStaff,
              messages.devRoleAdmin,
              messages.devVerifyEmail,
              messages.devGoogleSignsIn,
              messages.devGoogleCanceled,
              messages.devGoogleDeclined,
              messages.devGoogleFailed,
              messages.devGoogleNoName(_isolatedGoogle),
              messages.devInviteEmailSent,
              messages.devInviteEmailFailed,
              messages.devInviteEmailTimedOut,
              messages.devInviteEmailUnrecorded,
              messages.devOffline,
              messages.devMaintenance,
              messages.staffActionCallNext,
              messages.devSkip,
              messages.staffActionPause,
              messages.devAutoClose,
              messages.devDailyReset,
            ]) {
              final control = _inPanel(label);
              await tester.ensureVisible(control);
              await tester.pumpAndSettle();
              expect(control.hitTestable(), findsOneWidget, reason: label);
              await expectLater(
                tester,
                meetsGuideline(androidTapTargetGuideline),
              );
              await expectLater(
                tester,
                meetsGuideline(labeledTapTargetGuideline),
              );
            }
            // The app above the panel stays in view while controls change it.
            expect(
              tester.getSize(_panel).height,
              lessThanOrEqualTo(tester.view.physicalSize.height / 2),
            );
            expect(tester.takeException(), isNull);
            semantics.dispose();
            await tester.pumpWidget(const SizedBox.shrink());
          },
        );
      }
    }
  }

  for (final language in ['en', 'ar']) {
    testWidgets(
      'Each role in the panel re-routes the running app ($language)',
      (tester) async {
        final messages = lookupAppLocalizations(Locale(language));
        await _pumpWithPanel(tester, messages);

        for (final (role, home) in [
          (messages.devRoleNewAccount, 'dawr_role_selection'),
          (messages.devRoleCustomer, 'dawr_customer_shell'),
          (messages.devRoleNewProvider, 'dawr_provider_onboarding'),
          (messages.devRoleStaff, 'dawr_staff_shell'),
          (messages.devRoleAdmin, 'dawr_admin_shell'),
          (messages.devRoleSignedOut, 'dawr_welcome_screen'),
        ]) {
          await _tapInPanel(tester, role);
          expect(find.byKey(Key(home)), findsOneWidget, reason: role);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('Each Google outcome applies to the next sign-in only', (
    tester,
  ) async {
    final messages = lookupAppLocalizations(const Locale('en'));
    await _openSignInWithPanel(tester, messages);
    bool isSelected(String label) => tester
        .widget<ChoiceChip>(
          find.ancestor(of: _inPanel(label), matching: find.byType(ChoiceChip)),
        )
        .selected;
    expect(isSelected(messages.devGoogleSignsIn), isTrue);

    for (final (choice, note) in [
      (messages.devGoogleCanceled, messages.googleCanceled(_isolatedGoogle)),
      (messages.devGoogleDeclined, messages.googleDeclined(_isolatedGoogle)),
      (messages.devGoogleFailed, messages.googleFailed(_isolatedGoogle)),
    ]) {
      await _tapInPanel(tester, choice);
      expect(isSelected(choice), isTrue);
      await scrollAndTap(tester, find.byType(GoogleSignInButton));
      expect(find.text(note), findsOneWidget);
      // The panel stayed open and shows that the choice was used up.
      expect(isSelected(messages.devGoogleSignsIn), isTrue);
    }

    await scrollAndTap(tester, find.byType(GoogleSignInButton));
    expect(find.byKey(const Key('dawr_role_selection')), findsOneWidget);
    expect(_textIn(tester, messages.nameLabel), 'Dawr User');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('The next Google account can be one without a name', (
    tester,
  ) async {
    final messages = lookupAppLocalizations(const Locale('en'));
    await _openSignInWithPanel(tester, messages);
    await _tapInPanel(tester, messages.devGoogleNoName(_isolatedGoogle));
    await scrollAndTap(tester, find.byType(GoogleSignInButton));
    expect(find.byKey(const Key('dawr_role_selection')), findsOneWidget);
    expect(_textIn(tester, messages.nameLabel), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Invite email controls set the next fake email outcome, even '
      'offline', (tester) async {
    final messages = lookupAppLocalizations(const Locale('en'));
    await _pumpWithPanel(tester, messages);
    await _tapInPanel(tester, messages.devRoleAdmin);
    await _tapInPanel(tester, messages.devOffline);
    await _tapInPanel(tester, messages.devInviteEmailFailed);
    await _tapInPanel(tester, messages.devOffline);
    await tester.tap(find.bySemanticsLabel(messages.devScenariosClose));
    await tester.pumpAndSettle();

    await tapVisible(tester, find.text(messages.navAdminTeam));
    await tapVisible(tester, find.byKey(const Key('team_invite_button')));
    await tapVisible(
      tester,
      find.byKey(const Key('invite_queue_${FakeBackend.primaryQueueId}')),
    );
    await tapVisible(tester, find.byKey(const Key('invite_delivery_email')));
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('invite_email_field')),
        matching: find.byType(TextField),
      ),
      'mona@example.com',
    );
    await tapVisible(tester, find.byKey(const Key('invite_staff_submit')));

    expect(find.text(messages.inviteStaffResultEmailFailed), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('The Google controls only configure the fake, so they work '
      'offline', (tester) async {
    final messages = lookupAppLocalizations(const Locale('en'));
    await _openSignInWithPanel(tester, messages);
    await _tapInPanel(tester, messages.devOffline);
    await _tapInPanel(tester, messages.devGoogleCanceled);
    await _tapInPanel(tester, messages.devOffline);
    await scrollAndTap(tester, find.byType(GoogleSignInButton));
    expect(find.text(messages.googleCanceled(_isolatedGoogle)), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Marking the email verified lets Check again move on, even '
      'when done offline', (tester) async {
    final messages = lookupAppLocalizations(const Locale('en'));
    await _pumpWithPanel(tester, messages, viewport: const Size(390, 1800));
    bool canMark() => tester
        .widget<ButtonStyleButton>(
          find.ancestor(
            of: _inPanel(messages.devVerifyEmail),
            matching: find.bySubtype<ButtonStyleButton>(),
          ),
        )
        .enabled;
    expect(canMark(), isFalse);
    await tester.tap(find.bySemanticsLabel(messages.devScenariosClose));
    await tester.pumpAndSettle();

    await scrollAndTap(tester, find.text(messages.getStartedAction));
    await scrollAndTap(tester, find.text(messages.roleProviderLabel));
    await scrollAndTap(tester, find.text(messages.continueAction));
    await tester.enterText(findField(messages.nameLabel), 'Nour Hassan');
    await tester.enterText(findField(messages.emailLabel), 'nour@example.com');
    await tester.enterText(findField(messages.passwordLabel), 'password123');
    await scrollAndTap(tester, find.text(messages.registerProviderAction));
    await scrollAndTap(tester, find.text(messages.verifyCheckAction));
    expect(find.text(messages.verifyNotYet), findsOneWidget);

    await tester.tap(find.bySemanticsLabel(messages.devScenariosOpen));
    await tester.pumpAndSettle();
    expect(canMark(), isTrue);
    await _tapInPanel(tester, messages.devOffline);
    await _tapInPanel(tester, messages.devVerifyEmail);
    expect(canMark(), isFalse);
    await _tapInPanel(tester, messages.devOffline);
    // Only the fake changed: the app hasn't asked yet.
    expect(find.byKey(const Key('dawr_email_verification')), findsOneWidget);

    await tester.tap(find.bySemanticsLabel(messages.devScenariosClose));
    await tester.pumpAndSettle();
    await scrollAndTap(tester, find.text(messages.verifyCheckAction));
    expect(find.byKey(const Key('dawr_provider_onboarding')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Disables the Maintenance switch when startupConfigRepository is not fake',
    (tester) async {
      final messages = lookupAppLocalizations(const Locale('en'));
      final connectivity = FakeConnectivity(_DeviceNetwork());
      addTearDown(connectivity.close);
      await pumpDawrApp(
        tester,
        app: const DawrApp(debugTools: DevScenarioPanel.new),
        connectivity: connectivity,
        startupConfig: _NonFakeStartupConfigRepository(),
      );
      await tester.tap(find.bySemanticsLabel(messages.devScenariosOpen));
      await tester.pumpAndSettle();

      final tile = find.ancestor(
        of: _inPanel(messages.devMaintenance),
        matching: find.byType(SwitchListTile),
      );
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(tile).onChanged, isNull);

      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Offline shows the banner and locks actions until reconnect', (
    tester,
  ) async {
    final messages = lookupAppLocalizations(const Locale('en'));
    final device = _DeviceNetwork();
    await _pumpWithPanel(tester, messages, device: device);
    await _tapInPanel(tester, messages.devRoleNewAccount);
    expect(find.byKey(const Key('offline_banner')), findsNothing);
    expect(_enabled(tester, messages.signOutAction), isTrue);

    await _tapInPanel(tester, messages.devOffline);
    expect(find.byKey(const Key('offline_banner')), findsOneWidget);
    expect(_enabled(tester, messages.signOutAction), isFalse);
    // Signing in as someone else is an account action, locked like the rest.
    await _tapInPanel(tester, messages.devRoleStaff);
    expect(find.byKey(const Key('dawr_role_selection')), findsOneWidget);

    await _tapInPanel(tester, messages.devOffline);
    expect(find.byKey(const Key('offline_banner')), findsNothing);
    expect(_enabled(tester, messages.signOutAction), isTrue);
    expect(find.byKey(const Key('dawr_role_selection')), findsOneWidget);

    // Losing the real network still counts while the panel reads online.
    device.online = false;
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('offline_banner')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Maintenance shows the gate and can be turned off again', (
    tester,
  ) async {
    final messages = lookupAppLocalizations(const Locale('en'));
    await _pumpWithPanel(tester, messages);
    await _tapInPanel(tester, messages.devRoleCustomer);

    await _tapInPanel(tester, messages.devMaintenance);
    expect(find.byType(MaintenanceScreen), findsOneWidget);
    expect(find.byKey(const Key('dawr_customer_shell')), findsNothing);

    await _tapInPanel(tester, messages.devMaintenance);
    expect(find.byType(MaintenanceScreen), findsNothing);
    expect(find.byKey(const Key('dawr_customer_shell')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Queue actions update the Paper Pass', (tester) async {
    final messages = lookupAppLocalizations(const Locale('en'));
    await _pumpWithPanel(tester, messages);
    await _joinAsCustomer(tester, messages);
    final pass = find.byType(PaperPass);
    Finder onPass(String text) =>
        find.descendant(of: pass, matching: find.text(text));
    expect(onPass(messages.ticketStatusWaiting), findsOneWidget);

    await _tapInPanel(tester, messages.staffActionPause);
    expect(onPass(messages.queueStatusPaused), findsOneWidget);
    expect(onPass(messages.ticketEstimatePaused), findsOneWidget);
    await _tapInPanel(tester, messages.staffActionResume);
    expect(onPass(messages.queueStatusOpen), findsOneWidget);

    await _tapInPanel(tester, messages.staffActionCallNext);
    expect(onPass(messages.ticketStatusCalled), findsOneWidget);
    expect(onPass(messages.ticketCallInstruction), findsOneWidget);

    await _tapInPanel(tester, messages.devSkip);
    expect(find.byKey(const Key('missed_ticket')), findsOneWidget);
    expect(onPass(messages.ticketStatusMissed), findsOneWidget);
    expect(onPass(messages.ticketCallInstruction), findsNothing);

    await _tapInPanel(tester, messages.staffActionCallNext);
    expect(_inPanel(messages.errorQueueEmpty), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Queue actions update the desk and stay locked offline', (
    tester,
  ) async {
    final messages = lookupAppLocalizations(const Locale('en'));
    await _pumpWithPanel(tester, messages);
    await _joinAsCustomer(tester, messages);
    await _tapInPanel(tester, messages.devRoleStaff);
    final desk = find.byKey(const Key('staff_desk_list'));
    Finder onDesk(String text) =>
        find.descendant(of: desk, matching: find.text(text));
    expect(onDesk(messages.staffWaitingHeading('1')), findsOneWidget);

    await _tapInPanel(tester, messages.devOffline);
    await _tapInPanel(tester, messages.staffActionCallNext);
    await _tapInPanel(tester, messages.staffActionPause);
    await _tapInPanel(tester, messages.devOffline);
    // Nothing tapped while offline runs after the reconnect.
    expect(onDesk(messages.staffWaitingHeading('1')), findsOneWidget);
    expect(onDesk(messages.queueStatusOpen), findsOneWidget);

    await _tapInPanel(tester, messages.staffActionCallNext);
    expect(find.byKey(const Key('staff_active_ticket')), findsOneWidget);
    final deskScrollable = find.descendant(
      of: desk,
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      onDesk(messages.staffWaitingHeading('0')),
      150,
      scrollable: deskScrollable,
    );
    await tester.pumpAndSettle();
    expect(onDesk(messages.staffWaitingHeading('0')), findsOneWidget);
    await _tapInPanel(tester, messages.devSkip);
    // Jump to the top directly because the dev panel overlay covers the center
    // of staff_desk_list once the pinned left-desk banner shrinks it.
    tester.state<ScrollableState>(deskScrollable).position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('staff_no_active')), findsOneWidget);
    await _tapInPanel(tester, messages.staffActionPause);
    tester.state<ScrollableState>(deskScrollable).position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(onDesk(messages.queueStatusPaused), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Queue actions follow the Queue the Customer joined', (
    tester,
  ) async {
    final messages = lookupAppLocalizations(const Locale('en'));
    await _pumpWithPanel(tester, messages);
    expect(_inPanel('Certificates Window'), findsOneWidget);
    await _joinAsCustomer(tester, messages, code: FakeBackend.englishOnlyCode);
    expect(_inPanel('Customer Service Desk'), findsOneWidget);

    await _tapInPanel(tester, messages.staffActionCallNext);
    await _tapInPanel(tester, messages.devSkip);
    // The Queue stays current after its Ticket leaves.
    expect(_inPanel('Customer Service Desk'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A paused Queue can be resumed after the Customer leaves it', (
    tester,
  ) async {
    final messages = lookupAppLocalizations(const Locale('en'));
    await _pumpWithPanel(tester, messages);
    await _joinAsCustomer(tester, messages, code: FakeBackend.englishOnlyCode);
    await _tapInPanel(tester, messages.staffActionPause);
    await tester.tap(find.bySemanticsLabel(messages.devScenariosClose));
    await tester.pumpAndSettle();

    final leave = find.text(messages.ticketLeave);
    await tester.ensureVisible(leave);
    await tester.pumpAndSettle();
    await tester.tap(leave);
    await tester.pumpAndSettle();
    await tester.tap(leave.last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('leave_receipt')), findsOneWidget);
    expect(leave, findsNothing);

    await tester.tap(find.bySemanticsLabel(messages.devScenariosOpen));
    await tester.pumpAndSettle();
    expect(_inPanel('Customer Service Desk'), findsOneWidget);
    await _tapInPanel(tester, messages.staffActionResume);
    expect(_inPanel(messages.staffActionPause), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('A refused command stops being reported after a role switch', (
    tester,
  ) async {
    final messages = lookupAppLocalizations(const Locale('en'));
    await _pumpWithPanel(tester, messages);
    await _tapInPanel(tester, messages.staffActionCallNext);
    expect(_inPanel(messages.errorQueueEmpty), findsOneWidget);

    await _tapInPanel(tester, messages.devRoleStaff);
    expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
    expect(_inPanel(messages.errorQueueEmpty), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final language in ['en', 'ar']) {
    testWidgets(
      'Auto-close and daily reset controls drive the fakes and lock offline ($language)',
      (tester) async {
        final messages = lookupAppLocalizations(Locale(language));
        await _pumpWithPanel(tester, messages);
        await _joinAsCustomer(tester, messages);

        // No Serving Ticket yet: auto-close reports invalid state.
        await _tapInPanel(tester, messages.devAutoClose);
        expect(_inPanel(messages.errorInvalidTicketState), findsOneWidget);

        // Call and start serving, then auto-close through the panel.
        await _tapInPanel(tester, messages.devRoleStaff);
        await _tapInPanel(tester, messages.staffActionCallNext);
        await tester.tap(find.bySemanticsLabel(messages.devScenariosClose));
        await tester.pumpAndSettle();
        await tapVisible(tester, find.text(messages.staffActionStartServing));
        await tester.tap(find.bySemanticsLabel(messages.devScenariosOpen));
        await tester.pumpAndSettle();

        await _tapInPanel(tester, messages.devOffline);
        await _tapInPanel(tester, messages.devAutoClose);
        await _tapInPanel(tester, messages.devDailyReset);
        await _tapInPanel(tester, messages.devOffline);
        expect(find.byKey(const Key('staff_active_ticket')), findsOneWidget);

        await _tapInPanel(tester, messages.devAutoClose);
        expect(find.byKey(const Key('staff_no_active')), findsOneWidget);
        expect(find.text(messages.queueStatusOpen), findsOneWidget);

        await _tapInPanel(tester, messages.devDailyReset);
        expect(find.text(messages.queueStatusClosed), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'Panel follows the Staff desk Queue switcher and leaves other Queues alone',
    (tester) async {
      final messages = lookupAppLocalizations(const Locale('en'));
      await _pumpWithPanel(tester, messages);
      await _tapInPanel(tester, messages.devRoleStaff);
      await tester.tap(find.bySemanticsLabel(messages.devScenariosClose));
      await tester.pumpAndSettle();

      // Put a Serving Ticket on Certificates Window first.
      await tapVisible(tester, find.byKey(const Key('staff_action_walkin')));
      await tapVisible(tester, find.byKey(const Key('staff_walkin_submit')));
      await tapVisible(tester, find.byKey(const Key('staff_walkin_done')));
      await tapVisible(tester, find.text(messages.staffActionCallNext));
      await tapVisible(tester, find.text(messages.staffActionStartServing));
      expect(find.byKey(const Key('staff_active_ticket')), findsOneWidget);

      // Switch the desk to Transcripts Window and start serving there too.
      await tapVisible(tester, find.text('Certificates Window'));
      await tapVisible(tester, find.text('Transcripts Window'));
      expect(find.byKey(const Key('staff_no_active')), findsOneWidget);
      await tapVisible(tester, find.byKey(const Key('staff_action_walkin')));
      await tapVisible(tester, find.byKey(const Key('staff_walkin_submit')));
      await tapVisible(tester, find.byKey(const Key('staff_walkin_done')));
      await tapVisible(tester, find.text(messages.staffActionCallNext));
      await tapVisible(tester, find.text(messages.staffActionStartServing));
      expect(find.byKey(const Key('staff_active_ticket')), findsOneWidget);

      // Open the panel: it targets Transcripts Window, not Certificates Window.
      await tester.tap(find.bySemanticsLabel(messages.devScenariosOpen));
      await tester.pumpAndSettle();
      expect(_inPanel('Transcripts Window'), findsOneWidget);
      await _tapInPanel(tester, messages.devAutoClose);
      expect(find.byKey(const Key('staff_no_active')), findsOneWidget);

      // Switch back to Certificates Window and verify its visit is still Serving.
      await tester.tap(find.bySemanticsLabel(messages.devScenariosClose));
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Transcripts Window'));
      await tapVisible(tester, find.text('Certificates Window'));
      expect(find.byKey(const Key('staff_active_ticket')), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Selected Queue resets when Staff signs out or changes account', (
    tester,
  ) async {
    final messages = lookupAppLocalizations(const Locale('en'));
    await _pumpWithPanel(tester, messages);
    await _tapInPanel(tester, messages.devRoleStaff);
    await tester.tap(find.bySemanticsLabel(messages.devScenariosClose));
    await tester.pumpAndSettle();

    // Switch Staff A to Transcripts Window.
    await tapVisible(tester, find.text('Certificates Window'));
    await tapVisible(tester, find.text('Transcripts Window'));
    expect(find.text('Transcripts Window'), findsOneWidget);

    // Sign out, then sign in as another Staff member with the same Queues.
    await tester.tap(find.bySemanticsLabel(messages.devScenariosOpen));
    await tester.pumpAndSettle();
    await _tapInPanel(tester, messages.devRoleSignedOut);
    await _tapInPanel(tester, messages.devRoleStaff);
    expect(_inPanel('Certificates Window'), findsOneWidget);

    // Verify a direct switch to a different Staff uid also resets selection.
    await tester.tap(find.bySemanticsLabel(messages.devScenariosClose));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Certificates Window'));
    await tapVisible(tester, find.text('Transcripts Window'));
    final auth = ProviderScope.containerOf(
      tester.element(find.byKey(const Key('dawr_staff_shell'))),
    ).read(authRepositoryProvider) as FakeAuthRepository;
    final now = DateTime.utc(2026, 12, 20, 12);
    auth.setActiveSession(
      user: AuthUser(
        uid: 'other_staff',
        email: 'other_staff@example.com',
        emailVerified: true,
        lastAuthAt: now,
      ),
      profile: UserAccount(
        uid: 'other_staff',
        role: AccountRole.serviceProvider,
        displayName: 'Other staff',
        language: 'en',
        orgId: FakeBackend.primaryOrgId,
        memberRole: MemberRole.staff,
        assignedQueueIds: const [
          FakeBackend.primaryQueueId,
          FakeBackend.secondaryQueueId,
        ],
        hasFcmToken: false,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Certificates Window'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

final class _NonFakeStartupConfigRepository implements StartupConfigRepository {
  @override
  Future<StartupConfig> fetchStartupConfig() async => StartupConfig.defaults;
}

final class _DeviceNetwork implements ConnectivitySource {
  final _changes = StreamController<bool>.broadcast();

  set online(bool value) => _changes.add(value);

  @override
  Stream<bool> watchOnline() async* {
    yield true;
    yield* _changes.stream;
  }
}

/// Whether the app's own button (not the panel's) accepts a tap.
bool _enabled(WidgetTester tester, String label) => tester
    .widgetList<ButtonStyleButton>(
      find.ancestor(
        of: find.text(label),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    )
    .single
    .enabled;

const _isolatedGoogle = '\u2066Google\u2069';

String _textIn(WidgetTester tester, String label) =>
    tester.widget<TextField>(findField(label)).controller!.text;

/// Opens the panel over Sign in, on a window tall enough that the app's Google
/// button stays above it.
Future<void> _openSignInWithPanel(
  WidgetTester tester,
  AppLocalizations messages,
) async {
  await _pumpWithPanel(tester, messages, viewport: const Size(390, 1800));
  await tester.tap(find.bySemanticsLabel(messages.devScenariosClose));
  await tester.pumpAndSettle();
  await scrollAndTap(tester, find.text(messages.signInAction));
  await tester.tap(find.bySemanticsLabel(messages.devScenariosOpen));
  await tester.pumpAndSettle();
}

final _panel = find.byKey(const Key('dev_scenario_panel'));

/// Pumps the app as debug builds compose it and opens the panel.
Future<void> _pumpWithPanel(
  WidgetTester tester,
  AppLocalizations messages, {
  _DeviceNetwork? device,
  Brightness brightness = Brightness.light,
  double textScale = 1,
  Size viewport = const Size(390, 884),
}) async {
  final connectivity = FakeConnectivity(device ?? _DeviceNetwork());
  addTearDown(connectivity.close);
  await pumpDawrApp(
    tester,
    app: const DawrApp(debugTools: DevScenarioPanel.new),
    connectivity: connectivity,
    locales: [Locale(messages.localeName)],
    brightness: brightness,
    textScale: textScale,
    viewport: viewport,
  );
  await tester.tap(find.bySemanticsLabel(messages.devScenariosOpen));
  await tester.pumpAndSettle();
  expect(_panel, findsOneWidget);
}

Finder _inPanel(String text) =>
    find.descendant(of: _panel, matching: find.text(text));

/// Signs in as the demo Customer and joins through the app's own form.
Future<void> _joinAsCustomer(
  WidgetTester tester,
  AppLocalizations messages, {
  String code = FakeBackend.primaryCode,
}) async {
  await _tapInPanel(tester, messages.devRoleCustomer);
  await tester.tap(find.bySemanticsLabel(messages.devScenariosClose));
  await tester.pumpAndSettle();
  await tapVisible(tester, find.text(messages.enterCodeAction));
  await tester.enterText(find.byType(TextField), code);
  await tapVisible(tester, find.text(messages.joinPreviewAction));
  await tapVisible(tester, find.text(messages.ticketJoin));
  expect(find.byType(PaperPass), findsOneWidget);
  await tester.tap(find.bySemanticsLabel(messages.devScenariosOpen));
  await tester.pumpAndSettle();
}

Future<void> _tapInPanel(WidgetTester tester, String label) async {
  final control = _inPanel(label);
  await tester.ensureVisible(control);
  await tester.pumpAndSettle();
  await tester.tap(control);
  await tester.pumpAndSettle();
}
