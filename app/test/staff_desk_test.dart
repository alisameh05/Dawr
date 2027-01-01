import 'dart:async';
import 'dart:ui' show CheckedState, SemanticsRole, Tristate;

import 'package:dawr/app.dart';
import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/dev/fake_repository_overrides.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/data/fake_organization_repository.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/features/queue_ops/data/fake_queue_ops_repository.dart';
import 'package:dawr/features/queue_ops/queue_ops.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/fake_device_permissions.dart';
import 'support/flaky_queue_ops_repository.dart';
import 'support/staff_desk_harness.dart';

final class _DeskConnectivity implements ConnectivitySource {
  final changes = StreamController<bool>();

  @override
  Stream<bool> watchOnline() => changes.stream;
}

void main() {
  const primary = Key('staff_primary_action');
  const dock = Key('staff_action_dock');

  bool enabled(WidgetTester tester, Key key) =>
      tester
          .widget<ButtonStyleButton>(
            find.descendant(
              of: find.byKey(key),
              matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
            ),
          )
          .onPressed !=
      null;

  Future<void> scrollTo(
    WidgetTester tester,
    Finder finder, {
    double delta = 200,
  }) async {
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        finder,
        delta,
        scrollable: find.descendant(
          of: find.byKey(const Key('staff_desk_list')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
    }
  }

  Future<void> tapKey(WidgetTester tester, Key key) async {
    final finder = find.byKey(key);
    await scrollTo(tester, finder);
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> addWalkIn(WidgetTester tester, String label) async {
    await tapKey(tester, const Key('staff_action_walkin'));
    await tester.enterText(find.byKey(const Key('staff_walkin_label')), label);
    await tapKey(tester, const Key('staff_walkin_submit'));
    expect(find.byKey(const Key('staff_walkin_receipt')), findsOneWidget);
    await tapKey(tester, const Key('staff_walkin_done'));
  }

  String primaryLabel(WidgetTester tester) => tester
      .widget<Text>(
        find.descendant(of: find.byKey(primary), matching: find.byType(Text)),
      )
      .data!;

  for (final language in ['en', 'ar']) {
    final messages = lookupAppLocalizations(Locale(language));
    final format = PaperPassFormat(language);

    group('Staff desk on fake data ($language)', () {
      testWidgets(
        'drives a walk-in, Call Next, Start Serving, Complete and a confirmed close',
        (tester) async {
          final app = await pumpStaffDesk(tester, language: language);

          // The desk shows the assigned Queue, its status and nothing to call.
          expect(find.byKey(const Key('staff_desk_list')), findsOneWidget);
          expect(
            find.text(
              language == 'ar' ? 'شباك الشهادات' : 'Certificates Window',
            ),
            findsOneWidget,
          );
          expect(find.text(messages.queueStatusOpen), findsOneWidget);
          expect(find.text(messages.staffNoActiveTicket), findsOneWidget);
          expect(primaryLabel(tester), messages.staffActionCallNext);
          expect(enabled(tester, primary), isFalse);

          // A Walk-in joins the same sequence as app Tickets (API-19).
          await addWalkIn(tester, 'Mona');
          final walkIn = format.identifier('A-001');
          await scrollTo(tester, find.text(walkIn));
          expect(find.text(walkIn), findsOneWidget);
          expect(find.text('Mona'), findsOneWidget);
          expect(find.text(messages.staffWalkInBadge), findsOneWidget);
          await scrollTo(
            tester,
            find.text(messages.staffWaitingHeading(format.count(1))),
          );
          expect(
            find.text(messages.staffWaitingHeading(format.count(1))),
            findsOneWidget,
          );
          expect(find.text(messages.staffWalkInAdded(walkIn)), findsOneWidget);
          final customerTicket = app.backend.joinQueue(
            'customer_desk',
            'Customer',
            FakeBackend.primaryCode,
          );
          await tester.pumpAndSettle();
          expect(customerTicket.ticketNumber, 'A-002');
          expect(find.text(format.identifier('A-002')), findsOneWidget);

          // Call Next (API-21) puts the first Ticket at the desk.
          expect(enabled(tester, primary), isTrue);
          await tapKey(tester, primary);
          final active = find.byKey(const Key('staff_active_ticket'));
          expect(
            find.descendant(of: active, matching: find.text(walkIn)),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: active,
              matching: find.text(messages.ticketStatusCalled),
            ),
            findsOneWidget,
          );
          expect(primaryLabel(tester), messages.staffActionStartServing);
          await scrollTo(
            tester,
            find.text(messages.staffWaitingHeading(format.count(1))),
          );
          expect(
            find.text(messages.staffWaitingHeading(format.count(1))),
            findsOneWidget,
          );

          await tapKey(tester, primary);
          expect(
            find.descendant(
              of: active,
              matching: find.text(messages.ticketStatusServing),
            ),
            findsOneWidget,
          );
          expect(primaryLabel(tester), messages.staffActionComplete);

          await tapKey(tester, primary);
          expect(active, findsNothing);
          expect(find.text(messages.staffNoActiveTicket), findsOneWidget);
          expect(primaryLabel(tester), messages.staffActionCallNext);

          // Closing needs a chosen outcome and a confirmation (C6).
          await tapKey(tester, const Key('staff_action_close'));
          expect(find.byKey(const Key('staff_close_sheet')), findsOneWidget);
          expect(enabled(tester, const Key('staff_sheet_confirm')), isFalse);
          await tapKey(tester, const Key('staff_sheet_cancel'));
          expect(find.byKey(const Key('staff_close_sheet')), findsNothing);
          if (find.text(messages.queueStatusOpen).evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              find.text(messages.queueStatusOpen),
              -200,
              scrollable: find.descendant(
                of: find.byKey(const Key('staff_desk_list')),
                matching: find.byType(Scrollable),
              ),
            );
            await tester.pumpAndSettle();
          }
          expect(find.text(messages.queueStatusOpen), findsOneWidget);

          await tapKey(tester, const Key('staff_action_close'));
          await tapKey(tester, const Key('staff_close_cancel'));
          expect(enabled(tester, const Key('staff_sheet_confirm')), isTrue);
          await tapKey(tester, const Key('staff_sheet_confirm'));
          expect(
            find.byKey(const Key('staff_cancel_confirm_sheet')),
            findsOneWidget,
          );
          await tapKey(tester, const Key('staff_cancel_confirm'));
          expect(
            find.byKey(const Key('session_cancel_receipt_sheet')),
            findsOneWidget,
          );
          await tapKey(tester, const Key('session_cancel_receipt_done'));

          expect(find.byKey(const Key('staff_close_sheet')), findsNothing);
          if (find.text(messages.queueStatusClosed).evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              find.text(messages.queueStatusClosed),
              -200,
              scrollable: find.descendant(
                of: find.byKey(const Key('staff_desk_list')),
                matching: find.byType(Scrollable),
              ),
            );
            await tester.pumpAndSettle();
          }
          expect(find.text(messages.queueStatusClosed), findsOneWidget);
          expect(find.text(messages.staffNoWaiting), findsOneWidget);
          expect(primaryLabel(tester), messages.staffActionStartSession);
          final projection = await tester.runAsync(
            () => app.backend
                .watchPublicQueueProjection(FakeBackend.primaryQueueId)
                .first,
          );
          expect(projection!.status, QueueStatus.closed);
          expect(projection.waitingTicketIds, isEmpty);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('offers only cancel when the Queue is already draining', (
        tester,
      ) async {
        final app = await pumpStaffDesk(tester, language: language);
        final admin = CallerIdentity(
          uid: 'admin_org_university',
          role: CallerRole.serviceProvider,
          displayName: 'Admin',
          lastAuthAt: staffDeskNow,
        );
        app.backend.joinQueue(
          'customer_drain',
          'Customer',
          FakeBackend.primaryCode,
        );
        app.backend.transitionQueueStatus(
          admin,
          orgId: 'org_university',
          queueId: FakeBackend.primaryQueueId,
          action: QueueTransitionAction.closeDrain,
        );
        await tester.pumpAndSettle();
        expect(find.text(messages.queueStatusDraining), findsOneWidget);

        await tapKey(tester, const Key('staff_action_close'));
        final drain = tester.getSemantics(
          find.byKey(const Key('staff_close_drain')),
        );
        expect(
          drain.getSemanticsData().flagsCollection.isEnabled,
          Tristate.isFalse,
        );
        await tester.tap(find.byKey(const Key('staff_close_drain')));
        await tester.pumpAndSettle();
        expect(enabled(tester, const Key('staff_sheet_confirm')), isFalse);

        await tapKey(tester, const Key('staff_close_cancel'));
        await tapKey(tester, const Key('staff_sheet_confirm'));
        await tapKey(tester, const Key('staff_cancel_confirm'));
        await tapKey(tester, const Key('session_cancel_receipt_done'));
        await scrollTo(
          tester,
          find.text(messages.queueStatusClosed),
          delta: -200,
        );
        expect(find.text(messages.queueStatusClosed), findsOneWidget);
        expect(find.byKey(const Key('staff_notice')), findsNothing);
      });

      testWidgets('reuses a requestId only to retry the same submission', (
        tester,
      ) async {
        final flaky = FlakyQueueOpsRepository();
        await pumpStaffDesk(tester, language: language, flaky: flaky);
        Future<void> submit(String label) async {
          await tester.enterText(
            find.byKey(const Key('staff_walkin_label')),
            label,
          );
          await tapKey(tester, const Key('staff_walkin_submit'));
        }

        final waiting = find.byKey(const Key('staff_waiting_heading'));
        String heading(int count) =>
            messages.staffWaitingHeading(format.count(count));
        const lost = ApiFailure(errorCode: 'internal_error');

        // The reply is lost after the Walk-in was added: the sheet stays open.
        flaky.lostResponses.add(lost);
        await tapKey(tester, const Key('staff_action_walkin'));
        await submit('Mona');
        expect(find.byKey(const Key('staff_walkin_sheet')), findsOneWidget);
        expect(find.text(messages.walkInUnconfirmedMessage), findsOneWidget);
        expect(find.text(messages.deskActionTryAgain), findsOneWidget);
        expect(tester.widget<Text>(waiting).data, heading(1));

        // The retry carries the same id and returns the same Ticket receipt.
        await tapKey(tester, const Key('staff_walkin_submit'));
        expect(find.byKey(const Key('staff_walkin_receipt')), findsOneWidget);
        await tapKey(tester, const Key('staff_walkin_done'));
        expect(find.byKey(const Key('staff_walkin_sheet')), findsNothing);
        expect(flaky.walkInRequestIds, hasLength(2));
        expect(flaky.walkInRequestIds.first, flaky.walkInRequestIds.last);
        expect(tester.widget<Text>(waiting).data, heading(1));

        // A later visitor with the same label is a new submission.
        await tapKey(tester, const Key('staff_action_walkin'));
        await submit('Mona');
        await tapKey(tester, const Key('staff_walkin_done'));
        expect(flaky.walkInRequestIds, hasLength(3));
        expect(
          flaky.walkInRequestIds.last,
          isNot(flaky.walkInRequestIds.first),
        );
        expect(tester.widget<Text>(waiting).data, heading(2));

        // Editing the label after a failure is not a retry either.
        flaky.lostResponses.add(lost);
        await tapKey(tester, const Key('staff_action_walkin'));
        await submit('Sara');
        await submit('Omar');
        await tapKey(tester, const Key('staff_walkin_done'));
        final ids = flaky.walkInRequestIds;
        expect(ids, hasLength(5));
        expect(ids[4], isNot(ids[3]));
        expect(tester.widget<Text>(waiting).data, heading(4));

        // Closing the sheet after a failure drops the id.
        flaky.lostResponses.add(lost);
        await tapKey(tester, const Key('staff_action_walkin'));
        await submit('Layla');
        await tapKey(tester, const Key('staff_sheet_cancel'));
        await tapKey(tester, const Key('staff_action_walkin'));
        await submit('Layla');
        await tapKey(tester, const Key('staff_walkin_done'));
        expect(ids[6], isNot(ids[5]));
      });

      testWidgets('keeps the Call Next requestId after conflict_retry', (
        tester,
      ) async {
        final flaky = FlakyQueueOpsRepository();
        await pumpStaffDesk(tester, language: language, flaky: flaky);
        await addWalkIn(tester, 'Mona');

        flaky.rejections.add(const ApiFailure(errorCode: 'conflict_retry'));
        await tapKey(tester, primary);
        expect(find.text(messages.errorConflictRetry), findsOneWidget);
        expect(primaryLabel(tester), messages.staffActionCallNext);
        await tapKey(tester, primary);
        expect(flaky.callNextRequestIds, hasLength(2));
        expect(flaky.callNextRequestIds.first, flaky.callNextRequestIds.last);
        expect(primaryLabel(tester), messages.staffActionStartServing);

        // A business failure is final, so the next call gets a fresh id.
        await tapKey(tester, primary);
        await tapKey(tester, primary);
        await addWalkIn(tester, 'Sara');
        flaky.rejections.add(const ApiFailure(errorCode: 'queue_empty'));
        await tapKey(tester, primary);
        await tapKey(tester, primary);
        expect(
          flaky.callNextRequestIds.last,
          isNot(flaky.callNextRequestIds.first),
        );
        expect(flaky.callNextRequestIds.toSet(), hasLength(3));
      });

      testWidgets('shows an unconfirmed alert for unexpected failures', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        final flaky = FlakyQueueOpsRepository();
        await pumpStaffDesk(tester, language: language, flaky: flaky);
        await addWalkIn(tester, 'Mona');

        flaky.rejections.add(StateError('boom'));
        await tapKey(tester, primary);
        expect(find.text(messages.deskUnconfirmedCallNext), findsOneWidget);
        expect(find.byKey(const Key('desk_retry_action')), findsOneWidget);
        bool isAlert(Widget w) =>
            w is Semantics && w.properties.role == SemanticsRole.alert;
        expect(find.byWidgetPredicate(isAlert), findsOneWidget);

        // Success is a polite live region, not an alert.
        await tapKey(tester, const Key('desk_retry_action'));
        expect(find.byWidgetPredicate(isAlert), findsNothing);
        await addWalkIn(tester, 'Sara');
        expect(
          find.text(messages.staffWalkInAdded(format.identifier('A-002'))),
          findsOneWidget,
        );
        expect(find.byWidgetPredicate(isAlert), findsNothing);
        handle.dispose();
      });

      testWidgets('marks a called Ticket absent only after confirming', (
        tester,
      ) async {
        await pumpStaffDesk(tester, language: language);
        await addWalkIn(tester, '');
        await tapKey(tester, primary);
        final active = find.byKey(const Key('staff_active_ticket'));
        expect(find.byKey(const Key('staff_action_absent')), findsOneWidget);

        await tapKey(tester, const Key('staff_action_absent'));
        expect(find.byKey(const Key('staff_absent_sheet')), findsOneWidget);
        expect(
          find.text(messages.staffAbsentTitle(format.identifier('A-001'))),
          findsOneWidget,
        );
        await tapKey(tester, const Key('staff_sheet_cancel'));
        expect(active, findsOneWidget);

        await tapKey(tester, const Key('staff_action_absent'));
        await tapKey(tester, const Key('staff_sheet_confirm'));
        expect(active, findsNothing);
        expect(find.text(messages.staffNoActiveTicket), findsOneWidget);
      });

      testWidgets('keeps the dock fixed while waiting rows update', (
        tester,
      ) async {
        final app = await pumpStaffDesk(tester, language: language);
        final before = tester.getRect(find.byKey(dock));
        final primaryBefore = tester.getRect(find.byKey(primary));
        expect(before.bottom, closeTo(884, 0.5));

        for (var i = 1; i <= 4; i++) {
          app.backend.joinQueue(
            'customer_dock_$i',
            'Customer $i',
            FakeBackend.primaryCode,
          );
          await tester.pumpAndSettle();
          expect(tester.getRect(find.byKey(dock)), before);
        }
        expect(
          find.text(messages.staffWaitingHeading(format.count(4))),
          findsOneWidget,
        );
        await tapKey(tester, primary);
        expect(tester.getRect(find.byKey(primary)), primaryBefore);
        expect(tester.getRect(find.byKey(dock)).bottom, before.bottom);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
        'locks Staff commands and confirmations until live reads recover',
        (tester) async {
          final connectivity = _DeskConnectivity();
          addTearDown(connectivity.changes.close);
          connectivity.changes.add(true);
          final app = await pumpStaffDesk(
            tester,
            language: language,
            connectivity: connectivity,
          );
          app.backend.joinQueue(
            'customer_off',
            'Customer',
            FakeBackend.primaryCode,
          );
          await tester.pumpAndSettle();
          expect(enabled(tester, primary), isTrue);

          await tapKey(tester, const Key('staff_action_close'));
          await tapKey(tester, const Key('staff_close_cancel'));
          const confirm = Key('staff_sheet_confirm');
          expect(enabled(tester, confirm), isTrue);
          connectivity.changes.add(false);
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('offline_banner')), findsOneWidget);
          expect(enabled(tester, confirm), isFalse);
          await tapKey(tester, const Key('staff_sheet_cancel'));

          expect(enabled(tester, primary), isFalse);
          expect(enabled(tester, const Key('staff_action_walkin')), isFalse);
          await scrollTo(tester, find.byKey(const Key('staff_action_pause')));
          for (final key in const [
            Key('staff_action_pause'),
            Key('staff_action_close'),
          ]) {
            expect(enabled(tester, key), isFalse, reason: '$key');
          }
          // Read-only information stays visible.
          await scrollTo(
            tester,
            find.text(messages.queueStatusOpen),
            delta: -200,
          );
          expect(find.text(messages.queueStatusOpen), findsOneWidget);
          await scrollTo(
            tester,
            find.text(messages.staffWaitingHeading(format.count(1))),
          );
          expect(
            find.text(messages.staffWaitingHeading(format.count(1))),
            findsOneWidget,
          );

          app.backend.joinQueue(
            'customer_off_second',
            'Customer',
            FakeBackend.primaryCode,
          );
          await tester.pumpAndSettle();
          expect(find.text(format.identifier('A-002')), findsNothing);

          connectivity.changes.add(true);
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('offline_banner')), findsNothing);
          expect(find.text(format.identifier('A-002')), findsOneWidget);
          expect(find.text(messages.queueStatusOpen), findsOneWidget);
          expect(enabled(tester, primary), isTrue);
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );

      testWidgets('exposes the dock and sheets to assistive technology', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await pumpStaffDesk(tester, language: language);
        await addWalkIn(tester, '');

        final dockSemantics = tester.getSemantics(find.byKey(dock));
        expect(dockSemantics.label, messages.staffActionDockLabel);
        final primarySemantics = tester.getSemantics(find.byKey(primary));
        expect(primarySemantics.label, messages.staffActionCallNext);
        expect(
          primarySemantics.getSemanticsData().flagsCollection.isEnabled,
          Tristate.isTrue,
        );
        await scrollTo(tester, find.byKey(const Key('staff_action_close')));
        expect(
          tester
              .getSemantics(find.byKey(const Key('staff_action_close')))
              .label,
          messages.staffActionCloseQueue,
        );

        await tapKey(tester, const Key('staff_action_close'));
        expect(
          tester
              .getSemantics(find.byKey(const Key('staff_sheet_confirm')))
              .label,
          messages.staffActionCloseQueue,
        );
        expect(
          tester
              .getSemantics(find.byKey(const Key('staff_sheet_cancel')))
              .label,
          messages.staffCloseKeepOpen,
        );
        final drain = tester
            .getSemantics(find.byKey(const Key('staff_close_drain')))
            .getSemanticsData();
        expect(drain.label, messages.staffCloseDrainTitle);
        expect(drain.flagsCollection.isInMutuallyExclusiveGroup, isTrue);
        expect(drain.flagsCollection.isChecked, CheckedState.isFalse);
        await tapKey(tester, const Key('staff_close_drain'));
        expect(
          tester
              .getSemantics(find.byKey(const Key('staff_close_drain')))
              .getSemanticsData()
              .flagsCollection
              .isChecked,
          CheckedState.isTrue,
        );
        handle.dispose();
      });

      testWidgets('walk-in labels stop at 40 characters', (tester) async {
        await pumpStaffDesk(tester, language: language);
        await tapKey(tester, const Key('staff_action_walkin'));
        await tester.enterText(
          find.byKey(const Key('staff_walkin_label')),
          'x' * 60,
        );
        final field = tester.widget<TextField>(
          find.byKey(const Key('staff_walkin_label')),
        );
        expect(field.controller!.text.length, 40);
      });

      testWidgets('follows reading direction and survives 2x text', (
        tester,
      ) async {
        await pumpStaffDesk(tester, language: language, textScale: 2);
        final direction = Directionality.of(tester.element(find.byKey(dock)));
        expect(
          direction,
          language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );
        await addWalkIn(tester, 'Mona');
        await tapKey(tester, const Key('staff_action_close'));
        await tapKey(tester, const Key('staff_close_cancel'));
        expect(tester.takeException(), isNull);
        final confirm = tester.getRect(
          find.byKey(const Key('staff_sheet_confirm')),
        );
        expect(confirm.bottom, lessThanOrEqualTo(884));
      });
    });
  }

  testWidgets('removing the Staff member from the backend leaves the desk', (
    tester,
  ) async {
    final app = await pumpStaffDesk(tester);
    expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
    app.backend.removeStaffMember(
      CallerIdentity(
        uid: 'admin_org_university',
        role: CallerRole.serviceProvider,
        displayName: 'Admin',
        lastAuthAt: staffDeskNow,
      ),
      orgId: 'org_university',
      staffUid: 'staff_desk',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dawr_staff_shell')), findsNothing);
  });

  testWidgets(
    'every Staff command and open sheet refuses offline dispatch and replay',
    (tester) async {
      final connectivity = _DeskConnectivity();
      addTearDown(connectivity.changes.close);
      connectivity.changes.add(true);
      final spy = FlakyQueueOpsRepository();
      final app = await pumpStaffDesk(
        tester,
        connectivity: connectivity,
        flaky: spy,
      );
      app.backend.joinQueue(
        'customer_all_off',
        'Customer',
        FakeBackend.primaryCode,
      );
      await tester.pumpAndSettle();

      Future<void> expectZeroDispatchedAcrossOffline(
        Future<void> Function() attempts,
      ) async {
        final beforeWalkIn = spy.walkInCalls;
        final beforeAdvance = spy.advanceCalls;
        final beforeTransition = spy.transitionCalls;
        connectivity.changes.add(false);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('offline_banner')), findsOneWidget);
        await attempts();
        connectivity.changes.add(true);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('offline_banner')), findsNothing);
        expect(spy.walkInCalls, beforeWalkIn);
        expect(spy.advanceCalls, beforeAdvance);
        expect(spy.transitionCalls, beforeTransition);
      }

      // Open queue with waiting Ticket: Walk-in sheet, Call Next, Pause, Close.
      await tapKey(tester, const Key('staff_action_walkin'));
      await tester.enterText(
        find.byKey(const Key('staff_walkin_label')),
        'Offline guest',
      );
      await expectZeroDispatchedAcrossOffline(() async {
        expect(enabled(tester, const Key('staff_walkin_submit')), isFalse);
        await tester.tap(find.byKey(const Key('staff_walkin_submit')));
        await tester.pumpAndSettle();
        await tapKey(tester, const Key('staff_sheet_cancel'));
        for (final key in const [
          Key('staff_primary_action'),
          Key('staff_action_walkin'),
        ]) {
          expect(enabled(tester, key), isFalse, reason: '$key');
          await tester.tap(find.byKey(key));
          await tester.pumpAndSettle();
        }
        await scrollTo(tester, find.byKey(const Key('staff_action_pause')));
        for (final key in const [
          Key('staff_action_pause'),
          Key('staff_action_close'),
        ]) {
          expect(enabled(tester, key), isFalse, reason: '$key');
          await tester.tap(find.byKey(key));
          await tester.pumpAndSettle();
        }
      });

      // Called Ticket: Mark Absent sheet, Start Serving, Mark Absent.
      await tapKey(tester, primary);
      expect(primaryLabel(tester), 'Start serving');
      await tapKey(tester, const Key('staff_action_absent'));
      await expectZeroDispatchedAcrossOffline(() async {
        expect(enabled(tester, const Key('staff_sheet_confirm')), isFalse);
        await tester.tap(find.byKey(const Key('staff_sheet_confirm')));
        await tester.pumpAndSettle();
        await tapKey(tester, const Key('staff_sheet_cancel'));
        for (final key in const [
          Key('staff_primary_action'),
          Key('staff_action_absent'),
        ]) {
          expect(enabled(tester, key), isFalse, reason: '$key');
          await tester.tap(find.byKey(key));
          await tester.pumpAndSettle();
        }
      });

      // Serving Ticket: Complete.
      await tapKey(tester, primary);
      expect(primaryLabel(tester), 'Complete');
      await expectZeroDispatchedAcrossOffline(() async {
        expect(enabled(tester, primary), isFalse);
        await tester.tap(find.byKey(primary));
        await tester.pumpAndSettle();
      });

      // Paused Queue: Resume.
      await tapKey(tester, primary);
      await tapKey(tester, const Key('staff_action_pause'));
      await tapKey(tester, const Key('session_pause_confirm'));
      expect(find.byKey(const Key('staff_action_resume')), findsOneWidget);
      await expectZeroDispatchedAcrossOffline(() async {
        expect(enabled(tester, const Key('staff_action_resume')), isFalse);
        await tester.tap(find.byKey(const Key('staff_action_resume')));
        await tester.pumpAndSettle();
      });

      // Closed Queue: Start new session.
      await tapKey(tester, const Key('staff_action_close'));
      await tapKey(tester, const Key('staff_sheet_confirm'));
      expect(primaryLabel(tester), 'Start new session');
      await expectZeroDispatchedAcrossOffline(() async {
        expect(enabled(tester, primary), isFalse);
        await tester.tap(find.byKey(primary));
        await tester.pumpAndSettle();
      });

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'cache-only Staff reads stay quiet until a server attempt and lock mutations',
    (tester) async {
      final orgController =
          StreamController<LiveSnapshot<OrganizationAndQueues>>.broadcast();
      final ticketsController =
          StreamController<LiveSnapshot<List<Ticket>>>.broadcast();
      addTearDown(orgController.close);
      addTearDown(ticketsController.close);

      final user = AuthUser(
        uid: 'staff_desk',
        email: 'staff_desk@example.com',
        emailVerified: true,
        lastAuthAt: staffDeskNow,
      );
      final auth = FakeAuthRepository(
        clock: FixedClock(staffDeskNow),
        initialUser: user,
        initialProfile: UserAccount(
          uid: user.uid,
          role: AccountRole.serviceProvider,
          displayName: 'Nour Hassan',
          language: 'en',
          orgId: 'org_university',
          memberRole: MemberRole.staff,
          assignedQueueIds: const [FakeBackend.primaryQueueId],
          hasFcmToken: false,
          createdAt: staffDeskNow,
          updatedAt: staffDeskNow,
        ),
      );
      addTearDown(auth.dispose);

      final platform = tester.binding.platformDispatcher;
      platform.localesTestValue = const [Locale('en')];
      platform.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 884);
      addTearDown(platform.clearLocalesTestValue);
      addTearDown(platform.clearAccessibilityFeaturesTestValue);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fakeRepositoryOverrides(
              includeAuth: false,
              includeOrganization: false,
              includeQueueOps: false,
            ),
            clockProvider.overrideWithValue(FixedClock(staffDeskNow)),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
            notificationPermissionProvider.overrideWithValue(
              FakeNotificationPermission(),
            ),
            buildInformationProvider.overrideWithValue(
              const BuildInformation(number: 1),
            ),
            authRepositoryProvider.overrideWithValue(auth),
            connectivitySourceProvider.overrideWithValue(const _AlwaysOnline()),
            organizationRepositoryProvider.overrideWith((ref) {
              final caller = ref.watch(providerCallerProvider);
              if (caller == null) return null;
              return _CacheableOrganizationRepository(
                FakeOrganizationRepository(
                  backend: ref.watch(fakeBackendProvider),
                  caller: caller,
                ),
                orgController.stream,
              );
            }),
            queueOpsRepositoryProvider.overrideWith((ref) {
              final caller = ref.watch(providerCallerProvider);
              if (caller == null) return null;
              return _CacheableQueueOpsRepository(
                FakeQueueOpsRepository(
                  backend: ref.watch(fakeBackendProvider),
                  caller: caller,
                ),
                ticketsController.stream,
              );
            }),
          ],
          child: const DawrApp(),
        ),
      );
      await tester.pump();
      await tester.pump();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(DawrApp)),
      );
      final backend = container.read(fakeBackendProvider);
      final caller = container.read(providerCallerProvider)!;
      final orgData = await backend
          .watchOrganizationAndQueues(caller, 'org_university')
          .first;

      // Initial cached load before any server attempt: readable, no banner, locked.
      orgController.add(
        LiveSnapshot(orgData, isFromCache: true, serverAttempted: false),
      );
      await tester.pump();
      ticketsController.add(
        const LiveSnapshot(
          <Ticket>[],
          isFromCache: true,
          serverAttempted: false,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Certificates Window'), findsOneWidget);
      expect(find.byKey(const Key('offline_banner')), findsNothing);
      expect(container.read(offlineGuardProvider).canMutate, isFalse);
      expect(enabled(tester, const Key('staff_action_walkin')), isFalse);
      await scrollTo(tester, find.byKey(const Key('staff_action_pause')));
      expect(enabled(tester, const Key('staff_action_pause')), isFalse);
      expect(enabled(tester, const Key('staff_action_close')), isFalse);

      // Server attempt returns cache: banner appears, actions remain locked.
      orgController.add(
        LiveSnapshot(orgData, isFromCache: true, serverAttempted: true),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('offline_banner')), findsOneWidget);
      expect(container.read(offlineGuardProvider).canMutate, isFalse);
      expect(enabled(tester, const Key('staff_action_walkin')), isFalse);

      // Fresh server snapshots clear the banner and enable mutations.
      orgController.add(LiveSnapshot.server(orgData));
      ticketsController.add(const LiveSnapshot.server(<Ticket>[]));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('offline_banner')), findsNothing);
      expect(container.read(offlineGuardProvider).canMutate, isTrue);
      expect(enabled(tester, const Key('staff_action_walkin')), isTrue);
      expect(enabled(tester, const Key('staff_action_pause')), isTrue);
      expect(enabled(tester, const Key('staff_action_close')), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final removeMembership in [false, true]) {
    testWidgets(
      removeMembership
          ? 'membership removal disposes stale Staff reads and restores guard'
          : 'sign-out disposes stale Staff reads and restores guard',
      (tester) async {
        final orgController =
            StreamController<LiveSnapshot<OrganizationAndQueues>>.broadcast();
        final ticketsController =
            StreamController<LiveSnapshot<List<Ticket>>>.broadcast();
        addTearDown(orgController.close);
        addTearDown(ticketsController.close);

        final user = AuthUser(
          uid: 'staff_desk',
          email: 'staff_desk@example.com',
          emailVerified: true,
          lastAuthAt: staffDeskNow,
        );
        final auth = FakeAuthRepository(
          clock: FixedClock(staffDeskNow),
          initialUser: user,
          initialProfile: UserAccount(
            uid: user.uid,
            role: AccountRole.serviceProvider,
            displayName: 'Nour Hassan',
            language: 'en',
            orgId: 'org_university',
            memberRole: MemberRole.staff,
            assignedQueueIds: const [FakeBackend.primaryQueueId],
            hasFcmToken: false,
            createdAt: staffDeskNow,
            updatedAt: staffDeskNow,
          ),
        );
        addTearDown(auth.dispose);

        final platform = tester.binding.platformDispatcher;
        platform.localesTestValue = const [Locale('en')];
        platform.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 884);
        addTearDown(platform.clearLocalesTestValue);
        addTearDown(platform.clearAccessibilityFeaturesTestValue);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              ...fakeRepositoryOverrides(
                includeAuth: false,
                includeOrganization: false,
                includeQueueOps: false,
              ),
              clockProvider.overrideWithValue(FixedClock(staffDeskNow)),
              preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
              notificationPermissionProvider.overrideWithValue(
                FakeNotificationPermission(),
              ),
              buildInformationProvider.overrideWithValue(
                const BuildInformation(number: 1),
              ),
              authRepositoryProvider.overrideWithValue(auth),
              connectivitySourceProvider.overrideWithValue(
                const _AlwaysOnline(),
              ),
              organizationRepositoryProvider.overrideWith((ref) {
                final caller = ref.watch(providerCallerProvider);
                if (caller == null) return null;
                return _CacheableOrganizationRepository(
                  FakeOrganizationRepository(
                    backend: ref.watch(fakeBackendProvider),
                    caller: caller,
                  ),
                  orgController.stream,
                );
              }),
              queueOpsRepositoryProvider.overrideWith((ref) {
                final caller = ref.watch(providerCallerProvider);
                if (caller == null) return null;
                return _CacheableQueueOpsRepository(
                  FakeQueueOpsRepository(
                    backend: ref.watch(fakeBackendProvider),
                    caller: caller,
                  ),
                  ticketsController.stream,
                );
              }),
            ],
            child: const DawrApp(),
          ),
        );
        await tester.pump();
        await tester.pump();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(DawrApp)),
        );
        final backend = container.read(fakeBackendProvider);
        final caller = container.read(providerCallerProvider)!;
        final orgData = await backend
            .watchOrganizationAndQueues(caller, 'org_university')
            .first;

        orgController.add(
          LiveSnapshot(orgData, isFromCache: true, serverAttempted: true),
        );
        await tester.pump();
        ticketsController.add(
          const LiveSnapshot(
            <Ticket>[],
            isFromCache: true,
            serverAttempted: true,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
        expect(find.byKey(const Key('offline_banner')), findsOneWidget);
        expect(container.read(offlineGuardProvider).canMutate, isFalse);

        if (removeMembership) {
          backend.removeStaffMember(
            CallerIdentity(
              uid: 'admin_org_university',
              role: CallerRole.serviceProvider,
              displayName: 'Admin',
              lastAuthAt: staffDeskNow,
            ),
            orgId: 'org_university',
            staffUid: 'staff_desk',
          );
        } else {
          await auth.signOut();
        }
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('dawr_staff_shell')), findsNothing);
        expect(find.byKey(const Key('offline_banner')), findsNothing);
        expect(container.read(offlineGuardProvider).canMutate, isTrue);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}

