import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/data/fake_startup_config_repository.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/snapshot_repository.dart';
import 'support/variants.dart';

const _statusBar = 24.0;
const _phone = Size(360, 640);
const _smallPhone = Size(320, 568);

/// Noon local time in any time zone. "12:00 PM" wraps to the most lines.
final _longestTime = DateTime(2026, 12, 20, 12).toUtc();
const _offlineKey = Key('offline_banner');

final _offline = find.byKey(_offlineKey);
final _alert = find.byWidgetPredicate(
  (widget) => widget is StatusBanner && widget.key != _offlineKey,
);

void main() {
  setUpAll(loadDawrFonts);

  eachVariant('The offline message is readable below the status bar', (
    tester,
    look,
  ) async {
    _showStatusBar(tester);
    final connectivity = _connectivity();
    // A signed-in Customer has synced, which makes the message its longest.
    await look.pump(
      tester,
      user: 'customer',
      connectivity: connectivity,
      initialLocation: AppRoutes.settings,
      viewport: _phone,
      time: _longestTime,
    );
    await _setOnline(tester, connectivity, false);
    final text = find.descendant(of: _offline, matching: find.byType(Text));
    expect(
      tester.widget<Text>(text).data,
      contains(look.pick(en: 'Last synced at', ar: 'آخر مزامنة')),
    );

    for (final size in [_phone, _smallPhone]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      final visible = _viewport(tester, _offline);
      final message = tester.getRect(text);
      expect(
        message.top >= visible.top && message.bottom <= visible.bottom,
        isTrue,
        reason: 'at $size the text is $message and only $visible shows',
      );
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: text, matching: find.byType(RichText)),
      );
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(tester.getRect(_offline).top, _statusBar);
    }
  });

  eachVariant('Both banners leave room for the navigation bar', (
    tester,
    look,
  ) async {
    _showStatusBar(tester);
    final connectivity = _connectivity();
    final backend = await look.pump(
      tester,
      user: 'customer',
      connectivity: connectivity,
      viewport: _smallPhone,
      time: _longestTime,
    );
    await _call(tester, backend, variantCustomer);
    await _setOnline(tester, connectivity, false);
    expect(_offline, findsOneWidget);
    expect(_alert, findsOneWidget);
    // An overflow would fail the variant.
    expect(
      tester.getRect(find.byType(DawrNavigationBar)).top,
      greaterThanOrEqualTo(_viewport(tester, _alert).bottom),
    );
  });

  eachVariant('The offline banner takes the status bar inset once', (
    tester,
    look,
  ) async {
    _showStatusBar(tester);
    final connectivity = _connectivity();
    await look.pump(
      tester,
      user: 'customer',
      connectivity: connectivity,
      initialLocation: AppRoutes.settings,
      viewport: _phone,
    );
    _expectPage(tester, top: 0, inset: _statusBar);

    await _setOnline(tester, connectivity, false);
    expect(
      tester.getSize(find.byType(Scaffold)).height,
      greaterThanOrEqualTo(_phone.height * .45),
    );
    _expectPage(tester, top: _viewport(tester, _offline).bottom);

    await _setOnline(tester, connectivity, true);
    expect(_offline, findsNothing);
    _expectPage(tester, top: 0, inset: _statusBar);
  });

  eachVariant('A turn alert takes the status bar inset once', (
    tester,
    look,
  ) async {
    _showStatusBar(tester);
    final connectivity = _connectivity();
    final backend = await look.pump(
      tester,
      user: 'customer',
      connectivity: connectivity,
      initialLocation: AppRoutes.settings,
      viewport: _phone,
    );
    await _call(tester, backend, variantCustomer);
    var alert = _viewport(tester, _alert);
    expect(alert.top, _statusBar);
    _expectPage(tester, top: alert.bottom);

    await _setOnline(tester, connectivity, false);
    alert = _viewport(tester, _alert);
    expect(alert.top, _viewport(tester, _offline).bottom);
    _expectPage(tester, top: alert.bottom);

    await _setOnline(tester, connectivity, true);
    await _expireAlerts(tester);
    _expectPage(tester, top: 0, inset: _statusBar);
  });

  const blocked = StartupConfig(
    maintenanceEnabled: false,
    maintenanceMessageAr: 'نجري صيانة قصيرة الآن وسنعود بعد دقائق.',
    maintenanceMessageEn: 'We are doing quick maintenance.',
    minSupportedBuildNumber: 4,
    updateDownloadUrl: 'https://github.com/alisameh05/Dawr/releases/latest',
  );
  final maintenance = StartupConfig(
    maintenanceEnabled: true,
    maintenanceMessageAr: blocked.maintenanceMessageAr,
    maintenanceMessageEn: blocked.maintenanceMessageEn,
    minSupportedBuildNumber: 1,
    updateDownloadUrl: blocked.updateDownloadUrl,
  );
  for (final (name, screen, config) in [
    ('launch', LaunchScreen, null),
    ('maintenance', MaintenanceScreen, maintenance),
    ('update required', UpdateRequiredScreen, blocked),
  ]) {
    eachVariant('The $name screen takes the status bar inset once', (
      tester,
      look,
    ) async {
      _showStatusBar(tester);
      final connectivity = _connectivity();
      await pumpDawrApp(
        tester,
        connectivity: connectivity,
        // Never answering keeps an allowed app on the launch screen.
        authRepository: PendingAuthRepository(),
        startupConfig: config == null
            ? null
            : FakeStartupConfigRepository(activated: config),
        locales: [Locale(look.language)],
        brightness: look.brightness,
        textScale: look.textScale,
        viewport: _phone,
      );
      expect(find.byType(screen), findsOneWidget);
      double inset() =>
          MediaQuery.paddingOf(tester.element(find.byType(Scaffold))).top;
      expect(inset(), _statusBar);

      await _setOnline(tester, connectivity, false);
      expect(_offline, findsOneWidget);
      expect(inset(), 0);
    });
  }

  eachVariant('Offline is one live region, announced once', (
    tester,
    look,
  ) async {
    _showStatusBar(tester);
    final connectivity = _connectivity();
    await look.pump(
      tester,
      user: 'customer',
      connectivity: connectivity,
      initialLocation: AppRoutes.settings,
      viewport: _phone,
    );
    await _setOnline(tester, connectivity, false);
    final message = tester
        .widget<Text>(
          find.descendant(of: _offline, matching: find.byType(Text)),
        )
        .data;
    final live = find.semantics.byPredicate(
      (node) => node.getSemanticsData().flagsCollection.isLiveRegion,
    );
    expect(live, findsOne);
    final node = live.evaluate().single;
    expect(node.label, message);

    // A resize rebuilds, and a route's modal barrier must not hide the banner.
    tester.view.physicalSize = const Size(360, 641);
    await pushDawrScreen(tester, const Scaffold());
    expect(live, findsOne);
    expect(live.evaluate().single.id, node.id);
  });

  eachVariant('Banners and sign-in never remount the page', (
    tester,
    look,
  ) async {
    _showStatusBar(tester);
    final connectivity = _connectivity();
    final backend = await look.pump(
      tester,
      connectivity: connectivity,
      viewport: _phone,
    );
    NavigatorState navigator() =>
        tester.state<NavigatorState>(find.byType(Navigator).first);
    final root = navigator();
    final auth = ProviderScope.containerOf(root.context)
        .read(authRepositoryProvider);
    await auth.signInWithGoogle();
    await auth.registerUser(
      role: AccountRole.customer,
      displayName: 'Nour',
      language: look.language,
    );
    await tester.pumpAndSettle();
    expect(navigator(), same(root));

    final uid = auth.currentUser!.uid;
    backend.joinQueue(uid, 'Nour', FakeBackend.primaryCode);
    await tester.pumpAndSettle();
    await _expireAlerts(tester);
    await tapVisible(
      tester,
      find.text(look.pick(en: 'Enter code', ar: 'أدخل الرمز')),
    );
    await tester.enterText(find.byType(TextField), 'AB2');
    final field = tester.state(find.byType(EditableText));
    void expectKept() {
      expect(navigator(), same(root));
      expect(tester.state(find.byType(EditableText)), same(field));
      expect(find.widgetWithText(TextField, 'AB2'), findsOneWidget);
    }

    await _setOnline(tester, connectivity, false);
    expectKept();
    await _setOnline(tester, connectivity, true);
    expectKept();
    backend.callNext(FakeBackend.primaryQueueId);
    await tester.pumpAndSettle();
    expect(_alert, findsOneWidget);
    expectKept();
    await _expireAlerts(tester);
    expectKept();
  });

  testWidgets('Signing out clears a visible turn alert at once', (
    tester,
  ) async {
    const look = Look('en', Brightness.light, 1);
    final backend = await look.pump(tester, user: 'customer');
    await _call(tester, backend, variantCustomer);
    await ProviderScope.containerOf(
      tester.element(find.byType(Navigator).first),
    ).read(authRepositoryProvider).signOut();
    await tester.pump();
    await tester.pump();
    expect(_alert, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

void _showStatusBar(WidgetTester tester) {
  tester.view.padding = const FakeViewPadding(top: _statusBar);
  tester.view.viewPadding = const FakeViewPadding(top: _statusBar);
  addTearDown(tester.view.resetPadding);
  addTearDown(tester.view.resetViewPadding);
}

TestConnectivity _connectivity() {
  final connectivity = TestConnectivity();
  addTearDown(connectivity.close);
  return connectivity;
}

Future<void> _setOnline(
  WidgetTester tester,
  TestConnectivity connectivity,
  bool online,
) async {
  connectivity.online = online;
  await tester.pumpAndSettle();
}

/// Joins the Queue as [uid] and calls them, which raises a turn alert.
Future<void> _call(WidgetTester tester, FakeBackend backend, String uid) async {
  final ticket = backend.joinQueue(uid, 'Nour', FakeBackend.primaryCode);
  backend.callNext(ticket.queueId);
  await tester.pumpAndSettle();
  expect(_alert, findsOneWidget);
}

Future<void> _expireAlerts(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 6));
  await tester.pumpAndSettle();
  expect(_alert, findsNothing);
}

/// The part of [banner] that shows, which its scroll view may cut.
Rect _viewport(WidgetTester tester, Finder banner) => tester.getRect(
  find.ancestor(of: banner, matching: find.byType(SingleChildScrollView)).first,
);

/// The page's AppBar starts at [top] and its toolbar [inset] below that.
void _expectPage(WidgetTester tester, {required double top, double inset = 0}) {
  final appBar = find.byType(AppBar);
  final toolbar = find.descendant(
    of: appBar,
    matching: find.byType(NavigationToolbar),
  );
  expect(tester.getRect(appBar).top, moreOrLessEquals(top), reason: 'AppBar');
  expect(
    tester.getRect(toolbar).top - tester.getRect(appBar).top,
    moreOrLessEquals(inset),
    reason: 'status bar inset inside the AppBar',
  );
}
