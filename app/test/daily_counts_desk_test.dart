import 'dart:async';

import 'package:dawr/app.dart';
import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/dev/fake_repository_overrides.dart';
import 'package:dawr/features/analytics/analytics.dart';
import 'package:dawr/features/analytics/data/fake_analytics_repository.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/features/queue_ops/queue_ops.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/fake_device_permissions.dart';

final class _MutableClock implements Clock {
  _MutableClock(this._now);
  DateTime _now;

  @override
  DateTime now() => _now;

  void advance(Duration by) => _now = _now.add(by);
}

final class _Connected implements ConnectivitySource {
  const _Connected();

  @override
  Stream<bool> watchOnline() => Stream.value(true);
}

final class _SwitchConnectivity implements ConnectivitySource {
  final _controller = StreamController<bool>.broadcast();
  void emit(bool online) => _controller.add(online);
  Future<void> close() => _controller.close();

  @override
  Stream<bool> watchOnline() => _controller.stream;
}

final class _SpyAnalyticsRepository implements AnalyticsRepository {
  late AnalyticsRepository _inner;
  void bind(AnalyticsRepository inner) => _inner = inner;

  int callCount = 0;
  final queries =
      <
        ({
          String orgId,
          String? queueId,
          String startDateCairo,
          String endDateCairo,
        })
      >[];
  Object? nextError;
  Object? Function(String startDateCairo)? errorForDate;
  Completer<void>? gate;

