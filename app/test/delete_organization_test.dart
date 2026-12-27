import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/data/fake_organization_repository.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/features/queue_ops/data/fake_queue_ops_repository.dart';
import 'package:dawr/features/queue_ops/queue_ops.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/account_entry_harness.dart' show closeApp;
import 'support/app_harness.dart';
import 'support/flaky_auth_repository.dart' show SwitchableConnectivity;
import 'support/flaky_organization_repository.dart';

final _en = lookupAppLocalizations(const Locale('en'));
final _ar = lookupAppLocalizations(const Locale('ar'));
final _baseNow = DateTime.utc(2026, 12, 27, 12);
const _password = 'CorrectPassword!1';
const _adminEmail = 'admin@example.com';

final class _MutableClock implements Clock {
  _MutableClock(this.time);

  DateTime time;

  @override
  DateTime now() => time;
}

CallerIdentity _adminCaller(DateTime now) => CallerIdentity(
  uid: FakeBackend.primaryAdminUid,
  role: CallerRole.serviceProvider,
  displayName: 'Tariq Admin',
  emailVerified: true,
  lastAuthAt: now,
);

/// Closes every non-archived Queue in the primary demo Organization.
void _closeAllPrimaryQueues(FakeBackend backend) {
  backend.runDailyReset();
}

final class _OrgDeleteWorld {
  _OrgDeleteWorld({
    required this.clock,
    required this.backend,
    required this.auth,
    required this.hooks,
    required this.connectivity,
  });

  final _MutableClock clock;
  final FakeBackend backend;
  final FakeAuthRepository auth;
  final FlakyOrganizationHooks hooks;
  final SwitchableConnectivity connectivity;

  static Future<_OrgDeleteWorld> create({
    bool closeQueues = true,
    Duration authAge = Duration.zero,
    bool withPendingInvite = true,
    bool withStaff = true,
  }) async {
    final clock = _MutableClock(_baseNow.subtract(authAge));
    final backend = FakeBackend(clock: clock);
    addTearDown(backend.close);
    final authRepo = FakeAuthRepository(clock: clock, backend: () => backend);
    addTearDown(authRepo.dispose);
    await authRepo.signUpWithEmail(email: _adminEmail, password: _password);
    authRepo.markEmailVerified(_adminEmail);
    await authRepo.refreshCurrentUser();
    await authRepo.registerUser(
      role: AccountRole.serviceProvider,
      displayName: 'Tariq Admin',
      language: 'en',
    );
    final uid = authRepo.currentUser!.uid;
    authRepo.updateMembership(
      uid,
      orgId: FakeBackend.primaryOrgId,
      memberRole: MemberRole.admin,
      assignedQueueIds: const [],
    );
    // Register the signed-up Admin on the backend so direct caller helpers
    // match the session uid.
    backend.registerMembership(
      uid: uid,
      displayName: 'Tariq Admin',
      orgId: FakeBackend.primaryOrgId,
      isAdmin: true,
    );
    clock.time = _baseNow;
    final admin = CallerIdentity(
      uid: uid,
      role: CallerRole.serviceProvider,
      displayName: 'Tariq Admin',
      emailVerified: true,
      lastAuthAt: clock.now(),
    );
    if (!withStaff) {
      backend.removeStaffMember(
        admin,
        orgId: FakeBackend.primaryOrgId,
        staffUid: FakeBackend.demoStaffUid,
      );
    }
    if (!withPendingInvite) {
      final team = await backend
          .watchOrganizationTeam(admin, FakeBackend.primaryOrgId)
          .first;
      for (final invite in team.pendingInvites) {
        backend.revokeStaffInvite(
          admin,
          orgId: FakeBackend.primaryOrgId,
          inviteId: invite.inviteId,
        );
      }
    }
    if (closeQueues) {
      _closeAllPrimaryQueues(backend);
    }
    return _OrgDeleteWorld(
      clock: clock,
      backend: backend,
      auth: authRepo,
      hooks: FlakyOrganizationHooks(),
      connectivity: SwitchableConnectivity(),
    );
  }

  CallerIdentity caller() => CallerIdentity(
    uid: auth.currentUser!.uid,
    role: CallerRole.serviceProvider,
    displayName: 'Tariq Admin',
    emailVerified: true,
    lastAuthAt: clock.now(),
  );

  Future<void> pump(
    WidgetTester tester, {
    String language = 'en',
    String? initialLocation,
    QueueOpsRepository? Function(Ref ref)? queueOpsRepositoryFor,
  }) => pumpDawrApp(
    tester,
    clock: clock,
    backend: backend,
    authRepository: auth,
    connectivity: connectivity,
    locales: [Locale(language)],
    initialLocation: initialLocation,
    queueOpsRepositoryFor: queueOpsRepositoryFor,
    organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
      FakeOrganizationRepository(
        backend: ref.watch(fakeBackendProvider),
        caller: ref.watch(providerCallerProvider)!,
      ),
      hooks,
    ),
  );
}