final class _AlwaysOnline implements ConnectivitySource {
  const _AlwaysOnline();

  @override
  Stream<bool> watchOnline() => Stream.value(true);
}

final class _CacheableOrganizationRepository implements OrganizationRepository {
  _CacheableOrganizationRepository(this._inner, this._orgStream);

  final OrganizationRepository _inner;
  final Stream<LiveSnapshot<OrganizationAndQueues>> _orgStream;

  @override
  Stream<LiveSnapshot<OrganizationAndQueues>> watchOrganizationAndQueues(
    String orgId, {
    bool includeArchived = false,
  }) => _orgStream;

  @override
  Stream<LiveSnapshot<OrganizationTeam>> watchOrganizationTeam(String orgId) =>
      _inner.watchOrganizationTeam(orgId);

  @override
  Future<ArchiveQueueResult> archiveQueue({
    required String orgId,
    required String queueId,
  }) => _inner.archiveQueue(orgId: orgId, queueId: queueId);

  @override
  Future<StaffMember> assignStaffQueues({
    required String orgId,
    required String staffUid,
    required List<String> assignedQueueIds,
  }) => _inner.assignStaffQueues(
    orgId: orgId,
    staffUid: staffUid,
    assignedQueueIds: assignedQueueIds,
  );

  @override
  Future<Organization> createOrganization({
    required String requestId,
    String? nameAr,
    String? nameEn,
    required OrganizationCategory category,
  }) => _inner.createOrganization(
    requestId: requestId,
    nameAr: nameAr,
    nameEn: nameEn,
    category: category,
  );

