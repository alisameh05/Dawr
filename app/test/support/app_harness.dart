import 'dart:async';

import 'package:dawr/app.dart';
import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/dev/fake_repository_overrides.dart';
import 'package:dawr/features/analytics/analytics.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/customer_ticket.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/features/queue_ops/queue_ops.dart';
import 'package:dawr/features/reviews/reviews.dart';
import 'package:dawr/routing/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_device_permissions.dart';

final class FixedClock implements Clock {
  FixedClock(this.time);

  DateTime time;

  @override
  DateTime now() => time;
}

final class MemoryPreferences implements PreferencesStore {
  MemoryPreferences([Map<String, String> initial = const {}])
    : _values = Map.of(initial);

  final Map<String, String> _values;

  /// Everything on the device, to check what is kept.
  Map<String, String> get values => Map.unmodifiable(_values);

  @override
  Future<String?> readString(String key) async => _values[key];

  @override
  Future<void> writeString(String key, String? value) async {
    if (value == null) {
      _values.remove(key);
    } else {
      _values[key] = value;
    }
  }
}

/// Loads the fonts the app ships. The default test font is much wider, so text
/// wraps to more lines than on a phone.
Future<void> loadDawrFonts() async {
  for (final (family, file) in [
    (PaperPassTypography.latinFont, 'assets/fonts/PlusJakartaSans.ttf'),
    (PaperPassTypography.arabicFont, 'assets/fonts/Alexandria.ttf'),
    ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
  ]) {
    await (FontLoader(family)..addFont(rootBundle.load(file))).load();
  }
}

/// Pass [backend] when a fake built outside the app, such as an
/// [authRepository] that deletes accounts, has to share the app's Queues.
Future<void> pumpDawrApp(
  WidgetTester tester, {
  Clock? clock,
  ConnectivitySource? connectivity,
  ChimePlayer? chime,
  PreferencesStore? preferences,
  BuildInformation build = const BuildInformation(number: 1),
  StartupConfigRepository? startupConfig,
  ExternalLinkLauncher? linkLauncher,
  NotificationPermission? notificationPermission,
  PushMessagingAdapter? pushMessagingAdapter,
  DeviceSettingsOpener? deviceSettings,
  CameraPermission? cameraPermission,
  QrScannerAdapter Function()? qrScannerFactory,
  FileExportAdapter? fileExportAdapter,
  AuthRepository? authRepository,
  FakeBackend? backend,
  CustomerTicketRepository? customerRepository,
  CustomerTicketRepository? Function(Ref ref)? customerRepositoryFor,
  ReviewRepository? reviewRepository,
  ReviewRepository? Function(Ref ref)? reviewRepositoryFor,
  OrganizationRepository? Function(Ref ref)? organizationRepositoryFor,
  QueueOpsRepository? Function(Ref ref)? queueOpsRepositoryFor,
  AnalyticsRepository? Function(Ref ref)? analyticsRepositoryFor,
  String? initialLocation,
  List<Locale> locales = const [Locale('en')],
  Brightness brightness = Brightness.light,
  double textScale = 1,
  bool reduceMotion = true,
  bool settle = true,
  Size viewport = const Size(390, 884),
  Widget app = const DawrApp(),
}) async {
  final platform = tester.binding.platformDispatcher;
  platform.localesTestValue = locales;
  platform.platformBrightnessTestValue = brightness;
  platform.textScaleFactorTestValue = textScale;
  platform.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(
    disableAnimations: reduceMotion,
  );
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = viewport;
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
          includeAuth: authRepository == null,
          includeStartupConfig: startupConfig == null,
          includeOrganization: organizationRepositoryFor == null,
          includeQueueOps: queueOpsRepositoryFor == null,
          includeAnalytics: analyticsRepositoryFor == null,
          includeCustomerTicket:
              customerRepository == null && customerRepositoryFor == null,
          includeReview:
              reviewRepository == null && reviewRepositoryFor == null,
        ),
        clockProvider.overrideWithValue(
          clock ?? FixedClock(DateTime.utc(2026)),
        ),
        preferencesStoreProvider.overrideWithValue(
          preferences ?? MemoryPreferences(),
        ),
        connectivitySourceProvider.overrideWithValue(
          connectivity ?? const _Connected(),
        ),
        chimePlayerProvider.overrideWithValue(chime ?? const _SilentChime()),
        buildInformationProvider.overrideWithValue(build),
        // No test reaches the plugin. Granted keeps the explanation away.
        notificationPermissionProvider.overrideWithValue(
          notificationPermission ?? FakeNotificationPermission(),
        ),
        if (pushMessagingAdapter != null)
          pushMessagingAdapterProvider.overrideWithValue(pushMessagingAdapter),
        deviceSettingsOpenerProvider.overrideWithValue(
          deviceSettings ?? FakeDeviceSettings(),
        ),
        cameraPermissionProvider.overrideWithValue(
          cameraPermission ?? FakeCameraPermission(),
        ),
        qrScannerFactoryProvider.overrideWithValue(
          qrScannerFactory ?? FakeQrScanner.new,
        ),
        fileExportAdapterProvider.overrideWithValue(
          fileExportAdapter ?? FakeFileExportAdapter(),
        ),
        if (startupConfig != null)
          startupConfigRepositoryProvider.overrideWithValue(startupConfig),
        if (linkLauncher != null)
          externalLinkLauncherProvider.overrideWithValue(linkLauncher),
        if (authRepository != null)
          authRepositoryProvider.overrideWithValue(authRepository),
        if (backend != null) fakeBackendProvider.overrideWithValue(backend),
        if (customerRepository != null)
          customerTicketRepositoryProvider.overrideWithValue(
            customerRepository,
          ),
        if (customerRepositoryFor != null)
          customerTicketRepositoryProvider.overrideWith(customerRepositoryFor),
        if (reviewRepository != null)
          reviewRepositoryProvider.overrideWithValue(reviewRepository),
        if (reviewRepositoryFor != null)
          reviewRepositoryProvider.overrideWith(reviewRepositoryFor),
        if (organizationRepositoryFor != null)
          organizationRepositoryProvider.overrideWith(
            organizationRepositoryFor,
          ),
        if (queueOpsRepositoryFor != null)
          queueOpsRepositoryProvider.overrideWith(queueOpsRepositoryFor),
        if (analyticsRepositoryFor != null)
          analyticsRepositoryProvider.overrideWith(analyticsRepositoryFor),
        if (initialLocation != null)
          initialRouteProvider.overrideWithValue(initialLocation),
      ],
      child: app,
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