Future<void> _openFromEditVenue(WidgetTester tester) async {
  final editBtn = find.byKey(const Key('admin_overview_edit_venue'));
  await tester.ensureVisible(editBtn);
  await tester.pumpAndSettle();
  await tester.tap(editBtn);
  await tester.pumpAndSettle();
  final deleteBtn = find.byKey(const Key('edit_org_delete_venue'));
  await tester.ensureVisible(deleteBtn);
  await tester.pumpAndSettle();
  await tester.tap(deleteBtn);
  await tester.pumpAndSettle();
}

Future<void> _typePhrase(WidgetTester tester, String value) async {
  final field = find.descendant(
    of: find.byKey(const Key('delete_org_confirm_field')),
    matching: find.byType(TextField),
  );
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
  await tester.pumpAndSettle();
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final target = find.byKey(Key(key));
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

bool _isKeyButtonEnabled(WidgetTester tester, String key) {
  final finder = find.descendant(
    of: find.byKey(Key(key)),
    matching: find.byWidgetPredicate(
      (w) => w is FilledButton || w is OutlinedButton || w is TextButton,
    ),
  );
  final widget = finder.evaluate().isEmpty
      ? tester.widget(find.byKey(Key(key)))
      : tester.widget(finder.first);
  return switch (widget) {
    ButtonStyleButton(:final onPressed) => onPressed != null,
    _ => false,
  };
}

void main() {
  group('Entry points', () {
    testWidgets('opens from Edit venue', (tester) async {
      final world = await _OrgDeleteWorld.create();
      addTearDown(world.connectivity.close);
      await world.pump(tester);
      await _openFromEditVenue(tester);

      expect(
        find.byKey(const Key('delete_organization_screen')),
        findsOneWidget,
      );
      expect(
        find.text(_en.deleteOrgHeading('Engineering Student Affairs Office')),
        findsOneWidget,
      );
      await closeApp(tester);
    });

    testWidgets('opens from blocked Account Deletion screen', (tester) async {
      final world = await _OrgDeleteWorld.create();
      addTearDown(world.connectivity.close);
      await world.pump(tester);

      await tester.tap(find.text(_en.settingsTitle));
      await tester.pumpAndSettle();
      final deleteAccountBtn = find.text(_en.deleteAccountAction);
      await tester.ensureVisible(deleteAccountBtn);
      await tester.pumpAndSettle();
      await tester.tap(deleteAccountBtn);
      await tester.pumpAndSettle();

      expect(
        find.text(
          _en.deleteAccountOwnerTitle('Engineering Student Affairs Office'),
        ),
        findsOneWidget,
      );
      await _tapKey(tester, 'delete_account_owner_delete_org');
      expect(
        find.byKey(const Key('delete_organization_screen')),
        findsOneWidget,
      );
      await closeApp(tester);
    });
  });

  group('Non-closed and reopened Queues', () {
    testWidgets('lists open Queues with desk links and navigates to desk', (
      tester,
    ) async {
      final world = await _OrgDeleteWorld.create(closeQueues: false);
      addTearDown(world.connectivity.close);
      world.backend.setQueueStatus(
        FakeBackend.secondaryQueueId,
        QueueStatus.paused,
      );
      await world.pump(tester);
      await _openFromEditVenue(tester);

      expect(find.text(_en.deleteOrgNotClosedTitle), findsOneWidget);
      expect(
        find.byKey(
          const Key('delete_org_open_queue_${FakeBackend.primaryQueueId}'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(
          const Key('delete_org_open_queue_${FakeBackend.secondaryQueueId}'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('delete_org_confirm_field')), findsNothing);

      await _tapKey(
        tester,
        'delete_org_open_desk_${FakeBackend.primaryQueueId}',
      );
      expect(find.byKey(const Key('admin_queue_desk_screen')), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets(
      'reopening a Queue while confirming clears DELETE and names it',
      (tester) async {
        final world = await _OrgDeleteWorld.create();
        addTearDown(world.connectivity.close);
        await world.pump(tester);
        await _openFromEditVenue(tester);
        await _typePhrase(tester, 'DELETE');

        world.backend.setQueueStatus(
          FakeBackend.primaryQueueId,
          QueueStatus.open,
        );
        await tester.pumpAndSettle();

        expect(find.text(_en.deleteOrgNotClosedTitle), findsOneWidget);
        expect(
          find.text(_en.deleteOrgReopenedBody('Certificates Window')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('delete_org_confirm_field')), findsNothing);

        // Closing again requires typing DELETE from scratch.
        world.backend.runDailyReset();
        await tester.pumpAndSettle();
        final field = tester.widget<TextField>(
          find.descendant(
            of: find.byKey(const Key('delete_org_confirm_field')),
            matching: find.byType(TextField),
          ),
        );
        expect(field.controller!.text, isEmpty);
        await closeApp(tester);
      },
    );

    testWidgets('queues_not_closed on submit returns to list and names Queue', (
      tester,
    ) async {
      final world = await _OrgDeleteWorld.create();
      addTearDown(world.connectivity.close);
      world.hooks.onDeleteOrganization =
          ({required orgId, required confirmPhrase}) async {
            world.backend.setQueueStatus(
              FakeBackend.secondaryQueueId,
              QueueStatus.open,
            );
            throw const ApiFailure(errorCode: 'queues_not_closed');
          };
      await world.pump(tester);
      await _openFromEditVenue(tester);
      await _typePhrase(tester, 'DELETE');
      await _tapKey(tester, 'delete_org_confirm');

      expect(world.hooks.deleteCalls, hasLength(1));
      expect(find.text(_en.deleteOrgNotClosedTitle), findsOneWidget);
      expect(
        find.text(_en.deleteOrgReopenedBody('Transcripts Window')),
        findsOneWidget,
      );
      expect(
        find.byKey(
          const Key('delete_org_open_desk_${FakeBackend.secondaryQueueId}'),
        ),
        findsOneWidget,
      );
      await closeApp(tester);
    });

    testWidgets(
      'queues_not_closed with lagging stream stays blocked without blind retry',
      (tester) async {
        final world = await _OrgDeleteWorld.create();
        addTearDown(world.connectivity.close);
        world.hooks.onDeleteOrganization = ({
          required orgId,
          required confirmPhrase,
        }) async => throw const ApiFailure(errorCode: 'queues_not_closed');
        await world.pump(tester);
        await _openFromEditVenue(tester);
        await _typePhrase(tester, 'DELETE');
        await _tapKey(tester, 'delete_org_confirm');

        expect(world.hooks.deleteCalls, hasLength(1));
        expect(find.text(_en.deleteOrgNotClosedTitle), findsOneWidget);
        expect(find.text(_en.deleteOrgNotClosedServerBody), findsOneWidget);
        expect(
          find.byKey(const Key('delete_org_refresh_queues')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('delete_org_confirm')), findsNothing);
        // Gate the next watchOrganizationAndQueues refresh so we verify the
        // blocked view stays visible while reloading (AIR-151-002).
        final refreshGate = Completer<void>();
        world.hooks.onWatchOrganizationAndQueues = (orgId, inc, next) =>
            Stream.fromFuture(refreshGate.future).asyncExpand((_) => next());
        await _tapKey(tester, 'delete_org_refresh_queues');
        await tester.pump();
        expect(find.text(_en.deleteOrgNotClosedTitle), findsOneWidget);
        expect(find.byKey(const Key('delete_org_confirm_field')), findsNothing);

        world.hooks.onWatchOrganizationAndQueues = null;
        refreshGate.complete();
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('delete_org_confirm_field')),
          findsOneWidget,
        );
        await closeApp(tester);
      },
    );

    testWidgets(
      'failed Team read shows retry message while online and recovers on Retry (AIR-151-001)',
      (tester) async {
        final world = await _OrgDeleteWorld.create();
        addTearDown(world.connectivity.close);
        world.hooks.failNextTeamStream = true;
        await world.pump(tester);
        await _openFromEditVenue(tester);

        expect(
          find.byKey(const Key('delete_org_read_failed_notice')),
          findsOneWidget,
        );
        expect(find.text(_en.deleteOrgReadFailed), findsOneWidget);
        expect(find.byKey(const Key('delete_org_retry_read')), findsOneWidget);
        await _typePhrase(tester, 'DELETE');
        expect(_isKeyButtonEnabled(tester, 'delete_org_confirm'), isFalse);

        await _tapKey(tester, 'delete_org_retry_read');
        expect(
          find.byKey(const Key('delete_org_read_failed_notice')),
          findsNothing,
        );
        expect(_isKeyButtonEnabled(tester, 'delete_org_confirm'), isTrue);
        await closeApp(tester);
      },
    );

    testWidgets('draining Queue blocks deletion with a link to its desk', (
      tester,
    ) async {
      final world = await _OrgDeleteWorld.create(closeQueues: false);
      addTearDown(world.connectivity.close);
      // Add a waiting Ticket so draining stays Draining instead of auto-closing.
      world.backend.joinQueue(
        'cust_draining',
        'Salma',
        FakeBackend.primaryCode,
      );
      world.backend.setQueueStatus(
        FakeBackend.primaryQueueId,
        QueueStatus.draining,
      );
      world.backend.setQueueStatus(
        FakeBackend.secondaryQueueId,
        QueueStatus.closed,
      );
      await world.pump(tester);
      await _openFromEditVenue(tester);

      expect(find.text(_en.deleteOrgNotClosedTitle), findsOneWidget);
      expect(
        find.byKey(
          const Key('delete_org_open_queue_${FakeBackend.primaryQueueId}'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(
          const Key('delete_org_open_queue_${FakeBackend.secondaryQueueId}'),
        ),
        findsNothing,
      );
      expect(find.byKey(const Key('delete_org_confirm_field')), findsNothing);
      await closeApp(tester);
    });
  });

  group('Recent sign-in reuse (SC-03)', () {
    testWidgets('reuses DeletionSignInView when auth is older than 300s', (
      tester,
    ) async {
      final world = await _OrgDeleteWorld.create(
        authAge: const Duration(seconds: 301),
      );
      addTearDown(world.connectivity.close);
      await world.pump(tester);
      await _openFromEditVenue(tester);

      expect(find.byType(DeletionSignInView), findsOneWidget);
      expect(find.text(_en.deleteOrgSignInTitle), findsOneWidget);
      expect(find.byKey(const Key('delete_org_confirm_field')), findsNothing);

      final pwField = find.byType(TextField).first;
      await tester.enterText(pwField, _password);
      await tester.tap(find.text(_en.deleteAccountSignInAction));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('delete_org_confirm_field')), findsOneWidget);
      expect(world.auth.currentUser?.lastAuthAt, _baseNow);
      await closeApp(tester);
    });

    testWidgets('reauth_required asks for sign-in again and clears DELETE', (
      tester,
    ) async {
      final world = await _OrgDeleteWorld.create();
      addTearDown(world.connectivity.close);
      var firstCall = true;
      world.hooks.onDeleteOrganization =
          ({required orgId, required confirmPhrase}) async {
            if (firstCall) {
              firstCall = false;
              throw const ApiFailure(errorCode: 'reauth_required');
            }
            return world.backend.deleteOrganization(
              world.caller(),
              orgId: orgId,
              confirmPhrase: confirmPhrase,
            );
          };
      await world.pump(tester);
      await _openFromEditVenue(tester);
      await _typePhrase(tester, 'DELETE');
      await _tapKey(tester, 'delete_org_confirm');

      expect(find.byType(DeletionSignInView), findsOneWidget);
      expect(world.hooks.deleteCalls, hasLength(1));

      await tester.enterText(find.byType(TextField).first, _password);
      await tester.tap(find.text(_en.deleteAccountSignInAction));
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const Key('delete_org_confirm_field')),
          matching: find.byType(TextField),
        ),
      );
      expect(field.controller!.text, isEmpty);
      expect(_isKeyButtonEnabled(tester, 'delete_org_confirm'), isFalse);
      await closeApp(tester);
    });

    testWidgets('sign-in expiring on screen clears DELETE and asks again', (
      tester,
    ) async {
      final world = await _OrgDeleteWorld.create();
      addTearDown(world.connectivity.close);
      await world.pump(tester);
      await _openFromEditVenue(tester);
      await _typePhrase(tester, 'DELETE');

      world.clock.time = _baseNow.add(const Duration(seconds: 300));
      await tester.pump(const Duration(seconds: 300));
      expect(find.byKey(const Key('delete_org_confirm_field')), findsOneWidget);

      world.clock.time = _baseNow.add(const Duration(seconds: 301));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byType(DeletionSignInView), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, _password);
      await tester.tap(find.text(_en.deleteAccountSignInAction));
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const Key('delete_org_confirm_field')),
          matching: find.byType(TextField),
        ),
      );
      expect(field.controller!.text, isEmpty);
      await closeApp(tester);
    });
  });

  group('Confirmation, pending lock, receipt and follow-up', () {
    testWidgets(
      'shows consequences, requires exact DELETE, and stays LTR in AR',
      (tester) async {
        final world = await _OrgDeleteWorld.create();
        addTearDown(world.connectivity.close);
        await world.pump(tester, language: 'ar');
        await _openFromEditVenue(tester);

        expect(
          find.text(_ar.deleteOrgConsequenceQueues(2, '٢')),
          findsOneWidget,
        );
        expect(
          find.text(_ar.deleteOrgConsequenceStaff(1, '١')),
          findsOneWidget,
        );
        expect(
          find.text(_ar.deleteOrgConsequenceInvites(1, '١')),
          findsOneWidget,
        );
        expect(find.text(_ar.deleteOrgConsequenceCodes), findsOneWidget);
        expect(find.text(_ar.deleteOrgConsequenceAccount), findsOneWidget);

        final textField = tester.widget<TextField>(
          find.descendant(
            of: find.byKey(const Key('delete_org_confirm_field')),
            matching: find.byType(TextField),
          ),
        );
        expect(textField.textDirection, TextDirection.ltr);

        for (final wrong in [
          'delete',
          'Delete',
          ' DELETE',
          'DELETE ',
          'DELET',
        ]) {
          await _typePhrase(tester, wrong);
          expect(_isKeyButtonEnabled(tester, 'delete_org_confirm'), isFalse);
        }

        await _typePhrase(tester, 'DELETE');
        expect(_isKeyButtonEnabled(tester, 'delete_org_confirm'), isTrue);
        await closeApp(tester);
      },
    );

    testWidgets('disables submission offline and never replays on reconnect', (
      tester,
    ) async {
      final world = await _OrgDeleteWorld.create();
      addTearDown(world.connectivity.close);
      await world.pump(tester);
      await _openFromEditVenue(tester);
      await _typePhrase(tester, 'DELETE');

      world.connectivity.online = false;
      await tester.pumpAndSettle();
      expect(_isKeyButtonEnabled(tester, 'delete_org_confirm'), isFalse);
      expect(find.byKey(const Key('delete_org_offline_note')), findsOneWidget);

      world.connectivity.online = true;
      await tester.pumpAndSettle();
      expect(world.hooks.deleteCalls, isEmpty);
      expect(_isKeyButtonEnabled(tester, 'delete_org_confirm'), isTrue);
      await closeApp(tester);
    });

    testWidgets(
      'locks navigation while pending, shows API-06 receipt, and allows account deletion',
      (tester) async {
        final world = await _OrgDeleteWorld.create();
        addTearDown(world.connectivity.close);
        final gate = Completer<DeleteOrganizationResult>();
        world.hooks.onDeleteOrganization = ({
          required orgId,
          required confirmPhrase,
        }) => gate.future;
        await world.pump(tester);
        await _openFromEditVenue(tester);
        await _typePhrase(tester, 'DELETE');
        await _tapKey(tester, 'delete_org_confirm');

        // Locked while pending: system Back cannot pop and no cancel button.
        expect(find.text(_en.deleteOrgPending), findsOneWidget);
        expect(find.text(_en.cancelAction), findsNothing);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('delete_organization_screen')),
          findsOneWidget,
        );

        // Complete server deletion and verify receipt survives session change.
        final result = world.backend.deleteOrganization(
          world.caller(),
          orgId: FakeBackend.primaryOrgId,
          confirmPhrase: 'DELETE',
        );
        gate.complete(result);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('dawr_organization_deleted')),
          findsOneWidget,
        );
        expect(
          find.text(_en.orgDeletedStaffCount(result.removedStaffCount, '1')),
          findsOneWidget,
        );
        expect(
          find.text(_en.orgDeletedQueueCount(result.archivedQueueCount, '2')),
          findsOneWidget,
        );

        // From receipt, Admin can delete their personal account cleanly.
        await _tapKey(tester, 'org_deleted_delete_account');
        expect(find.byKey(const Key('dawr_delete_account')), findsOneWidget);
        expect(find.text(_en.deleteAccountOwnerBody), findsNothing);
        await tester.enterText(find.byType(TextField).first, 'DELETE');
        await tester.pumpAndSettle();
        await tester.tap(find.text(_en.deleteAccountConfirmAction));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('dawr_account_deleted')), findsOneWidget);
        await closeApp(tester);
      },
    );

    testWidgets(
      'unconfirmed outcome checks status without auto-retry (deleted on server)',
      (tester) async {
        final world = await _OrgDeleteWorld.create();
        addTearDown(world.connectivity.close);
        world.hooks.onDeleteOrganization =
            ({required orgId, required confirmPhrase}) async {
              world.backend.deleteOrganization(
                world.caller(),
                orgId: orgId,
                confirmPhrase: confirmPhrase,
              );
              throw const ApiFailure(errorCode: 'service_unavailable');
            };
        await world.pump(tester);
        await _openFromEditVenue(tester);
        await _typePhrase(tester, 'DELETE');
        await _tapKey(tester, 'delete_org_confirm');

        expect(world.hooks.deleteCalls, hasLength(1));
        expect(find.text(_en.deleteOrgUnknownTitle), findsOneWidget);

        await _tapKey(tester, 'delete_org_check_status');
        expect(world.hooks.deleteCalls, hasLength(1));
        expect(
          find.byKey(const Key('dawr_organization_deleted')),
          findsOneWidget,
        );
        expect(find.text(_en.orgDeletedStaffUnknown), findsOneWidget);
        expect(find.text(_en.orgDeletedQueueUnknown), findsOneWidget);

        await _tapKey(tester, 'org_deleted_continue');
        expect(
          find.byKey(const Key('dawr_provider_onboarding')),
          findsOneWidget,
        );
        await closeApp(tester);
      },
    );

    testWidgets('unconfirmed outcome returns to form when Org still exists', (
      tester,
    ) async {
      final world = await _OrgDeleteWorld.create();
      addTearDown(world.connectivity.close);
      world.hooks.onDeleteOrganization = ({
        required orgId,
        required confirmPhrase,
      }) async => throw const ApiFailure(errorCode: 'service_unavailable');
      await world.pump(tester);
      await _openFromEditVenue(tester);
      await _typePhrase(tester, 'DELETE');
      await _tapKey(tester, 'delete_org_confirm');

      expect(find.text(_en.deleteOrgUnknownTitle), findsOneWidget);
      world.connectivity.online = false;
      await tester.pumpAndSettle();
      expect(_isKeyButtonEnabled(tester, 'delete_org_check_status'), isFalse);
      expect(find.text(_en.deleteOrgCheckOffline), findsOneWidget);

      world.connectivity.online = true;
      await tester.pumpAndSettle();
      await _tapKey(tester, 'delete_org_check_status');

      expect(world.hooks.deleteCalls, hasLength(1));
      expect(find.text(_en.deleteOrgStillExists), findsOneWidget);
      expect(find.byKey(const Key('delete_org_confirm_field')), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets(
      'failed Queue projection refresh after queues_not_closed keeps blocked view (AIR-151-002)',
      (tester) async {
        final world = await _OrgDeleteWorld.create();
        addTearDown(world.connectivity.close);
        var failNextProjection = false;
        world.hooks.onDeleteOrganization = ({
          required orgId,
          required confirmPhrase,
        }) async => throw const ApiFailure(errorCode: 'queues_not_closed');
        await world.pump(
          tester,
          queueOpsRepositoryFor: (ref) => _FlakyProjectionQueueOpsRepo(
            FakeQueueOpsRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            shouldFail: () {
              if (!failNextProjection) return false;
              failNextProjection = false;
              return true;
            },
          ),
        );
        await _openFromEditVenue(tester);
        await _typePhrase(tester, 'DELETE');
        await _tapKey(tester, 'delete_org_confirm');

        expect(find.text(_en.deleteOrgNotClosedTitle), findsOneWidget);
        expect(
          find.byKey(const Key('delete_org_refresh_queues')),
          findsOneWidget,
        );

        failNextProjection = true;
        await _tapKey(tester, 'delete_org_refresh_queues');
        expect(find.text(_en.deleteOrgNotClosedTitle), findsOneWidget);
        expect(find.byKey(const Key('delete_org_confirm_field')), findsNothing);

        // Once the projection read succeeds, the confirmation form returns.
        await _tapKey(tester, 'delete_org_refresh_queues');
        expect(
          find.byKey(const Key('delete_org_confirm_field')),
          findsOneWidget,
        );
        await closeApp(tester);
      },
    );

    testWidgets(
      'unconfirmed deletion offers Sign out after failed status check (AIR-151-004)',
      (tester) async {
        final clock = _MutableClock(_baseNow);
        final backend = FakeBackend(clock: clock);
        addTearDown(backend.close);
        _closeAllPrimaryQueues(backend);
        final innerAuth = FakeAuthRepository(
          clock: clock,
          backend: () => backend,
        );
        addTearDown(innerAuth.dispose);
        await innerAuth.signUpWithEmail(
          email: _adminEmail,
          password: _password,
        );
        innerAuth.markEmailVerified(_adminEmail);
        await innerAuth.refreshCurrentUser();
        await innerAuth.registerUser(
          role: AccountRole.serviceProvider,
          displayName: 'Tariq Admin',
          language: 'en',
        );
        final uid = innerAuth.currentUser!.uid;
        innerAuth.updateMembership(
          uid,
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.admin,
          assignedQueueIds: const [],
        );
        backend.registerMembership(
          uid: uid,
          displayName: 'Tariq Admin',
          orgId: FakeBackend.primaryOrgId,
          isAdmin: true,
        );
        var returnNullProfile = false;
        final auth = _NullProfileAuthRepository(
          innerAuth,
          shouldReturnNull: () => returnNullProfile,
        );
        final hooks = FlakyOrganizationHooks()
          ..onDeleteOrganization = ({
            required orgId,
            required confirmPhrase,
          }) async => throw const ApiFailure(errorCode: 'service_unavailable');
        final connectivity = SwitchableConnectivity();
        addTearDown(connectivity.close);

        await pumpDawrApp(
          tester,
          clock: clock,
          backend: backend,
          authRepository: auth,
          connectivity: connectivity,
          organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
            FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            hooks,
          ),
        );
        await _openFromEditVenue(tester);
        await _typePhrase(tester, 'DELETE');
        await _tapKey(tester, 'delete_org_confirm');

        expect(find.text(_en.deleteOrgUnknownTitle), findsOneWidget);
        returnNullProfile = true;
        await _tapKey(tester, 'delete_org_check_status');

        expect(find.text(_en.deleteOrgCheckFailed), findsOneWidget);
        expect(find.text(_en.signOutAction), findsOneWidget);
        await tester.ensureVisible(find.text(_en.signOutAction));
        await tester.pumpAndSettle();
        await tester.tap(find.text(_en.signOutAction));
        await tester.pumpAndSettle();

        expect(hooks.deleteCalls, hasLength(1));
        expect(find.byKey(const Key('dawr_welcome_screen')), findsOneWidget);
        await closeApp(tester);
      },
    );
  });

  group('Removed Staff and route isolation', () {
    testWidgets(
      'Staff loses access at once when Organization is deleted and sees banner',
      (tester) async {
        final clock = _MutableClock(_baseNow);
        final backend = FakeBackend(clock: clock);
        addTearDown(backend.close);
        _closeAllPrimaryQueues(backend);
        final staffAuth = FakeAuthRepository(
          clock: clock,
          initialUser: AuthUser(
            uid: FakeBackend.demoStaffUid,
            email: '${FakeBackend.demoStaffUid}@example.com',
            emailVerified: true,
            lastAuthAt: _baseNow,
          ),
          initialProfile: UserAccount(
            uid: FakeBackend.demoStaffUid,
            role: AccountRole.serviceProvider,
            displayName: 'Youssef Staff',
            language: 'en',
            orgId: FakeBackend.primaryOrgId,
            memberRole: MemberRole.staff,
            assignedQueueIds: const [
              FakeBackend.primaryQueueId,
              FakeBackend.secondaryQueueId,
            ],
            hasFcmToken: false,
            createdAt: _baseNow,
            updatedAt: _baseNow,
          ),
        );
        addTearDown(staffAuth.dispose);
        await pumpDawrApp(
          tester,
          clock: clock,
          backend: backend,
          authRepository: staffAuth,
        );
        expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);

        // Open the queue switcher sheet to verify overlays close immediately.
        await tester.tap(find.byKey(const Key('staff_queue_switcher')));
        await tester.pumpAndSettle();

        backend.deleteOrganization(
          _adminCaller(_baseNow),
          orgId: FakeBackend.primaryOrgId,
          confirmPhrase: 'DELETE',
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('dawr_staff_shell')), findsNothing);
        expect(
          find.byKey(const Key('dawr_provider_onboarding')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('provider_access_ended_banner')),
          findsOneWidget,
        );
        expect(find.text(_en.providerAccessEndedTitle), findsOneWidget);
        await closeApp(tester);
      },
    );

    testWidgets(
      'direct link to receipt without deleting redirects to onboarding',
      (tester) async {
        final clock = _MutableClock(_baseNow);
        final backend = FakeBackend(clock: clock);
        addTearDown(backend.close);
        final auth = FakeAuthRepository(
          clock: clock,
          initialUser: AuthUser(
            uid: 'u_no_org',
            email: 'u@example.com',
            emailVerified: true,
            lastAuthAt: _baseNow,
          ),
          initialProfile: UserAccount(
            uid: 'u_no_org',
            role: AccountRole.serviceProvider,
            displayName: 'Free Provider',
            language: 'en',
            orgId: null,
            memberRole: null,
            assignedQueueIds: const [],
            hasFcmToken: false,
            createdAt: _baseNow,
            updatedAt: _baseNow,
          ),
        );
        addTearDown(auth.dispose);
        await pumpDawrApp(
          tester,
          clock: clock,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.providerOrgDeleted,
        );
        expect(
          find.byKey(const Key('dawr_provider_onboarding')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('dawr_organization_deleted')),
          findsNothing,
        );
        await closeApp(tester);
      },
    );

    testWidgets('Staff deep-linking to /admin/overview/delete lands on desk', (
      tester,
    ) async {
      final clock = _MutableClock(_baseNow);
      final backend = FakeBackend(clock: clock);
      addTearDown(backend.close);
      final staffAuth = FakeAuthRepository(
        clock: clock,
        initialUser: AuthUser(
          uid: FakeBackend.demoStaffUid,
          email: '${FakeBackend.demoStaffUid}@example.com',
          emailVerified: true,
          lastAuthAt: _baseNow,
        ),
        initialProfile: UserAccount(
          uid: FakeBackend.demoStaffUid,
          role: AccountRole.serviceProvider,
          displayName: 'Youssef Staff',
          language: 'en',
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.staff,
          assignedQueueIds: const [FakeBackend.primaryQueueId],
          hasFcmToken: false,
          createdAt: _baseNow,
          updatedAt: _baseNow,
        ),
      );
      addTearDown(staffAuth.dispose);
      await pumpDawrApp(
        tester,
        clock: clock,
        backend: backend,
        authRepository: staffAuth,
        initialLocation: AppRoutes.adminOrgDelete,
      );
      expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
      expect(find.byKey(const Key('delete_organization_screen')), findsNothing);
      await closeApp(tester);
    });
  });
}

