import 'dart:typed_data';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/fake_device_permissions.dart';
import 'support/screen_checks.dart';

void main() {
  final now = DateTime.utc(2026, 12, 20, 12);

  FakeAuthRepository adminAuth({
    required String language,
    String uid = FakeBackend.primaryAdminUid,
    String orgId = FakeBackend.primaryOrgId,
  }) => FakeAuthRepository(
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

  FakeAuthRepository staffAuth({required String language}) =>
      FakeAuthRepository(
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
          language: language,
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.staff,
          assignedQueueIds: const [FakeBackend.primaryQueueId],
          hasFcmToken: false,
          createdAt: now,
          updatedAt: now,
        ),
      );

  eachScreenVariant(
    'Admin poster proof, canceled save, and unknown share meet accessibility checks',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final exporter = FakeFileExportAdapter(
        saveOutcome: FileSaveOutcome.canceled,
        shareOutcome: ShareOutcome.unknown,
      );
      final auth = adminAuth(language: look.language);
      final m = look.messages;

      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        fileExportAdapter: exporter,
        connectivity: look.connectivity,
        locales: [Locale(look.language)],
        brightness: look.brightness,
        textScale: look.textScale,
        initialLocation: AppRoutes.adminQueuePoster(FakeBackend.primaryQueueId),
      );

      await look.expectSound(
        tester,
        shows: [
          m.posterTitle,
          m.posterLiveCheckedBadge,
          m.posterProofLabel,
          m.posterFormatPng,
          m.posterFormatPdf,
          m.posterSaveAction,
          m.posterShareAction,
          m.posterPrivacyNote,
        ],
      );

      // Push poster with lightweight capture/PDF hooks so all 8 variants check
      // canceled save, unknown share, single live announcements, and settled
      // reduced motion rapidly (real 2480×3508 PNG + PDF are verified in
      // queue_poster_test.dart).
      final stubBytes = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]);
      await pushDawrScreen(
        tester,
        QueuePosterScreen(
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.primaryQueueId,
          onBack: () {},
          unavailableFallback: const SizedBox.shrink(),
          capturePng: (_) async => stubBytes,
          buildPdf: (png) async => png,
        ),
      );

      // Save canceled announces once.
      await tester.ensureVisible(find.byKey(const Key('poster_save')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('poster_save')));
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);

      await look.expectSound(
        tester,
        shows: [m.posterSaveCanceledStatus],
        announces: m.posterSaveCanceledStatus,
      );

      // Share unknown announces once and claims only what is known.
      await tester.ensureVisible(find.byKey(const Key('poster_share')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('poster_share')));
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);

      await look.expectSound(
        tester,
        shows: [m.posterShareUnknownStatus],
        announces: m.posterShareUnknownStatus,
      );
    },
  );

  eachScreenVariant('Staff poster proof meets accessibility checks', (
    tester,
    look,
  ) async {
    final backend = FakeBackend(clock: FixedClock(now));
    final auth = staffAuth(language: look.language);
    final m = look.messages;

    await pumpDawrApp(
      tester,
      backend: backend,
      authRepository: auth,
      connectivity: look.connectivity,
      locales: [Locale(look.language)],
      brightness: look.brightness,
      textScale: look.textScale,
      initialLocation: AppRoutes.staffQueuePoster(FakeBackend.primaryQueueId),
    );

    await look.expectSound(
      tester,
      shows: [
        m.posterTitle,
        m.posterStaffNote,
        m.staffRoleBadge,
        m.posterSaveAction,
        m.posterShareAction,
      ],
    );
  });

  testWidgets(
    'long and single-language venue name on tablet width in Arabic dark 2x meets accessibility checks',
    (tester) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final caller = CallerIdentity(
        uid: 'long_poster_admin',
        role: CallerRole.serviceProvider,
        displayName: 'Admin',
        emailVerified: true,
        lastAuthAt: now,
      );
      final longOrg = backend.createOrganization(
        caller,
        requestId: '00000000-0000-4000-8000-000000000201',
        nameEn: 'Alexandria Metropolitan Specialized Outpatient Medical Center',
        nameAr: null,
        category: OrganizationCategory.clinic,
      );
      final queue = backend.createQueue(
        caller,
        requestId: '00000000-0000-4000-8000-000000000202',
        orgId: longOrg.orgId,
        nameEn: 'General Reception and Rapid Patient Triage Window',
        nameAr: null,
        prefix: 'A',
      );
      final auth = adminAuth(
        language: 'ar',
        uid: 'long_poster_admin',
        orgId: longOrg.orgId,
      );

      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        locales: const [Locale('ar')],
        brightness: Brightness.dark,
        textScale: 2,
        viewport: const Size(840, 1180),
        initialLocation: AppRoutes.adminQueuePoster(queue.queueId),
      );

      expect(find.byKey(const Key('poster_screen')), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      expect(tester.takeException(), isNull);
    },
  );
}
