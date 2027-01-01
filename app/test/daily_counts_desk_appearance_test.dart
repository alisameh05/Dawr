import 'dart:async';

import 'package:dawr/app.dart';
import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/dev/fake_repository_overrides.dart';
import 'package:dawr/features/analytics/analytics.dart';
import 'package:dawr/features/analytics/data/fake_analytics_repository.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/fake_device_permissions.dart';
import 'support/screen_checks.dart';

final class _MutableClock implements Clock {
  _MutableClock(this._now);
  DateTime _now;
  @override
  DateTime now() => _now;
  void advance(Duration by) => _now = _now.add(by);
}

final class _FailingOnceAnalytics implements AnalyticsRepository {
  late AnalyticsRepository _inner;
  bool failNext = false;
  Completer<void>? gate;

  @override
  Future<List<DailyQueueStats>> queryDailyQueueStats({
    required String orgId,
    String? queueId,
    required String startDateCairo,
    required String endDateCairo,
  }) async {
    final currentGate = gate;
    if (currentGate != null) await currentGate.future;
    if (failNext) {
      failNext = false;
      throw const ApiFailure(errorCode: 'service_unavailable');
    }
    return _inner.queryDailyQueueStats(
      orgId: orgId,
      queueId: queueId,
      startDateCairo: startDateCairo,
      endDateCairo: endDateCairo,
    );
  }
}