  @override
  Future<List<DailyQueueStats>> queryDailyQueueStats({
    required String orgId,
    String? queueId,
    required String startDateCairo,
    required String endDateCairo,
  }) async {
    callCount++;
    queries.add((
      orgId: orgId,
      queueId: queueId,
      startDateCairo: startDateCairo,
      endDateCairo: endDateCairo,
    ));
    final pendingGate = gate;
    if (pendingGate != null) {
      await pendingGate.future;
    }
    final error = nextError;
    if (error != null) {
      nextError = null;
      throw error;
    }
    final dateError = errorForDate?.call(startDateCairo);
    if (dateError != null) {
      throw dateError;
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
  final baseNow = DateTime.utc(2026, 12, 20, 12, 0);

  CallerIdentity adminCaller() => CallerIdentity(
    uid: FakeBackend.primaryAdminUid,
    role: CallerRole.serviceProvider,
    displayName: 'Admin',
    emailVerified: true,
    lastAuthAt: baseNow,
  );

  Future<({ProviderContainer container, FakeBackend backend})> pumpDesk(
    WidgetTester tester, {
    String language = 'en',
    MemberRole role = MemberRole.staff,
    Clock? clock,
    ConnectivitySource? connectivity,
    _SpyAnalyticsRepository? spy,
    Stream<OrganizationAndQueues>? orgStream,
    Stream<List<Ticket>>? ticketsStream,
  }) async {
    final effectiveClock = clock ?? FixedClock(baseNow);
    final user = AuthUser(
      uid: role == MemberRole.admin
          ? FakeBackend.primaryAdminUid
          : FakeBackend.demoStaffUid,
      email: 'desk@example.com',
      emailVerified: true,
      lastAuthAt: baseNow,
    );
    final auth = FakeAuthRepository(
      clock: effectiveClock,
      initialUser: user,
      initialProfile: UserAccount(
        uid: user.uid,
        role: AccountRole.serviceProvider,
        displayName: role == MemberRole.admin ? 'Admin' : 'Nour Hassan',
        language: language,
        orgId: FakeBackend.primaryOrgId,
        memberRole: role,
        assignedQueueIds: role == MemberRole.admin
            ? const []
            : const [FakeBackend.primaryQueueId],
        hasFcmToken: false,
        createdAt: baseNow,
        updatedAt: baseNow,
      ),
    );
    addTearDown(auth.dispose);

    final platform = tester.binding.platformDispatcher;
    platform.localesTestValue = [Locale(language)];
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
            includeAnalytics: spy == null,
          ),
          clockProvider.overrideWithValue(effectiveClock),
          preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
          notificationPermissionProvider.overrideWithValue(
            FakeNotificationPermission(),
          ),
          buildInformationProvider.overrideWithValue(
            const BuildInformation(number: 1),
          ),
          authRepositoryProvider.overrideWithValue(auth),
          connectivitySourceProvider.overrideWithValue(
            connectivity ?? const _Connected(),
          ),
          if (orgStream != null)
            organizationAndQueuesProvider(FakeBackend.primaryOrgId)
                .overrideWith((ref) => orgStream),
          if (ticketsStream != null)
            deskTicketsProvider((
              orgId: FakeBackend.primaryOrgId,
              queueId: FakeBackend.primaryQueueId,
              sessionId: 'ses_split',
            )).overrideWith((ref) => ticketsStream),
          if (spy != null)
            analyticsRepositoryProvider.overrideWith((ref) {
              final session = ref.watch(sessionStateProvider);
              final backend = ref.watch(fakeBackendProvider);
              final uid = switch (session) {
                SessionAdmin(:final user) ||
                SessionStaff(:final user) => user.uid,
                _ => null,
              };
              if (uid == null) return null;
              return spy..bind(
                FakeAnalyticsRepository(
                  backend: backend,
                  callerUid: uid,
                  callerRole: AccountRole.serviceProvider,
                ),
              );
            }),
        ],
        child: const DawrApp(),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DawrApp)),
    );
    if (role == MemberRole.admin) {
      await tester.tap(
        find.byKey(const Key('overview_queue_row_que_certificates')),
      );
      await tester.pumpAndSettle();
    }
    return (container: container, backend: container.read(fakeBackendProvider));
  }

  String countValue(WidgetTester tester, String key) {
    final texts = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byKey(Key(key)),
            matching: find.byType(Text),
          ),
        )
        .map((t) => t.data)
        .toList();
    return texts.first!;
  }

  Future<void> waitDebounce(WidgetTester tester) async {
    // Let stream delivery and the snapshot's post-frame callback arm the timer.
    await tester.pumpAndSettle();
    await tester.pump(dailyCountsDebounce + const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
  }

  bool hasBannerLiveRegion(WidgetTester tester) => tester
      .widgetList<Semantics>(
        find.descendant(
          of: find.byKey(const Key('desk_left_banner')),
          matching: find.byType(Semantics),
        ),
      )
      .any((s) => s.properties.liveRegion == true);

  Future<void> waitForLeftBanner(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump();
      if (find.byKey(const Key('desk_left_banner')).evaluate().isNotEmpty) {
        break;
      }
    }
  }

  for (final language in ['en', 'ar']) {
    final m = lookupAppLocalizations(Locale(language));
    final format = PaperPassFormat(language);

    group('Today counts ($language)', () {
      testWidgets(
        'tracks complete, auto-close, miss, cancel, recall, second session and Cairo day change',
        (tester) async {
          final clock = _MutableClock(baseNow);
          final spy = _SpyAnalyticsRepository();
          final app = await pumpDesk(
            tester,
            language: language,
            clock: clock,
            spy: spy,
          );
          final admin = adminCaller();

          // Seeded demo data for today on que_certificates:
          // 5 completed + 1 auto-closed = 6 served, 1 missed, 1 canceled.
          expect(countValue(tester, 'desk_count_waiting'), format.count(0));
          expect(countValue(tester, 'desk_count_served'), format.count(6));
          expect(countValue(tester, 'desk_count_missed'), format.count(1));
          expect(countValue(tester, 'desk_count_canceled'), format.count(1));

          // 1 completed ticket
          final t1 = app.backend.joinQueue('c1', 'C1', FakeBackend.primaryCode);
          app.backend.advanceTicket(
            admin,
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: AdvanceAction.callNext,
            requestId: '00000000-0000-4000-8000-000000001001',
          );
          app.backend.startServing(FakeBackend.primaryQueueId);
          clock.advance(const Duration(minutes: 5));
          app.backend.complete(FakeBackend.primaryQueueId);

          // 1 missed ticket
          final t2 = app.backend.joinQueue('c2', 'C2', FakeBackend.primaryCode);
          app.backend.advanceTicket(
            admin,
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: AdvanceAction.callNext,
            requestId: '00000000-0000-4000-8000-000000001002',
          );
          app.backend.skip(FakeBackend.primaryQueueId);

          // 1 canceled ticket
          final t3 = app.backend.joinQueue('c3', 'C3', FakeBackend.primaryCode);
          app.backend.cancelTicket('c3', t3.ticketId);

          // 1 waiting ticket
          app.backend.joinQueue('c4', 'C4', FakeBackend.primaryCode);

          await waitDebounce(tester);
          expect(countValue(tester, 'desk_count_waiting'), format.count(1));
          expect(countValue(tester, 'desk_count_served'), format.count(7));
          expect(countValue(tester, 'desk_count_missed'), format.count(2));
          expect(countValue(tester, 'desk_count_canceled'), format.count(2));

          // Recall t2 -> missed drops by 1 (back to 1).
          app.backend.recall(t2.ticketId);
          await waitDebounce(tester);
          expect(countValue(tester, 'desk_count_missed'), format.count(1));

          // Start serving t2 and let 4h auto-close run -> served becomes 8 (completed + auto-closed).
          // Advance 1 extra second past recall's microsecond transition guard.
          app.backend.startServing(FakeBackend.primaryQueueId);
          clock.advance(const Duration(hours: 4, seconds: 1));
          app.backend.tick();
          await waitDebounce(tester);
          expect(countValue(tester, 'desk_count_served'), format.count(8));

          // Close & start a second session on the same Cairo day.
          app.backend.transitionQueueStatus(
            admin,
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: QueueTransitionAction.closeCancel,
          );
          app.backend.transitionQueueStatus(
            admin,
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: QueueTransitionAction.open,
          );
          app.backend.joinQueue('c5', 'C5', FakeBackend.primaryCode);
          app.backend.advanceTicket(
            admin,
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: AdvanceAction.callNext,
            requestId: '00000000-0000-4000-8000-000000001003',
          );
          app.backend.startServing(FakeBackend.primaryQueueId);
          clock.advance(const Duration(minutes: 2));
          app.backend.complete(FakeBackend.primaryQueueId);
          await waitDebounce(tester);

          // Same-day cumulative totals: 9 served, 1 missed, 3 canceled (seeded + t3 + c4).
          expect(countValue(tester, 'desk_count_served'), format.count(9));
          expect(countValue(tester, 'desk_count_missed'), format.count(1));
          expect(countValue(tester, 'desk_count_canceled'), format.count(3));
          expect(t1.ticketId, isNotEmpty);

          // Advance past Cairo midnight (2026-12-20 16:07 UTC -> 2026-12-21 00:05 Cairo).
          clock.advance(const Duration(hours: 6));
          app.backend.tick();
          await tester.pump(const Duration(seconds: 1));
          await tester.pumpAndSettle();

          expect(countValue(tester, 'desk_count_waiting'), format.count(0));
          expect(countValue(tester, 'desk_count_served'), format.count(0));
          expect(countValue(tester, 'desk_count_missed'), format.count(0));
          expect(countValue(tester, 'desk_count_canceled'), format.count(0));
          expect(spy.queries.last.startDateCairo, '2026-12-21');
          expect(spy.queries.last.endDateCairo, '2026-12-21');
          expect(spy.queries.last.queueId, FakeBackend.primaryQueueId);
        },
      );

      testWidgets('merges bursts of ticket changes into one API-29 read', (
        tester,
      ) async {
        final spy = _SpyAnalyticsRepository();
        final app = await pumpDesk(tester, language: language, spy: spy);
        expect(spy.callCount, 1);

        // Emit 5 rapid changes back to back without waiting for debounce.
        for (var i = 1; i <= 5; i++) {
          app.backend.joinQueue(
            'burst_$i',
            'Guest $i',
            FakeBackend.primaryCode,
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
        // Still only the initial read before debounce expires.
        expect(spy.callCount, 1);

        await waitDebounce(tester);
        expect(spy.callCount, 2);
        expect(countValue(tester, 'desk_count_waiting'), format.count(5));
      });

      testWidgets(
        'keeps last counts marked outdated after failed read and recovers on retry',
        (tester) async {
          final spy = _SpyAnalyticsRepository();
          final app = await pumpDesk(tester, language: language, spy: spy);

          app.backend.joinQueue('c1', 'C1', FakeBackend.primaryCode);
          app.backend.advanceTicket(
            adminCaller(),
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: AdvanceAction.callNext,
            requestId: '00000000-0000-4000-8000-000000001010',
          );
          app.backend.startServing(FakeBackend.primaryQueueId);
          app.backend.complete(FakeBackend.primaryQueueId);
          await waitDebounce(tester);
          expect(countValue(tester, 'desk_count_served'), format.count(7));

          // Next API-29 read fails: last count (7) stays and is marked outdated.
          spy.nextError = const ApiFailure(errorCode: 'service_unavailable');
          app.backend.joinQueue('c2', 'C2', FakeBackend.primaryCode);
          await waitDebounce(tester);

          expect(countValue(tester, 'desk_count_served'), format.count(7));
          expect(
            find.byKey(const Key('desk_counts_stale_note')),
            findsOneWidget,
          );
          expect(find.text(m.deskDailyCountsStale), findsOneWidget);

          // Retry clears outdated indicator.
          await tester.tap(find.byKey(const Key('desk_counts_retry')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('desk_counts_stale_note')), findsNothing);
          expect(countValue(tester, 'desk_count_served'), format.count(7));
        },
      );
    });

    group('Left the desk messages ($language)', () {
      testWidgets(
        'row 1: Grace expiry shows message once and announces once without auto-calling',
        (tester) async {
          final handle = tester.ensureSemantics();
          final clock = _MutableClock(baseNow);
          final app = await pumpDesk(tester, language: language, clock: clock);
          app.backend.joinQueue('c1', 'Mona', FakeBackend.primaryCode);
          app.backend.joinQueue('c2', 'Omar', FakeBackend.primaryCode);
          app.backend.advanceTicket(
            adminCaller(),
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: AdvanceAction.callNext,
            requestId: '00000000-0000-4000-8000-000000001020',
          );
          await tester.pumpAndSettle();

          clock.advance(const Duration(minutes: 4));
          app.backend.tick();
          // Advance one frame at a time until the banner mounts so we can
          // assert liveRegion is true on its very first frame.
          for (var i = 0; i < 10; i++) {
            await tester.pump();
            if (find
                .byKey(const Key('desk_left_banner'))
                .evaluate()
                .isNotEmpty) {
              break;
            }
          }

          final expected = m.deskLeftGraceExpired(format.identifier('A-001'));
          expect(find.byKey(const Key('desk_left_banner')), findsOneWidget);
          expect(find.text(expected), findsOneWidget);
          // Announced on the first frame.
          final firstFrameLive = tester
              .widgetList<Semantics>(
                find.descendant(
                  of: find.byKey(const Key('desk_left_banner')),
                  matching: find.byType(Semantics),
                ),
              )
              .any((s) => s.properties.liveRegion == true);
          expect(firstFrameLive, isTrue);

          // After settling, liveRegion clears so ticks do not re-announce.
          await tester.pumpAndSettle();
          final settledLive = tester
              .widgetList<Semantics>(
                find.descendant(
                  of: find.byKey(const Key('desk_left_banner')),
                  matching: find.byType(Semantics),
                ),
              )
              .any((s) => s.properties.liveRegion == true);
          expect(settledLive, isFalse);

          // Nobody was called automatically; A-002 stays waiting.
          expect(find.text(m.staffNoActiveTicket), findsOneWidget);
          expect(countValue(tester, 'desk_count_waiting'), format.count(1));
          handle.dispose();
        },
      );

      testWidgets('row 2: Called ticket canceled externally explains it left', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        final app = await pumpDesk(tester, language: language);
        final t1 = app.backend.joinQueue('c1', 'Mona', FakeBackend.primaryCode);
        app.backend.advanceTicket(
          adminCaller(),
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.primaryQueueId,
          action: AdvanceAction.callNext,
          requestId: '00000000-0000-4000-8000-000000001021',
        );
        await tester.pumpAndSettle();

        app.backend.cancelTicket('c1', t1.ticketId);
        await waitForLeftBanner(tester);

        expect(
          find.text(m.deskLeftCalledGone(format.identifier('A-001'))),
          findsOneWidget,
        );
        expect(hasBannerLiveRegion(tester), isTrue);
        await tester.pumpAndSettle();
        expect(hasBannerLiveRegion(tester), isFalse);
        handle.dispose();
      });

      testWidgets('row 3: 4-hour auto-close explains limit and averages note', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        final clock = _MutableClock(baseNow);
        final app = await pumpDesk(tester, language: language, clock: clock);
        app.backend.joinQueue('c1', 'Mona', FakeBackend.primaryCode);
        app.backend.advanceTicket(
          adminCaller(),
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.primaryQueueId,
          action: AdvanceAction.callNext,
          requestId: '00000000-0000-4000-8000-000000001022',
        );
        app.backend.startServing(FakeBackend.primaryQueueId);
        await tester.pumpAndSettle();

        clock.advance(const Duration(hours: 4));
        app.backend.tick();
        await waitForLeftBanner(tester);

        expect(
          find.text(
            m.deskLeftAutoClosed(format.identifier('A-001'), format.count(4)),
          ),
          findsOneWidget,
        );
        expect(hasBannerLiveRegion(tester), isTrue);
        await tester.pumpAndSettle();
        expect(hasBannerLiveRegion(tester), isFalse);
        handle.dispose();
      });

      testWidgets(
        'row 4: Cairo midnight reset shows reset message, Start new session, and no old ticket list',
        (tester) async {
          final handle = tester.ensureSemantics();
          final clock = _MutableClock(DateTime.utc(2026, 12, 20, 21, 50));
          final app = await pumpDesk(tester, language: language, clock: clock);
          app.backend.joinQueue('c1', 'Mona', FakeBackend.primaryCode);
          final t2 = app.backend.joinQueue(
            'c2',
            'Omar',
            FakeBackend.primaryCode,
          );
          app.backend.advanceTicket(
            adminCaller(),
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: AdvanceAction.callNext,
            requestId: '00000000-0000-4000-8000-000000001023',
          );
          app.backend.startServing(FakeBackend.primaryQueueId);
          await tester.pumpAndSettle();

          // Cross Cairo midnight (UTC+2 -> 22:00 UTC is 00:00 Cairo on 2026-12-21).
          clock.advance(const Duration(minutes: 15));
          app.backend.tick();
          await waitForLeftBanner(tester);

          expect(find.text(m.deskLeftDailyReset), findsOneWidget);
          expect(hasBannerLiveRegion(tester), isTrue);
          await tester.pumpAndSettle();
          expect(hasBannerLiveRegion(tester), isFalse);
          expect(find.text(m.staffActionStartSession), findsOneWidget);
          expect(find.byKey(Key('staff_waiting_${t2.ticketId}')), findsNothing);
          expect(find.text('Omar'), findsNothing);
          if (find.text(m.staffNoWaiting).evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              find.text(m.staffNoWaiting),
              150,
              scrollable: find.descendant(
                of: find.byKey(const Key('staff_desk_list')),
                matching: find.byType(Scrollable),
              ),
            );
            await tester.pumpAndSettle();
          }
          expect(find.text(m.staffNoWaiting), findsOneWidget);
          handle.dispose();
        },
      );

      testWidgets(
        'row 5: Serving ticket finished elsewhere says another device without naming anyone',
        (tester) async {
          final handle = tester.ensureSemantics();
          final app = await pumpDesk(tester, language: language);
          app.backend.joinQueue('c1', 'Mona', FakeBackend.primaryCode);
          app.backend.advanceTicket(
            adminCaller(),
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            action: AdvanceAction.callNext,
            requestId: '00000000-0000-4000-8000-000000001024',
          );
          app.backend.startServing(FakeBackend.primaryQueueId);
          await tester.pumpAndSettle();

          app.backend.complete(FakeBackend.primaryQueueId);
          await waitForLeftBanner(tester);

          final text = m.deskLeftFinishedElsewhere(format.identifier('A-001'));
          expect(find.text(text), findsOneWidget);
          expect(hasBannerLiveRegion(tester), isTrue);
          await tester.pumpAndSettle();
          expect(hasBannerLiveRegion(tester), isFalse);
          expect(text.toLowerCase(), isNot(contains('admin')));
          expect(text.toLowerCase(), isNot(contains('staff')));
          handle.dispose();
        },
      );
    });
  }

  testWidgets('re-reads API-29 counts on reconnect', (tester) async {
    final connectivity = _SwitchConnectivity();
    addTearDown(connectivity.close);
    final spy = _SpyAnalyticsRepository();
    await pumpDesk(tester, connectivity: connectivity, spy: spy);
    connectivity.emit(true);
    await tester.pumpAndSettle();
    final before = spy.callCount;

    connectivity.emit(false);
    await tester.pumpAndSettle();
    connectivity.emit(true);
    await waitDebounce(tester);

    expect(spy.callCount, greaterThan(before));
  });

  testWidgets(
    'shows loading placeholders before first API-29 response resolves',
    (tester) async {
      final gate = Completer<void>();
      final spy = _SpyAnalyticsRepository()..gate = gate;
      await pumpDesk(tester, spy: spy);

      expect(find.byKey(const Key('desk_counts_loading')), findsOneWidget);
      expect(countValue(tester, 'desk_count_served'), '—');
      expect(countValue(tester, 'desk_count_missed'), '—');
      expect(countValue(tester, 'desk_count_canceled'), '—');

      gate.complete();
      spy.gate = null;
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('desk_counts_loading')), findsNothing);
      expect(countValue(tester, 'desk_count_served'), '6');
    },
  );

  testWidgets('local Complete does not show left-desk explanation banner', (
    tester,
  ) async {
    final app = await pumpDesk(tester);
    app.backend.joinQueue('c1', 'Mona', FakeBackend.primaryCode);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('staff_primary_action')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('staff_primary_action')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('staff_primary_action')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('desk_left_banner')), findsNothing);
    expect(find.byKey(const Key('staff_notice')), findsOneWidget);
  });

  testWidgets('Admin desk displays today counts for the opened Queue', (
    tester,
  ) async {
    final spy = _SpyAnalyticsRepository();
    await pumpDesk(tester, role: MemberRole.admin, spy: spy);

    expect(find.byKey(const Key('desk_daily_counts')), findsOneWidget);
    expect(spy.queries.last.queueId, FakeBackend.primaryQueueId);
  });

  testWidgets('initial failed API-29 read shows dashes and retries cleanly', (
    tester,
  ) async {
    final spy = _SpyAnalyticsRepository()
      ..nextError = const ApiFailure(errorCode: 'service_unavailable');
    await pumpDesk(tester, spy: spy);

    expect(countValue(tester, 'desk_count_served'), '—');
    expect(countValue(tester, 'desk_count_missed'), '—');
    expect(countValue(tester, 'desk_count_canceled'), '—');
    expect(find.byKey(const Key('desk_counts_retry')), findsOneWidget);

    await tester.tap(find.byKey(const Key('desk_counts_retry')));
    await tester.pumpAndSettle();
    expect(countValue(tester, 'desk_count_served'), '6');
    expect(find.byKey(const Key('desk_counts_retry')), findsNothing);
  });

  testWidgets(
    'API-29 forbidden_org_access keeps the desk live and shows unavailable counts (AIR-154-008)',
    (tester) async {
      final spy = _SpyAnalyticsRepository()
        ..nextError = const ApiFailure(errorCode: 'forbidden_org_access');
      await pumpDesk(tester, spy: spy);

      expect(find.byKey(const Key('staff_primary_action')), findsOneWidget);
      expect(find.byKey(const Key('desk_daily_counts')), findsOneWidget);
      expect(countValue(tester, 'desk_count_served'), '—');
      expect(countValue(tester, 'desk_count_missed'), '—');
      expect(countValue(tester, 'desk_count_canceled'), '—');
      expect(find.byKey(const Key('desk_counts_retry')), findsOneWidget);

      await tester.tap(find.byKey(const Key('desk_counts_retry')));
      await tester.pumpAndSettle();
      expect(countValue(tester, 'desk_count_served'), '6');
      expect(find.byKey(const Key('desk_counts_retry')), findsNothing);
    },
  );

  testWidgets(
    'delayed EV-02 sweep after Cairo midnight still reports daily reset',
    (tester) async {
      final clock = _MutableClock(DateTime.utc(2026, 12, 20, 21, 50));
      final app = await pumpDesk(tester, clock: clock);
      app.backend.joinQueue('c1', 'Mona', FakeBackend.primaryCode);
      app.backend.advanceTicket(
        adminCaller(),
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.callNext,
        requestId: '00000000-0000-4000-8000-000000001050',
      );
      app.backend.startServing(FakeBackend.primaryQueueId);
      await tester.pumpAndSettle();

      // Clock ticks past Cairo midnight BEFORE backend EV-02 sweep closes the Queue.
      clock.advance(const Duration(minutes: 15));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      // Now EV-02 closes the Queue.
      app.backend.tick();
      await tester.pumpAndSettle();

      final m = lookupAppLocalizations(const Locale('en'));
      expect(find.text(m.deskLeftDailyReset), findsOneWidget);
      expect(find.text(m.staffActionStartSession), findsOneWidget);
    },
  );

  testWidgets(
    'local Skip followed by Recall does not suppress later left-desk message',
    (tester) async {
      final clock = _MutableClock(baseNow);
      final app = await pumpDesk(tester, clock: clock);
      final t1 = app.backend.joinQueue('c1', 'Mona', FakeBackend.primaryCode);
      await tester.pumpAndSettle();

      // Call next and locally mark absent (Skip).
      await tester.tap(find.byKey(const Key('staff_primary_action')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('staff_action_absent')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('staff_sheet_confirm')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('desk_left_banner')), findsNothing);

      // Recall the same ticket and let Grace expire externally.
      app.backend.recall(t1.ticketId);
      await tester.pumpAndSettle();
      clock.advance(const Duration(minutes: 4));
      app.backend.tick();
      await tester.pumpAndSettle();

      final m = lookupAppLocalizations(const Locale('en'));
      expect(
        find.text(
          m.deskLeftGraceExpired(
            const PaperPassFormat('en').identifier('A-001'),
          ),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'left-desk banner stays visible and announces when scrolled down (AIR-154-001)',
    (tester) async {
      final handle = tester.ensureSemantics();
      final clock = _MutableClock(baseNow);
      final app = await pumpDesk(tester, clock: clock);
      for (var i = 1; i <= 20; i++) {
        app.backend.joinQueue('w_$i', 'Visitor $i', FakeBackend.primaryCode);
      }
      app.backend.advanceTicket(
        adminCaller(),
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.callNext,
        requestId: '00000000-0000-4000-8000-000000001060',
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('desk_session_card')),
        300,
        scrollable: find.descendant(
          of: find.byKey(const Key('staff_desk_list')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();

      clock.advance(const Duration(minutes: 4));
      app.backend.tick();
      await waitForLeftBanner(tester);

      final m = lookupAppLocalizations(const Locale('en'));
      expect(find.byKey(const Key('desk_left_banner')), findsOneWidget);
      expect(
        find.text(
          m.deskLeftGraceExpired(
            const PaperPassFormat('en').identifier('A-001'),
          ),
        ),
        findsOneWidget,
      );
      expect(hasBannerLiveRegion(tester), isTrue);
      await tester.pumpAndSettle();
      expect(hasBannerLiveRegion(tester), isFalse);
      handle.dispose();
    },
  );

  testWidgets(
    'in-flight read from before midnight never overwrites Today counts (AIR-154-002)',
    (tester) async {
      final clock = _MutableClock(DateTime.utc(2026, 12, 20, 21, 55));
      final gate = Completer<void>();
      final spy = _SpyAnalyticsRepository()..gate = gate;
      await pumpDesk(tester, clock: clock, spy: spy);

      clock.advance(const Duration(minutes: 10));
      spy.gate = null;
      spy.nextError = const ApiFailure(errorCode: 'service_unavailable');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();

      expect(countValue(tester, 'desk_count_served'), '—');
      expect(countValue(tester, 'desk_count_missed'), '—');
      expect(countValue(tester, 'desk_count_canceled'), '—');
    },
  );

  testWidgets(
    'second Grace expiry after recall announces again (AIR-154-003)',
    (tester) async {
      final handle = tester.ensureSemantics();
      final clock = _MutableClock(baseNow);
      final app = await pumpDesk(tester, clock: clock);
      final t1 = app.backend.joinQueue('c1', 'Mona', FakeBackend.primaryCode);
      app.backend.advanceTicket(
        adminCaller(),
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.callNext,
        requestId: '00000000-0000-4000-8000-000000001061',
      );
      await tester.pumpAndSettle();

      clock.advance(const Duration(minutes: 4));
      app.backend.tick();
      await waitForLeftBanner(tester);
      expect(hasBannerLiveRegion(tester), isTrue);
      await tester.pumpAndSettle();
      expect(hasBannerLiveRegion(tester), isFalse);

      app.backend.recall(t1.ticketId);
      await tester.pumpAndSettle();
      clock.advance(const Duration(minutes: 4));
      app.backend.tick();
      await waitForLeftBanner(tester);
      expect(hasBannerLiveRegion(tester), isTrue);
      await tester.pumpAndSettle();
      expect(hasBannerLiveRegion(tester), isFalse);
      handle.dispose();
    },
  );

  testWidgets(
    'early Skip on another device reports marked missed instead of Grace expiry (AIR-154-004)',
    (tester) async {
      final handle = tester.ensureSemantics();
      final clock = _MutableClock(baseNow);
      final app = await pumpDesk(tester, clock: clock);
      app.backend.joinQueue('c1', 'Mona', FakeBackend.primaryCode);
      app.backend.advanceTicket(
        adminCaller(),
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.callNext,
        requestId: '00000000-0000-4000-8000-000000001062',
      );
      await tester.pumpAndSettle();

      clock.advance(const Duration(seconds: 20));
      app.backend.skip(FakeBackend.primaryQueueId);
      await waitForLeftBanner(tester);

      final m = lookupAppLocalizations(const Locale('en'));
      expect(
        find.text(
          m.deskLeftMarkedMissedElsewhere(
            const PaperPassFormat('en').identifier('A-001'),
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          m.deskLeftGraceExpired(
            const PaperPassFormat('en').identifier('A-001'),
          ),
        ),
        findsNothing,
      );
      expect(hasBannerLiveRegion(tester), isTrue);
      await tester.pumpAndSettle();
      expect(hasBannerLiveRegion(tester), isFalse);
      handle.dispose();
    },
  );

  testWidgets(
    'resuming app across Cairo midnight re-reads API-29 for the new day (AIR-154-005)',
    (tester) async {
      final clock = _MutableClock(DateTime.utc(2026, 12, 20, 21, 55));
      final spy = _SpyAnalyticsRepository();
      await pumpDesk(tester, clock: clock, spy: spy);
      expect(spy.queries.last.startDateCairo, '2026-12-20');

      clock.advance(const Duration(minutes: 10));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(spy.queries.last.startDateCairo, '2026-12-21');
      expect(spy.queries.last.endDateCairo, '2026-12-21');
    },
  );

  testWidgets(
    'counts recover when Staff Queue assignment is restored after removal (AIR-154-005)',
    (tester) async {
      final spy = _SpyAnalyticsRepository();
      final app = await pumpDesk(tester, spy: spy);
      expect(find.byKey(const Key('desk_daily_counts')), findsOneWidget);

      app.backend.assignStaffQueues(
        adminCaller(),
        orgId: FakeBackend.primaryOrgId,
        staffUid: FakeBackend.demoStaffUid,
        assignedQueueIds: const [],
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('desk_daily_counts')), findsNothing);

      app.backend.assignStaffQueues(
        adminCaller(),
        orgId: FakeBackend.primaryOrgId,
        staffUid: FakeBackend.demoStaffUid,
        assignedQueueIds: const [FakeBackend.primaryQueueId],
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('desk_daily_counts')), findsOneWidget);
      expect(countValue(tester, 'desk_count_served'), '6');
    },
  );

  testWidgets(
    'left-desk banner stays visible when another device finishes A and calls B together (AIR-154-006)',
    (tester) async {
      final handle = tester.ensureSemantics();
      final app = await pumpDesk(tester);
      app.backend.joinQueue('c1', 'Mona', FakeBackend.primaryCode);
      app.backend.joinQueue('c2', 'Omar', FakeBackend.primaryCode);
      app.backend.advanceTicket(
        adminCaller(),
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.callNext,
        requestId: '00000000-0000-4000-8000-000000001063',
      );
      app.backend.startServing(FakeBackend.primaryQueueId);
      await tester.pumpAndSettle();

      // Finish A-001 and call A-002 with no pump between them.
      app.backend.complete(FakeBackend.primaryQueueId);
      app.backend.advanceTicket(
        adminCaller(),
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.callNext,
        requestId: '00000000-0000-4000-8000-000000001064',
      );
      await waitForLeftBanner(tester);

      final m = lookupAppLocalizations(const Locale('en'));
      final expected = m.deskLeftFinishedElsewhere(
        const PaperPassFormat('en').identifier('A-001'),
      );
      expect(find.text(expected), findsOneWidget);
      expect(hasBannerLiveRegion(tester), isTrue);

      await tester.pumpAndSettle();
      // A-002 is now active, and the explanation for A-001 remains visible
      // without re-announcing.
      expect(find.text(expected), findsOneWidget);
      expect(hasBannerLiveRegion(tester), isFalse);
      handle.dispose();
    },
  );

  testWidgets(
    'normal close after a missed Cairo midnight reset is not reported as daily reset (AIR-154-007)',
    (tester) async {
      final clock = _MutableClock(DateTime.utc(2026, 12, 20, 21, 50));
      final app = await pumpDesk(tester, clock: clock);
      await tester.pumpAndSettle();

      // Cross Cairo midnight, reset yesterday's session and start today's
      // session before this device sees the Closed state.
      clock.advance(const Duration(minutes: 15));
      app.backend.runDailyReset();
      app.backend.setQueueStatus(FakeBackend.primaryQueueId, QueueStatus.open);
      await tester.pumpAndSettle();

      // Now close today's session normally.
      app.backend.transitionQueueStatus(
        adminCaller(),
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.closeCancel,
      );
      await tester.pumpAndSettle();

      final m = lookupAppLocalizations(const Locale('en'));
      expect(find.text(m.deskLeftDailyReset), findsNothing);
    },
  );

  testWidgets(
    'slow Staff phone clock at Cairo midnight keeps desk live and recovers after midnight (AIR-154-008)',
    (tester) async {
      final clock = _MutableClock(DateTime.utc(2026, 12, 20, 21, 55));
      final spy = _SpyAnalyticsRepository()
        ..errorForDate = (date) => date == '2026-12-20'
            ? const ApiFailure(errorCode: 'forbidden_org_access')
            : null;
      await pumpDesk(tester, clock: clock, spy: spy);

      expect(find.byKey(const Key('staff_primary_action')), findsOneWidget);
      expect(find.byKey(const Key('desk_daily_counts')), findsOneWidget);
      expect(countValue(tester, 'desk_count_served'), '—');
      expect(find.byKey(const Key('desk_counts_retry')), findsOneWidget);

      clock.advance(const Duration(minutes: 10));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(spy.queries.last.startDateCairo, '2026-12-21');
      expect(find.byKey(const Key('desk_counts_retry')), findsNothing);
      expect(countValue(tester, 'desk_count_served'), '0');
    },
  );

  testWidgets(
    'Queue closing before Ticket list updates still reports Grace expiry once (AIR-154-009)',
    (tester) async {
      final handle = tester.ensureSemantics();
      final clock = _MutableClock(baseNow);
      final orgController = StreamController<OrganizationAndQueues>.broadcast();
      final ticketsController = StreamController<List<Ticket>>.broadcast();
      addTearDown(orgController.close);
      addTearDown(ticketsController.close);

      final org = Organization(
        orgId: FakeBackend.primaryOrgId,
        nameAr: 'مركز',
        nameEn: 'Center',
        category: OrganizationCategory.values.first,
        adminUid: FakeBackend.primaryAdminUid,
        activeQueueCount: 1,
        staffCount: 1,
        createdAt: baseNow,
        updatedAt: baseNow,
      );
      QueueConfig queue(QueueStatus status) => QueueConfig(
        queueId: FakeBackend.primaryQueueId,
        orgId: FakeBackend.primaryOrgId,
        nameAr: 'شباك',
        nameEn: 'Desk',
        prefix: 'A',
        fallbackCode: FakeBackend.primaryCode,
        qrUrl: 'https://dawr.app/q/${FakeBackend.primaryCode}',
        status: status,
        archived: false,
        defaultServiceMinutes: 5,
        alertThreshold: 3,
        graceTimerMinutes: 3,
        capacityCap: null,
        effectiveAvgServiceMinutes: 5,
        currentSessionId: 'ses_split',
        createdAt: baseNow,
        updatedAt: clock.now(),
      );
      final called = Ticket(
        ticketId: 'tkt_split',
        queueId: FakeBackend.primaryQueueId,
        orgId: FakeBackend.primaryOrgId,
        sessionId: 'ses_split',
        orgNameAr: 'مركز',
        orgNameEn: 'Center',
        queueNameAr: 'شباك',
        queueNameEn: 'Desk',
        ticketNumber: 'A-001',
        sequenceNumber: 1,
        isWalkIn: false,
        customerUid: 'cust_1',
        displayLabel: 'Mona',
        status: TicketStatus.called,
        joinedAt: baseNow.subtract(const Duration(minutes: 5)),
        calledAt: baseNow,
        graceExpiresAt: baseNow.add(const Duration(minutes: 3)),
      );
      final missed = Ticket(
        ticketId: 'tkt_split',
        queueId: FakeBackend.primaryQueueId,
        orgId: FakeBackend.primaryOrgId,
        sessionId: 'ses_split',
        orgNameAr: 'مركز',
        orgNameEn: 'Center',
        queueNameAr: 'شباك',
        queueNameEn: 'Desk',
        ticketNumber: 'A-001',
        sequenceNumber: 1,
        isWalkIn: false,
        customerUid: 'cust_1',
        displayLabel: 'Mona',
        status: TicketStatus.missed,
        joinedAt: baseNow.subtract(const Duration(minutes: 5)),
        calledAt: baseNow,
        graceExpiresAt: baseNow.add(const Duration(minutes: 3)),
        finalizedAt: baseNow.add(const Duration(minutes: 3)),
      );

      await pumpDesk(
        tester,
        clock: clock,
        orgStream: orgController.stream,
        ticketsStream: ticketsController.stream,
      );
      orgController.add(
        OrganizationAndQueues(
          organization: org,
          queues: [queue(QueueStatus.open)],
        ),
      );
      await tester.pumpAndSettle();
      expect(ticketsController.hasListener, isTrue);
      ticketsController.add([called]);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('staff_active_ticket')), findsOneWidget);

      // Queue closes at least one frame before the Ticket stream updates.
      clock.advance(const Duration(minutes: 4));
      orgController.add(
        OrganizationAndQueues(
          organization: org,
          queues: [queue(QueueStatus.closed)],
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('desk_left_banner')), findsNothing);

      // Now the Ticket stream reports A-001 as Missed.
      ticketsController.add([missed]);
      await waitForLeftBanner(tester);

      final m = lookupAppLocalizations(const Locale('en'));
      expect(
        find.text(
          m.deskLeftGraceExpired(
            const PaperPassFormat('en').identifier('A-001'),
          ),
        ),
        findsOneWidget,
      );
      expect(hasBannerLiveRegion(tester), isTrue);
      await tester.pumpAndSettle();
      expect(hasBannerLiveRegion(tester), isFalse);
      handle.dispose();
    },
  );

  testWidgets(
    'daily reset closing before Ticket list updates keeps only the reset message (AIR-154-009)',
    (tester) async {
      final clock = _MutableClock(DateTime.utc(2026, 12, 20, 21, 55));
      final orgController = StreamController<OrganizationAndQueues>.broadcast();
      final ticketsController = StreamController<List<Ticket>>.broadcast();
      addTearDown(orgController.close);
      addTearDown(ticketsController.close);

      final org = Organization(
        orgId: FakeBackend.primaryOrgId,
        nameAr: 'مركز',
        nameEn: 'Center',
        category: OrganizationCategory.values.first,
        adminUid: FakeBackend.primaryAdminUid,
        activeQueueCount: 1,
        staffCount: 1,
        createdAt: clock.now(),
        updatedAt: clock.now(),
      );
      QueueConfig queue(QueueStatus status) => QueueConfig(
        queueId: FakeBackend.primaryQueueId,
        orgId: FakeBackend.primaryOrgId,
        nameAr: 'شباك',
        nameEn: 'Desk',
        prefix: 'A',
        fallbackCode: FakeBackend.primaryCode,
        qrUrl: 'https://dawr.app/q/${FakeBackend.primaryCode}',
        status: status,
        archived: false,
        defaultServiceMinutes: 5,
        alertThreshold: 3,
        graceTimerMinutes: 3,
        capacityCap: null,
        effectiveAvgServiceMinutes: 5,
        currentSessionId: 'ses_split',
        createdAt: clock.now(),
        updatedAt: clock.now(),
      );
      final serving = Ticket(
        ticketId: 'tkt_reset',
        queueId: FakeBackend.primaryQueueId,
        orgId: FakeBackend.primaryOrgId,
        sessionId: 'ses_split',
        orgNameAr: 'مركز',
        orgNameEn: 'Center',
        queueNameAr: 'شباك',
        queueNameEn: 'Desk',
        ticketNumber: 'A-001',
        sequenceNumber: 1,
        isWalkIn: false,
        customerUid: 'cust_1',
        displayLabel: 'Mona',
        status: TicketStatus.serving,
        joinedAt: clock.now().subtract(const Duration(minutes: 10)),
        calledAt: clock.now().subtract(const Duration(minutes: 8)),
        servingStartedAt: clock.now().subtract(const Duration(minutes: 5)),
      );

      await pumpDesk(
        tester,
        clock: clock,
        orgStream: orgController.stream,
        ticketsStream: ticketsController.stream,
      );
      orgController.add(
        OrganizationAndQueues(
          organization: org,
          queues: [queue(QueueStatus.open)],
        ),
      );
      await tester.pumpAndSettle();
      expect(ticketsController.hasListener, isTrue);
      ticketsController.add([serving]);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('staff_active_ticket')), findsOneWidget);

      clock.advance(const Duration(minutes: 10));
      orgController.add(
        OrganizationAndQueues(
          organization: org,
          queues: [queue(QueueStatus.closed)],
        ),
      );
      await tester.pumpAndSettle();
      final m = lookupAppLocalizations(const Locale('en'));
      expect(find.text(m.deskLeftDailyReset), findsOneWidget);

      ticketsController.add(const []);
      await tester.pumpAndSettle();
      expect(find.text(m.deskLeftDailyReset), findsOneWidget);
      expect(
        find.text(
          m.deskLeftFinishedElsewhere(
            const PaperPassFormat('en').identifier('A-001'),
          ),
        ),
        findsNothing,
      );
    },
  );

  testWidgets(
    'slow phone clock sees daily reset once when server closes Queue past Cairo midnight (AIR-154-010)',
    (tester) async {
      final handle = tester.ensureSemantics();
      final clock = _MutableClock(DateTime.utc(2026, 12, 20, 21, 55));
      final orgController = StreamController<OrganizationAndQueues>.broadcast();
      final ticketsController = StreamController<List<Ticket>>.broadcast();
      addTearDown(orgController.close);
      addTearDown(ticketsController.close);

      final org = Organization(
        orgId: FakeBackend.primaryOrgId,
        nameAr: 'مركز',
        nameEn: 'Center',
        category: OrganizationCategory.values.first,
        adminUid: FakeBackend.primaryAdminUid,
        activeQueueCount: 1,
        staffCount: 1,
        createdAt: clock.now(),
        updatedAt: clock.now(),
      );
      QueueConfig queue(QueueStatus status, {required DateTime updatedAt}) =>
          QueueConfig(
            queueId: FakeBackend.primaryQueueId,
            orgId: FakeBackend.primaryOrgId,
            nameAr: 'شباك',
            nameEn: 'Desk',
            prefix: 'A',
            fallbackCode: FakeBackend.primaryCode,
            qrUrl: 'https://dawr.app/q/${FakeBackend.primaryCode}',
            status: status,
            archived: false,
            defaultServiceMinutes: 5,
            alertThreshold: 3,
            graceTimerMinutes: 3,
            capacityCap: null,
            effectiveAvgServiceMinutes: 5,
            currentSessionId: 'ses_split',
            createdAt: clock.now(),
            updatedAt: updatedAt,
          );
      final serving = Ticket(
        ticketId: 'tkt_slow_reset',
        queueId: FakeBackend.primaryQueueId,
        orgId: FakeBackend.primaryOrgId,
        sessionId: 'ses_split',
        orgNameAr: 'مركز',
        orgNameEn: 'Center',
        queueNameAr: 'شباك',
        queueNameEn: 'Desk',
        ticketNumber: 'A-001',
        sequenceNumber: 1,
        isWalkIn: false,
        customerUid: 'cust_1',
        displayLabel: 'Mona',
        status: TicketStatus.serving,
        joinedAt: clock.now().subtract(const Duration(minutes: 10)),
        calledAt: clock.now().subtract(const Duration(minutes: 8)),
        servingStartedAt: clock.now().subtract(const Duration(minutes: 5)),
      );

      await pumpDesk(
        tester,
        clock: clock,
        orgStream: orgController.stream,
        ticketsStream: ticketsController.stream,
      );
      orgController.add(
        OrganizationAndQueues(
          organization: org,
          queues: [queue(QueueStatus.open, updatedAt: clock.now())],
        ),
      );
      await tester.pumpAndSettle();
      expect(ticketsController.hasListener, isTrue);
      ticketsController.add([serving]);
      await tester.pumpAndSettle();

      // Server closes at 00:01 Cairo while phone clock is still 23:55 Cairo.
      orgController.add(
        OrganizationAndQueues(
          organization: org,
          queues: [
            queue(
              QueueStatus.closed,
              updatedAt: DateTime.utc(2026, 12, 20, 22, 1),
            ),
          ],
        ),
      );
      ticketsController.add(const []);
      await waitForLeftBanner(tester);

      final m = lookupAppLocalizations(const Locale('en'));
      expect(find.text(m.deskLeftDailyReset), findsOneWidget);
      expect(hasBannerLiveRegion(tester), isTrue);
      await tester.pumpAndSettle();
      expect(hasBannerLiveRegion(tester), isFalse);

      // Phone clock later catches up past Cairo midnight: no duplicate announce.
      clock.advance(const Duration(minutes: 10));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text(m.deskLeftDailyReset), findsOneWidget);
      expect(hasBannerLiveRegion(tester), isFalse);
      handle.dispose();
    },
  );
}
