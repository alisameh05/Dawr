import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/staff_desk_harness.dart';

void main() {
  // The bundled fonts give real text metrics, so overflow checks are honest.
  setUpAll(() async {
    for (final (family, file) in [
      (PaperPassTypography.latinFont, 'assets/fonts/PlusJakartaSans.ttf'),
      (PaperPassTypography.arabicFont, 'assets/fonts/Alexandria.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      final loader = FontLoader(family)..addFont(rootBundle.load(file));
      await loader.load();
    }
    await const SvgAssetLoader(DawrLogo.asset).loadBytes(null);
  });

  for (final brightness in Brightness.values) {
    for (final language in ['en', 'ar']) {
      for (final scale in [1, 2]) {
        final variant = '${brightness.name}_${language}_${scale}x';

        testWidgets(
          'Staff action dock and confirmation sheet render at $variant',
          (tester) async {
            final app = await pumpStaffDesk(
              tester,
              language: language,
              brightness: brightness,
              textScale: scale.toDouble(),
            );
            final admin = CallerIdentity(
              uid: 'admin_org_university',
              role: CallerRole.serviceProvider,
              displayName: 'Admin',
              lastAuthAt: staffDeskNow,
            );
            app.backend
              ..addWalkInTicket(
                admin,
                requestId: '00000000-0000-4000-8000-000000000901',
                orgId: 'org_university',
                queueId: FakeBackend.primaryQueueId,
                walkInLabel: 'Mona',
              )
              ..joinQueue(
                'customer_appearance_1',
                'Customer',
                FakeBackend.primaryCode,
              )
              ..joinQueue(
                'customer_appearance_2',
                'Customer',
                FakeBackend.primaryCode,
              )
              ..advanceTicket(
                admin,
                orgId: 'org_university',
                queueId: FakeBackend.primaryQueueId,
                action: AdvanceAction.callNext,
                requestId: '00000000-0000-4000-8000-000000000902',
              );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
            expect(find.byKey(const Key('staff_action_dock')), findsOneWidget);
            if (find
                .byKey(const Key('staff_active_ticket'))
                .evaluate()
                .isEmpty) {
              await tester.scrollUntilVisible(
                find.byKey(const Key('staff_active_ticket')),
                150,
                scrollable: find.descendant(
                  of: find.byKey(const Key('staff_desk_list')),
                  matching: find.byType(Scrollable),
                ),
              );
              await tester.pumpAndSettle();
            }
            expect(
              find.byKey(const Key('staff_active_ticket')),
              findsOneWidget,
            );
            expect(
              tester
                  .getRect(find.byKey(const Key('staff_primary_action')))
                  .bottom,
              lessThanOrEqualTo(884),
            );

            final closeButton = find.byKey(const Key('staff_action_close'));
            if (closeButton.evaluate().isEmpty) {
              await tester.scrollUntilVisible(
                closeButton,
                200,
                scrollable: find.descendant(
                  of: find.byKey(const Key('staff_desk_list')),
                  matching: find.byType(Scrollable),
                ),
              );
              await tester.pumpAndSettle();
            }
            await tester.ensureVisible(closeButton);
            await tester.tap(closeButton);
            await tester.pumpAndSettle();
            await tester.ensureVisible(
              find.byKey(const Key('staff_close_cancel')),
            );
            await tester.tap(find.byKey(const Key('staff_close_cancel')));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            expect(find.byKey(const Key('staff_close_sheet')), findsOneWidget);
            expect(
              find.byKey(const Key('staff_sheet_confirm')),
              findsOneWidget,
            );
            expect(
              tester
                  .getRect(find.byKey(const Key('staff_sheet_confirm')))
                  .bottom,
              lessThanOrEqualTo(884),
            );
          },
        );
      }
    }
  }
}
