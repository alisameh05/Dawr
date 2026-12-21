import 'dart:async';
import 'dart:ui' show CheckedState, SemanticsRole, Tristate;

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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

  Future<void> tapKey(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.pump();
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
  }

  Future<void> addWalkIn(WidgetTester tester, String label) async {
    await tapKey(tester, const Key('staff_action_walkin'));
    await tester.enterText(find.byKey(const Key('staff_walkin_label')), label);
    await tapKey(tester, const Key('staff_walkin_submit'));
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
          expect(find.text(walkIn), findsOneWidget);
          expect(find.text('Mona'), findsOneWidget);
          expect(find.text(messages.staffWalkInBadge), findsOneWidget);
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
          expect(find.text(messages.queueStatusOpen), findsOneWidget);

          await tapKey(tester, const Key('staff_action_close'));
          await tapKey(tester, const Key('staff_close_cancel'));
          expect(enabled(tester, const Key('staff_sheet_confirm')), isTrue);
          await tapKey(tester, const Key('staff_sheet_confirm'));

          expect(find.byKey(const Key('staff_close_sheet')), findsNothing);
          expect(find.text(messages.queueStatusClosed), findsOneWidget);
          expect(find.text(messages.staffNoWaiting), findsOneWidget);
          expect(primaryLabel(tester), messages.staffActionOpenQueue);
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
        expect(find.text(messages.errorInternalError), findsOneWidget);
        expect(tester.widget<Text>(waiting).data, heading(1));

        // The retry carries the same id and returns the same Ticket.
        await submit('Mona');
        expect(find.byKey(const Key('staff_walkin_sheet')), findsNothing);
        expect(flaky.walkInRequestIds, hasLength(2));
        expect(flaky.walkInRequestIds.first, flaky.walkInRequestIds.last);
        expect(tester.widget<Text>(waiting).data, heading(1));

        // A later visitor with the same label is a new submission.
        await tapKey(tester, const Key('staff_action_walkin'));
        await submit('Mona');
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

      testWidgets('shows a generic alert for unexpected failures', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        final flaky = FlakyQueueOpsRepository();
        await pumpStaffDesk(tester, language: language, flaky: flaky);
        await addWalkIn(tester, 'Mona');

        flaky.rejections.add(StateError('boom'));
        await tapKey(tester, primary);
        expect(find.text(messages.errorGeneric), findsOneWidget);
        bool isAlert(Widget w) =>
            w is Semantics && w.properties.role == SemanticsRole.alert;
        expect(find.byWidgetPredicate(isAlert), findsOneWidget);

        // Success is a polite live region, not an alert.
        await tapKey(tester, primary);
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
          for (final key in const [
            Key('staff_action_walkin'),
            Key('staff_action_pause'),
            Key('staff_action_close'),
          ]) {
            expect(enabled(tester, key), isFalse, reason: '$key');
          }
          // Read-only information stays visible.
          expect(find.text(messages.queueStatusOpen), findsOneWidget);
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
}