final class _FlakyProjectionQueueOpsRepo implements QueueOpsRepository {
  _FlakyProjectionQueueOpsRepo(this.inner, {required this.shouldFail});

  final QueueOpsRepository inner;
  final bool Function() shouldFail;

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) {
    if (shouldFail()) {
      return Stream.error(const ApiFailure(errorCode: 'service_unavailable'));
    }
    return inner.watchPublicQueueProjection(queueId);
  }

  @override
  Future<Ticket> addWalkInTicket({
    required String requestId,
    required String orgId,
    required String queueId,
    String? walkInLabel,
  }) => inner.addWalkInTicket(
    requestId: requestId,
    orgId: orgId,
    queueId: queueId,
    walkInLabel: walkInLabel,
  );

  @override
  Future<QueueTransitionResult> transitionQueueStatus({
    required String orgId,
    required String queueId,
    required QueueTransitionAction action,
  }) => inner.transitionQueueStatus(
    orgId: orgId,
    queueId: queueId,
    action: action,
  );

  @override
  Future<AdvanceTicketResult> advanceTicket({
    required String orgId,
    required String queueId,
    required AdvanceAction action,
    String? requestId,
    String? ticketId,
  }) => inner.advanceTicket(
    orgId: orgId,
    queueId: queueId,
    action: action,
    requestId: requestId,
    ticketId: ticketId,
  );

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchActiveSessionTickets({
    required String orgId,
    required String queueId,
    required String sessionId,
    required Set<TicketStatus> statuses,
  }) => inner.watchActiveSessionTickets(
    orgId: orgId,
    queueId: queueId,
    sessionId: sessionId,
    statuses: statuses,
  );
}

