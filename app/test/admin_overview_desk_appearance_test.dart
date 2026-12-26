import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/screen_checks.dart';

void main() {
  final now = DateTime.utc(2026, 12, 20, 12);

  FakeAuthRepository adminAuth({
    required String language,
    required String orgId,
  }) {
    final uid = 'admin_$orgId';
    return FakeAuthRepository(
      clock: FixedClock(now),
      initialUser: AuthUser(
        uid: uid,
        email: '$uid@example.com',
        emailVerified: true,
        lastAuthAt: now,
      ),
      initialProfile: UserAccount(
        uid: uid,
        role: AccountRole.serviceProvider,
        displayName: 'Tariq Admin',
        language: language,
        orgId: orgId,
        memberRole: MemberRole.admin,
        assignedQueueIds: const [],
        hasFcmToken: false,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  eachScreenVariant(
    'Admin Overview and Admin desk meet accessibility and layout checks',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(now));
      backend.joinQueue('c1', 'Mona', FakeBackend.primaryCode);
      final auth = adminAuth(
        language: look.language,
        orgId: FakeBackend.primaryOrgId,
      );
      await look.pump(tester, backend: backend, authRepository: auth);
      final m = look.messages;

      await look.expectSound(
        tester,
        shows: [
          look.pick(
            en: 'Engineering Student Affairs Office',
            ar: 'شؤون الطلاب - كلية الهندسة',
          ),
          m.adminQueuesHeading,
          look.pick(en: 'Certificates Window', ar: 'شباك الشهادات'),
          look.pick(en: 'Transcripts Window', ar: 'شباك البيانات'),
        ],
      );

      // Navigate to the shared desk and confirm reduced-motion settle & single announcement.
      final queueRow = find.byKey(
        const Key('overview_queue_row_${FakeBackend.primaryQueueId}'),
      );
      await tester.ensureVisible(queueRow);
      await tester.pumpAndSettle();
      await tester.tap(queueRow);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpAndSettle();

      await look.expectSound(
        tester,
        shows: [
          look.pick(en: 'Certificates Window', ar: 'شباك الشهادات'),
          m.staffActionCallNext,
        ],
        // Desk announces the Queue status ribbon once.
        announces: m.queueStatusOpen,
      );
    },
  );

  eachScreenVariant('Queue unavailable and Staff empty states are sound', (
    tester,
    look,
  ) async {
    final backend = FakeBackend(clock: FixedClock(now));
    final m = look.messages;

    // Staff with no assigned Queues.
    final staffAuth = FakeAuthRepository(
      clock: FixedClock(now),
      initialUser: AuthUser(
        uid: FakeBackend.demoStaffUid,
        email: 'staff@example.com',
        emailVerified: true,
        lastAuthAt: now,
      ),
      initialProfile: UserAccount(
        uid: FakeBackend.demoStaffUid,
        role: AccountRole.serviceProvider,
        displayName: 'Mona Staff',
        language: look.language,
        orgId: FakeBackend.primaryOrgId,
        memberRole: MemberRole.staff,
        assignedQueueIds: const [],
        hasFcmToken: false,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await look.pump(tester, backend: backend, authRepository: staffAuth);
    await look.expectSound(
      tester,
      shows: [m.staffNoAssignedQueuesTitle, m.staffNoAssignedQueuesBody],
    );

    await tester.pumpWidget(const SizedBox.shrink());

    // Admin Queue unavailable state.
    await pumpDawrApp(
      tester,
      locales: [Locale(look.language)],
      brightness: look.brightness,
      textScale: look.textScale,
      backend: backend,
      authRepository: adminAuth(
        language: look.language,
        orgId: FakeBackend.primaryOrgId,
      ),
      initialLocation: AppRoutes.adminQueueDesk(FakeBackend.archivedQueueId),
    );
    await look.expectSound(
      tester,
      shows: [m.queueUnavailableTitle, m.queueUnavailableBack],
    );
  });

  for (final language in ['en', 'ar']) {
    for (final (caseName, orgId, expectedName) in [
      (
        'long venue name',
        'org_registrar',
        language == 'ar'
            ? 'الإدارة المركزية لشؤون التعليم والطلاب للمعاهد والبرامج الدولية'
            : 'Central Office for Student Affairs, International Programs and Institutes',
      ),
      ('Arabic-only venue name', 'org_clinic', 'عيادة النيل'),
      ('English-only venue name', 'org_services', 'City Services'),
    ]) {
      testWidgets('Overview renders $caseName cleanly at 2x text ($language)', (
        tester,
      ) async {
        final backend = FakeBackend(clock: FixedClock(now));
        await pumpDawrApp(
          tester,
          locales: [Locale(language)],
          textScale: 2,
          backend: backend,
          authRepository: adminAuth(language: language, orgId: orgId),
        );
        expect(find.text(expectedName), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
      'Overview and desk fit tablet width without overflow ($language)',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        await pumpDawrApp(
          tester,
          locales: [Locale(language)],
          viewport: const Size(1024, 768),
          backend: backend,
          authRepository: adminAuth(
            language: language,
            orgId: FakeBackend.primaryOrgId,
          ),
        );
        expect(find.byKey(const Key('admin_overview_screen')), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(
          find.byKey(
            const Key('overview_queue_row_${FakeBackend.primaryQueueId}'),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('admin_queue_desk_screen')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