void main() {
  final base = DateTime.utc(2026, 12, 20, 12);

  FakeAuthRepository staffAuth({
    required String language,
    String orgId = FakeBackend.primaryOrgId,
    List<String> queueIds = const [FakeBackend.primaryQueueId],
  }) => FakeAuthRepository(
    clock: FixedClock(base),
    initialUser: AuthUser(
      uid: FakeBackend.demoStaffUid,
      email: 'staff@example.com',
      emailVerified: true,
      lastAuthAt: base,
    ),
    initialProfile: UserAccount(
      uid: FakeBackend.demoStaffUid,
      role: AccountRole.serviceProvider,
      displayName: 'Nour Hassan',
      language: language,
      orgId: orgId,
      memberRole: MemberRole.staff,
      assignedQueueIds: queueIds,
      hasFcmToken: false,
      createdAt: base,
      updatedAt: base,
    ),
  );

  CallerIdentity adminCaller(String orgId) => CallerIdentity(
    uid: 'admin_$orgId',
    role: CallerRole.serviceProvider,
    displayName: 'Admin',
    emailVerified: true,
    lastAuthAt: base,
  );

  eachScreenVariant(
    'Today counts strip and 2x2 large-text reflow are accessible without overflow',
    (tester, look) async {
      final clock = _MutableClock(base);
      final backend = FakeBackend(clock: clock);
      backend
        ..joinQueue('c1', 'Mona Hassan', FakeBackend.primaryCode)
        ..advanceTicket(
          adminCaller(FakeBackend.primaryOrgId),
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.primaryQueueId,
          action: AdvanceAction.callNext,
          requestId: '00000000-0000-4000-8000-000000002001',
        )
        ..startServing(FakeBackend.primaryQueueId)
        ..complete(FakeBackend.primaryQueueId)
        ..joinQueue('c2', 'Omar Khaled', FakeBackend.primaryCode);

      await look.pump(
        tester,
        clock: clock,
        backend: backend,
        authRepository: staffAuth(language: look.language),
      );
      final m = look.messages;
      final format = PaperPassFormat(look.language);

      await look.expectSound(
        tester,
        shows: [
          m.deskCountWaiting,
          m.deskCountServed,
          m.deskCountMissed,
          m.deskCountCanceled,
          format.count(1),
        ],
        announces: m.queueStatusOpen,
      );

      // At 2x text, counts reflow into 2 rows x 2 columns.
      if (look.textScale >= 1.5) {
        final waitingRect = tester.getRect(
          find.byKey(const Key('desk_count_waiting')),
        );
        final servedRect = tester.getRect(
          find.byKey(const Key('desk_count_served')),
        );
        final missedRect = tester.getRect(
          find.byKey(const Key('desk_count_missed')),
        );
        expect(waitingRect.top, closeTo(servedRect.top, 2));
        expect(missedRect.top, greaterThan(waitingRect.bottom));
      }
    },
  );

  eachScreenVariant(
    'Stale counts retry button meets 48 dp target and layout checks',
    (tester, look) async {
      final clock = _MutableClock(base);
      final backend = FakeBackend(clock: clock);
      final repo = _FailingOnceAnalytics();

      final platform = tester.binding.platformDispatcher;
      platform.localesTestValue = [Locale(look.language)];
      platform.platformBrightnessTestValue = look.brightness;
      platform.textScaleFactorTestValue = look.textScale;
      platform.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 884);
      addTearDown(platform.clearLocalesTestValue);
      addTearDown(platform.clearPlatformBrightnessTestValue);
      addTearDown(platform.clearTextScaleFactorTestValue);
      addTearDown(platform.clearAccessibilityFeaturesTestValue);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fakeRepositoryOverrides(
              includeAuth: false,
              includeAnalytics: false,
            ),
            clockProvider.overrideWithValue(clock),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
            notificationPermissionProvider.overrideWithValue(
              FakeNotificationPermission(),
            ),
            buildInformationProvider.overrideWithValue(
              const BuildInformation(number: 1),
            ),
            fakeBackendProvider.overrideWithValue(backend),
            authRepositoryProvider.overrideWithValue(
              staffAuth(language: look.language),
            ),
            connectivitySourceProvider.overrideWithValue(look.connectivity),
            analyticsRepositoryProvider.overrideWith((ref) {
              repo._inner = FakeAnalyticsRepository(
                backend: backend,
                callerUid: FakeBackend.demoStaffUid,
                callerRole: AccountRole.serviceProvider,
              );
              return repo;
            }),
          ],
          child: const DawrApp(),
        ),
      );
      look.connectivity.online = true;
      await tester.pumpAndSettle();

      // Now fail a subsequent read so DailyCountsReady(isStale: true) renders.
      repo.failNext = true;
      backend.joinQueue('c_stale', 'Guest', FakeBackend.primaryCode);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();

      final retry = find.byKey(const Key('desk_counts_retry'));
      expect(retry, findsOneWidget);
      expect(find.text(look.messages.deskDailyCountsStale), findsOneWidget);
      expect(
        find.text(PaperPassFormat(look.language).count(6)),
        findsOneWidget,
      );
      final retrySize = tester.getSize(retry);
      expect(retrySize.height, greaterThanOrEqualTo(48));
      expect(retrySize.width, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);
    },
  );

  eachScreenVariant(
    'Left-desk banner and daily-reset desk meet accessibility and layout checks',
    (tester, look) async {
      final clock = _MutableClock(DateTime.utc(2026, 12, 20, 21, 50));
      final backend = FakeBackend(clock: clock);
      backend
        ..joinQueue('c1', 'Mona Hassan', FakeBackend.primaryCode)
        ..advanceTicket(
          adminCaller(FakeBackend.primaryOrgId),
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.primaryQueueId,
          action: AdvanceAction.callNext,
          requestId: '00000000-0000-4000-8000-000000002010',
        )
        ..startServing(FakeBackend.primaryQueueId);

      await look.pump(
        tester,
        clock: clock,
        backend: backend,
        authRepository: staffAuth(language: look.language),
      );
      final m = look.messages;

      clock.advance(const Duration(minutes: 15));
      backend.tick();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('desk_left_banner')), findsOneWidget);
      expect(find.text(m.deskLeftDailyReset), findsOneWidget);
      expect(find.text(m.staffActionStartSession), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final language in ['en', 'ar']) {
    for (final (label, orgId, queueId, expectedOrg) in [
      (
        'long venue name',
        'org_registrar',
        'que_registrar',
        language == 'ar'
            ? 'الإدارة المركزية لشؤون التعليم والطلاب للمعاهد والبرامج الدولية'
            : 'Central Office for Student Affairs, International Programs and Institutes',
      ),
      ('single-language venue name', 'org_clinic', 'que_clinic', 'عيادة النيل'),
    ]) {
      testWidgets('daily counts desk handles $label at 2x text ($language)', (
        tester,
      ) async {
        final look = ScreenLook(language, Brightness.light, 2);
        addTearDown(look.connectivity.close);
        final backend = FakeBackend(clock: FixedClock(base));
        final auth = FakeAuthRepository(
          clock: FixedClock(base),
          initialUser: AuthUser(
            uid: 'admin_$orgId',
            email: 'admin@$orgId.example.com',
            emailVerified: true,
            lastAuthAt: base,
          ),
          initialProfile: UserAccount(
            uid: 'admin_$orgId',
            role: AccountRole.serviceProvider,
            displayName: 'Admin',
            language: language,
            orgId: orgId,
            memberRole: MemberRole.admin,
            assignedQueueIds: const [],
            hasFcmToken: false,
            createdAt: base,
            updatedAt: base,
          ),
        );
        await pumpDawrApp(
          tester,
          locales: [Locale(language)],
          textScale: 2,
          clock: FixedClock(base),
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueueDesk(queueId),
        );

        expect(find.text(expectedOrg), findsOneWidget);
        final counts = find.byKey(const Key('desk_daily_counts'));
        if (counts.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            counts,
            150,
            scrollable: find.descendant(
              of: find.byKey(const Key('staff_desk_list')),
              matching: find.byType(Scrollable),
            ),
          );
          await tester.pumpAndSettle();
        }
        expect(counts, findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('desk daily counts handle tablet width ($language)', (
      tester,
    ) async {
      for (final (brightness, textScale) in const [
        (Brightness.light, 1.0),
        (Brightness.dark, 2.0),
      ]) {
        final look = ScreenLook(language, brightness, textScale);
        addTearDown(look.connectivity.close);
        final backend = FakeBackend(clock: FixedClock(base));
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(900, 1200);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        await look.pump(
          tester,
          clock: FixedClock(base),
          backend: backend,
          authRepository: staffAuth(language: language),
        );
        expect(find.byKey(const Key('desk_daily_counts')), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  }
}