final class _Connected implements ConnectivitySource {
  const _Connected();

  @override
  Stream<bool> watchOnline() => Stream.value(true);
}

final class _SilentChime implements ChimePlayer {
  const _SilentChime();

  @override
  Future<void> play(String eventId) async {}
}

/// The text input of the shared field labeled [label].
Finder findField(String label) => find.descendant(
  of: find.widgetWithText(DawrTextField, label),
  matching: find.byType(TextField),
);

/// Taps [target], scrolling to it first.
Future<void> tapVisible(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// Opens a test screen under the real app's theme, locale and provider scope.
Future<void> pushDawrScreen(WidgetTester tester, Widget screen) async {
  final navigator = tester.state<NavigatorState>(find.byType(Navigator));
  unawaited(navigator.push<void>(MaterialPageRoute(builder: (_) => screen)));
  await tester.pumpAndSettle();
}

/// Auth stub whose streams never emit so tests can exercise `/launch` directly.
final class PendingAuthRepository implements AuthRepository {
  @override
  AuthUser? get currentUser => null;

  @override
  Stream<AuthUser?> watchAuthState() => Stream<AuthUser?>.multi((_) {});

  @override
  Future<DeleteAccountResult> deleteAccount({required String confirmPhrase}) =>
      throw UnimplementedError();

  @override
  Future<void> reauthenticateWithGoogle() => throw UnimplementedError();

  @override
  Future<void> reauthenticateWithPassword({required String password}) =>
      throw UnimplementedError();

  @override
  Future<RegisterUserResult> registerUser({
    required AccountRole role,
    required String displayName,
    required String language,
    String? fcmToken,
  }) => throw UnimplementedError();

  @override
  Future<void> sendPasswordResetEmail(String email) =>
      throw UnimplementedError();

  @override
  Future<void> sendEmailVerification() => throw UnimplementedError();

  @override
  Future<AuthUser> refreshCurrentUser() => throw UnimplementedError();

  @override
  Future<AuthUser> signInWithEmail({
    required String email,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<GoogleSignInOutcome> signInWithGoogle() => throw UnimplementedError();

  @override
  Future<void> signOut() => throw UnimplementedError();

  @override
  Future<AuthUser> signUpWithEmail({
    required String email,
    required String password,
  }) => throw UnimplementedError();

  @override
  Future<UserAccount> updateUserProfile({
    String? displayName,
    String? language,
    ProfileFieldUpdate<String?> fcmToken = const ProfileFieldUnchanged(),
  }) => throw UnimplementedError();

  @override
  Stream<LiveSnapshot<UserAccount?>> watchUserProfile(String uid) =>
      Stream.multi((_) {});
}

/// Brings [target] into view and taps it, as a Customer opening a card does.
Future<void> scrollAndTap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}