  @override
  Future<QueueConfig> createQueue({
    required String requestId,
    required String orgId,
    String? nameAr,
    String? nameEn,
    String? prefix,
    int? defaultServiceMinutes,
    int? alertThreshold,
    int? graceTimerMinutes,
    int? capacityCap,
  }) => _inner.createQueue(
    requestId: requestId,
    orgId: orgId,
    nameAr: nameAr,
    nameEn: nameEn,
    prefix: prefix,
    defaultServiceMinutes: defaultServiceMinutes,
    alertThreshold: alertThreshold,
    graceTimerMinutes: graceTimerMinutes,
    capacityCap: capacityCap,
  );

  @override
  Future<CreateStaffInviteResult> createStaffInvite({
    required String requestId,
    required String orgId,
    required List<String> assignedQueueIds,
    String? email,
  }) => _inner.createStaffInvite(
    requestId: requestId,
    orgId: orgId,
    assignedQueueIds: assignedQueueIds,
    email: email,
  );

  @override
  Future<DeleteOrganizationResult> deleteOrganization({
    required String orgId,
    required String confirmPhrase,
  }) => _inner.deleteOrganization(orgId: orgId, confirmPhrase: confirmPhrase);

  @override
  Future<RedeemStaffInviteResult> redeemStaffInvite(String inviteCode) =>
      _inner.redeemStaffInvite(inviteCode);

