import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/customer_ticket.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_harness.dart';
import 'flaky_auth_repository.dart' show SwitchableConnectivity;
import 'variants.dart';

/// [eachVariant], with the checks of [ScreenLook].
///
/// The default test font is kept on purpose: its solid glyphs give the contrast
/// check true colors, and its wide ones make the overflow check stricter.
void eachScreenVariant(
  String description,
  Future<void> Function(WidgetTester tester, ScreenLook look) body,
) => eachVariant(description, (tester, variant) async {
  final look = ScreenLook(
    variant.language,
    variant.brightness,
    variant.textScale,
  );
  addTearDown(look.connectivity.close);
  await body(tester, look);
});

/// One variant of the app, and the checks every screen in it has to pass.
final class ScreenLook {
  ScreenLook(this.language, this.brightness, this.textScale);

  final String language;
  final Brightness brightness;
  final double textScale;
  final connectivity = SwitchableConnectivity();

  late final messages = lookupAppLocalizations(Locale(language));

  T pick<T>({required T en, required T ar}) => language == 'ar' ? ar : en;

  Future<void> pump(
    WidgetTester tester, {
    Clock? clock,
    AuthRepository? authRepository,
    FakeBackend? backend,
    CustomerTicketRepository? customerRepository,
    ExternalLinkLauncher? linkLauncher,
    NotificationPermission? notificationPermission,
    DeviceSettingsOpener? deviceSettings,
    CameraPermission? cameraPermission,
    QrScannerAdapter Function()? qrScannerFactory,
    CustomerTicketRepository? customerRepository,
  }) => pumpDawrApp(
    tester,
    clock: clock,
    authRepository: authRepository,
    backend: backend,
    customerRepository: customerRepository,
    linkLauncher: linkLauncher,
    notificationPermission: notificationPermission,
    deviceSettings: deviceSettings,
    cameraPermission: cameraPermission,
    qrScannerFactory: qrScannerFactory,
    customerRepository: customerRepository,
    connectivity: connectivity,
    locales: [Locale(language)],
    brightness: brightness,
    textScale: textScale,
  );

  /// Taps [label]. With [settles], the result must be still within a few
  /// frames, as reduced motion asks.
  Future<void> tap(
    WidgetTester tester,
    String label, {
    bool settles = false,
  }) async {
    final target = find.text(label).last;
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    if (settles) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.hasRunningAnimations, isFalse);
    }
    await tester.pumpAndSettle();
  }

  /// Checks everything on the current page, visible or not.
  ///
  /// [announces] is the only live text allowed; an empty string means none and
  /// null skips the check where two changes were announced in turn.
  Future<void> expectSound(
    WidgetTester tester, {
    required List<String> shows,
    String? announces = '',
  }) async {
    expect(tester.takeException(), isNull);
    for (final text in shows) {
      expect(find.text(text), findsWidgets, reason: text);
      expect(
        Directionality.of(tester.element(find.text(text).first)),
        pick(en: TextDirection.ltr, ar: TextDirection.rtl),
      );
      expect(
        Theme.of(tester.element(find.text(text).first)).brightness,
        brightness,
      );
    }
    if (announces != null) {
      expect(
        [
          for (final node
              in find.semantics
                  .byPredicate((node) => node.flagsCollection.isLiveRegion)
                  .evaluate())
            node.label,
        ],
        [if (announces.isNotEmpty) announces],
      );
    }
    // A tall window shows the whole page at once. Scrolled to an edge instead,
    // a control cut in half would count as a small target.
    final phone = tester.view.physicalSize;
    tester.view.physicalSize = Size(phone.width, 4000);
    await tester.pumpAndSettle();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    tester.view.physicalSize = phone;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }
}