final class _NullProfileAuthRepository implements AuthRepository {
  _NullProfileAuthRepository(this.inner, {required this.shouldReturnNull});

  final FakeAuthRepository inner;
  final bool Function() shouldReturnNull;

  @override
  AuthUser? get currentUser => inner.currentUser;

  @override
  Stream<AuthUser?> watchAuthState() => inner.watchAuthState();

  @override
  Stream<LiveSnapshot<UserAccount?>> watchUserProfile(String uid) =>
      shouldReturnNull()
      ? Stream.value(const LiveSnapshot.server(null))
      : inner.watchUserProfile(uid);

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) => inner.signInWithEmail(email: email, password: password);

  @override
  Future<AuthUser> signUpWithEmail({
    required String email,
    required String password,
  }) => inner.signUpWithEmail(email: email, password: password);

  @override
  Future<GoogleSignInOutcome> signInWithGoogle() => inner.signInWithGoogle();

  @override
  Future<void> reauthenticateWithPassword({required String password}) =>
      inner.reauthenticateWithPassword(password: password);

  @override
  Future<void> reauthenticateWithGoogle() => inner.reauthenticateWithGoogle();

  @override
  Future<void> sendEmailVerification() => inner.sendEmailVerification();

  @override
  Future<void> sendPasswordResetEmail(String email) =>
      inner.sendPasswordResetEmail(email);

  @override
  Future<AuthUser> refreshCurrentUser() => inner.refreshCurrentUser();

  @override
  Future<RegisterUserResult> registerUser({
    required AccountRole role,
    required String displayName,
    required String language,
    String? fcmToken,
  }) => inner.registerUser(
    role: role,
    displayName: displayName,
    language: language,
    fcmToken: fcmToken,
  );

  @override
  Future<UserAccount> updateUserProfile({
    String? displayName,
    String? language,
    ProfileFieldUpdate<String?> fcmToken = const ProfileFieldUnchanged(),
  }) => inner.updateUserProfile(
    displayName: displayName,
    language: language,
    fcmToken: fcmToken,
  );

  @override
  Future<DeleteAccountResult> deleteAccount({required String confirmPhrase}) =>
      inner.deleteAccount(confirmPhrase: confirmPhrase);

  @override
  Future<void> signOut() => inner.signOut();
}