  @override
  Future<RegenerateQueueCodeResult> regenerateQueueCode({
    required String orgId,
    required String queueId,
  }) => _inner.regenerateQueueCode(orgId: orgId, queueId: queueId);

  @override
  Future<void> removeStaffMember({
    required String orgId,
    required String staffUid,
  }) => _inner.removeStaffMember(orgId: orgId, staffUid: staffUid);

  @override
  Future<void> revokeStaffInvite({
    required String orgId,
    required String inviteId,
  }) => _inner.revokeStaffInvite(orgId: orgId, inviteId: inviteId);

  @override
  Future<Organization> updateOrganization({
    required String orgId,
    FieldPatch<String?> nameAr = const FieldPatch.keep(),
    FieldPatch<String?> nameEn = const FieldPatch.keep(),
    OrganizationCategory? category,
  }) => _inner.updateOrganization(
    orgId: orgId,
    nameAr: nameAr,
    nameEn: nameEn,
    category: category,
  );

  @override
  Future<QueueConfig> updateQueueConfig({
    required String orgId,
    required String queueId,
    FieldPatch<String?> nameAr = const FieldPatch.keep(),
    FieldPatch<String?> nameEn = const FieldPatch.keep(),
    String? prefix,
    int? defaultServiceMinutes,
    int? alertThreshold,
    int? graceTimerMinutes,
    FieldPatch<int?> capacityCap = const FieldPatch.keep(),
  }) => _inner.updateQueueConfig(
    orgId: orgId,
    queueId: queueId,
    nameAr: nameAr,
    nameEn: nameEn,
    prefix: prefix,
    defaultServiceMinutes: defaultServiceMinutes,
    alertThreshold: alertThreshold,
    graceTimerMinutes: graceTimerMinutes,
    capacityCap: capacityCap,
  );
}

