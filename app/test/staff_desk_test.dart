import 'dart:ui' show CheckedState, Tristate;

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/staff_desk_harness.dart';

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

      testWidgets('disables every mutating control through the offline seam', (
        tester,
      ) async {
        final app = await pumpStaffDesk(
          tester,
          language: language,
          canMutate: false,
        );
        app.backend.joinQueue(
          'customer_off',
          'Customer',
          FakeBackend.primaryCode,
        );
        await tester.pumpAndSettle();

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
      });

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