final class _CacheableQueueOpsRepository implements QueueOpsRepository {
  _CacheableQueueOpsRepository(this._inner, this._ticketsStream);

  final QueueOpsRepository _inner;
  final Stream<LiveSnapshot<List<Ticket>>> _ticketsStream;

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchActiveSessionTickets({
    required String orgId,
    required String queueId,
    required String sessionId,
    required Set<TicketStatus> statuses,
  }) => _ticketsStream;

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) => _inner.watchPublicQueueProjection(queueId);

  @override
  Future<Ticket> addWalkInTicket({
    required String requestId,
    required String orgId,
    required String queueId,
    String? walkInLabel,
  }) => _inner.addWalkInTicket(
    requestId: requestId,
    orgId: orgId,
    queueId: queueId,
    walkInLabel: walkInLabel,
  );

  @override
  Future<AdvanceTicketResult> advanceTicket({
    required String orgId,
    required String queueId,
    required AdvanceAction action,
    String? requestId,
    String? ticketId,
  }) => _inner.advanceTicket(
    orgId: orgId,
    queueId: queueId,
    action: action,
    requestId: requestId,
    ticketId: ticketId,
  );

  @override
  Future<QueueTransitionResult> transitionQueueStatus({
    required String orgId,
    required String queueId,
    required QueueTransitionAction action,
  }) => _inner.transitionQueueStatus(
    orgId: orgId,
    queueId: queueId,
    action: action,
  );
}
