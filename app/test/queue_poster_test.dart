import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/data/fake_organization_repository.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'support/app_harness.dart';
import 'support/fake_device_permissions.dart';
import 'support/flaky_auth_repository.dart' show SwitchableConnectivity;

void main() {
  final now = DateTime.utc(2026, 12, 20, 12);

  AuthUser makeUser(String uid) => AuthUser(
    uid: uid,
    email: '$uid@example.com',
    emailVerified: true,
    lastAuthAt: now,
  );

  UserAccount makeAdminProfile({
    String uid = FakeBackend.primaryAdminUid,
    String orgId = FakeBackend.primaryOrgId,
    String language = 'en',
  }) => UserAccount(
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
  );

  UserAccount makeStaffProfile({
    String uid = FakeBackend.demoStaffUid,
    List<String> assignedQueueIds = const [FakeBackend.primaryQueueId],
  }) => UserAccount(
    uid: uid,
    role: AccountRole.serviceProvider,
    displayName: 'Mona Staff',
    language: 'en',
    orgId: FakeBackend.primaryOrgId,
    memberRole: MemberRole.staff,
    assignedQueueIds: assignedQueueIds,
    hasFcmToken: false,
    createdAt: now,
    updatedAt: now,
  );

  UserAccount makeCustomerProfile() => UserAccount(
    uid: 'cust_poster',
    role: AccountRole.customer,
    displayName: 'Nadia Customer',
    language: 'en',
    orgId: null,
    memberRole: null,
    assignedQueueIds: const [],
    hasFcmToken: false,
    createdAt: now,
    updatedAt: now,
  );

  Future<void> tapKey(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.pump();
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
  }

  group('Poster pure helpers', () {
    test(
      'resolvePosterNameLines puts Arabic first and suppresses duplicates',
      () {
        expect(
          resolvePosterNameLines(nameAr: 'عيادة النيل', nameEn: 'Nile Clinic'),
          [
            (text: 'عيادة النيل', direction: TextDirection.rtl, isArabic: true),
            (
              text: 'Nile Clinic',
              direction: TextDirection.ltr,
              isArabic: false,
            ),
          ],
        );

        expect(resolvePosterNameLines(nameAr: '   ', nameEn: 'Nile Clinic'), [
          (text: 'Nile Clinic', direction: TextDirection.ltr, isArabic: false),
        ]);

        expect(resolvePosterNameLines(nameAr: 'عيادة النيل', nameEn: null), [
          (text: 'عيادة النيل', direction: TextDirection.rtl, isArabic: true),
        ]);

        expect(
          resolvePosterNameLines(nameAr: 'Nile Clinic', nameEn: 'Nile Clinic'),
          [(text: 'Nile Clinic', direction: TextDirection.rtl, isArabic: true)],
        );
      },
    );

    test('queuePosterFileName sanitizes prefix and uses correct extension', () {
      expect(
        queuePosterFileName('A', QueuePosterFormat.png),
        'dawr-A-poster.png',
      );
      expect(
        queuePosterFileName(' cs/1 ', QueuePosterFormat.pdf),
        'dawr-CS1-poster.pdf',
      );
      expect(
        queuePosterFileName('', QueuePosterFormat.pdf),
        'dawr-queue-poster.pdf',
      );
    });

    test(
      'selectPosterFontSize shrinks within min/max bounds for long text',
      () {
        const style = TextStyle(fontSize: 34, fontWeight: FontWeight.w700);
        final shortSize = selectPosterFontSize(
          text: 'Desk A',
          baseStyle: style,
          maxWidth: 400,
          maxFontSize: 34,
          minFontSize: 16,
          maxLines: 2,
          textDirection: TextDirection.ltr,
        );
        final longSize = selectPosterFontSize(
          text: 'Very Long Outpatient Registration and Triage Reception Window',
          baseStyle: style,
          maxWidth: 260,
          maxFontSize: 34,
          minFontSize: 16,
          maxLines: 2,
          textDirection: TextDirection.ltr,
        );
        expect(shortSize, 34);
        expect(longSize, lessThan(shortSize));
        expect(longSize, greaterThanOrEqualTo(16));
      },
    );
  });

  group('Poster capture and PDF wrapping', () {
    Future<Uint8List> captureSheet(
      WidgetTester tester, {
      required Locale locale,
      required Brightness brightness,
      required double textScale,
      String? orgNameAr = 'عيادة النيل',
      String? orgNameEn = 'Nile Clinic',
      String? queueNameAr = 'الاستقبال',
      String? queueNameEn = 'Reception',
      String qrUrl = 'https://dawr-staging.web.app/q/K7M4P9',
      String fallbackCode = 'K7M4P9',
    }) async {
      final key = GlobalKey();
      Locale? resolvedAmbientLocale;
      final baseTheme = brightness == Brightness.dark
          ? PaperPassTheme.dark
          : PaperPassTheme.light;
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: PaperPassTypography.localize(baseTheme, locale),
          home: Builder(
            builder: (context) {
              resolvedAmbientLocale = Localizations.localeOf(context);
              return Scaffold(
                body: MediaQuery(
                  data: MediaQueryData(
                    textScaler: TextScaler.linear(textScale),
                    platformBrightness: brightness,
                  ),
                  child: Center(
                    child: FittedBox(
                      child: RepaintBoundary(
                        key: key,
                        child: QueuePosterSheet(
                          orgNameAr: orgNameAr,
                          orgNameEn: orgNameEn,
                          queueNameAr: queueNameAr,
                          queueNameEn: queueNameEn,
                          qrUrl: qrUrl,
                          fallbackCode: fallbackCode,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(resolvedAmbientLocale?.languageCode, locale.languageCode);

      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final bytes = await tester.runAsync(
        () => capturePosterPngBytes(boundary),
      );
      return bytes!;
    }

    testWidgets(
      'captures non-blank PNG of at least 2480x3508 and wraps into a one-page A4 PDF',
      (tester) async {
        await loadDawrFonts();
        final pngBytes = await captureSheet(
          tester,
          locale: const Locale('en'),
          brightness: Brightness.light,
          textScale: 1.0,
        );

        // PNG signature.
        expect(pngBytes.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);

        final imageInfo = await tester.runAsync(() async {
          final codec = await ui.instantiateImageCodec(pngBytes);
          final frame = await codec.getNextFrame();
          final image = frame.image;
          try {
            final raw = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            var whitePixels = 0;
            var nonWhitePixels = 0;
            // Stride across pixels so the check stays fast on 8.7M pixels.
            for (var i = 0; i < raw.lengthInBytes; i += 400) {
              final r = raw.getUint8(i);
              final g = raw.getUint8(i + 1);
              final b = raw.getUint8(i + 2);
              if (r > 240 && g > 240 && b > 240) {
                whitePixels++;
              } else {
                nonWhitePixels++;
              }
            }
            return (
              width: image.width,
              height: image.height,
              white: whitePixels,
              nonWhite: nonWhitePixels,
            );
          } finally {
            image.dispose();
            codec.dispose();
          }
        });

        expect(imageInfo!.width, greaterThanOrEqualTo(posterMinWidthPx));
        expect(imageInfo.height, greaterThanOrEqualTo(posterMinHeightPx));
        expect(imageInfo.white, greaterThan(0));
        expect(imageInfo.nonWhite, greaterThan(0));

        // Wrap into one-page A4 PDF on a background isolate (AIR-152-003).
        final pdfBytes = (await tester.runAsync(
          () => wrapPosterPngInA4PdfInBackground(pngBytes),
        ))!;
        final pdfText = latin1.decode(pdfBytes);
        expect(pdfText, startsWith('%PDF-'));
        // Exactly one /Type /Page dictionary (not /Type /Pages).
        expect(
          RegExp(r'/Type\s*/Page(?!\s*s)\b').allMatches(pdfText),
          hasLength(1),
        );
        // Contains A4 MediaBox (595.28 x 841.89 pt) and embedded raster image.
        expect(
          pdfText,
          matches(
            RegExp(r'/MediaBox\s*\[\s*0\s+0\s+595\.2\d+\s+841\.8\d+\s*\]'),
          ),
        );
        expect(pdfText, matches(RegExp(r'/Subtype\s*/Image\b')));
      },
    );

    testWidgets(
      'output PNG is identical across EN light 1x and AR dark 2x app settings',
      (tester) async {
        await loadDawrFonts();
        final enLight = await captureSheet(
          tester,
          locale: const Locale('en'),
          brightness: Brightness.light,
          textScale: 1.0,
        );
        final arDarkLarge = await captureSheet(
          tester,
          locale: const Locale('ar'),
          brightness: Brightness.dark,
          textScale: 2.0,
        );

        expect(arDarkLarge, equals(enLight));
      },
    );

    testWidgets(
      'carries Logo B, Arabic-first names, QR without SAMPLE, LTR code, and both scan instructions',
      (tester) async {
        await loadDawrFonts();
        await tester.pumpWidget(
          const MaterialApp(
            home: Center(
              child: FittedBox(
                child: QueuePosterSheet(
                  orgNameAr: 'عيادة النيل',
                  orgNameEn: 'Nile Clinic',
                  queueNameAr: 'الاستقبال',
                  queueNameEn: 'Reception',
                  qrUrl: 'https://dawr-staging.web.app/q/K7M4P9',
                  fallbackCode: 'K7M4P9',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(DawrLogo), findsOneWidget);
        expect(find.byType(QrImageView), findsOneWidget);
        expect(find.textContaining('SAMPLE'), findsNothing);
        expect(find.text('امسح للانضمام'), findsOneWidget);
        expect(find.text('Scan to join'), findsOneWidget);
        expect(find.text('أو أدخل الرمز في تطبيق دور'), findsOneWidget);
        expect(find.text('Or enter this code in the Dawr app'), findsOneWidget);
        expect(find.text('K7 M4 P9'), findsOneWidget);

        // Arabic org name appears above English org name.
        final orgArY = tester.getTopLeft(find.text('عيادة النيل')).dy;
        final orgEnY = tester.getTopLeft(find.text('Nile Clinic')).dy;
        expect(orgArY, lessThan(orgEnY));

        // Arabic queue name appears above English queue name.
        final queueArY = tester.getTopLeft(find.text('الاستقبال')).dy;
        final queueEnY = tester.getTopLeft(find.text('Reception')).dy;
        expect(queueArY, lessThan(queueEnY));

        // Code is strictly LTR.
        final codeWidget = tester.widget<Text>(
          find.byKey(const Key('poster_sheet_code')),
        );
        expect(codeWidget.textDirection, TextDirection.ltr);
      },
    );

    testWidgets(
      'long 80/60-char bilingual names wrap and shrink without overflow or truncation',
      (tester) async {
        await loadDawrFonts();
        final longOrgAr =
            'مركز الإسكندرية التخصصي للعيادات الخارجية والخدمات الطبية السريعة للمواطنين';
        final longOrgEn =
            'Alexandria Metropolitan Specialized Outpatient Medical & Diagnostic Care Center';
        final longQueueAr =
            'شباك الاستقبال الرئيسي وتسجيل الحالات الجديدة والمتابعة اليومية';
        final longQueueEn =
            'Main Reception, Rapid Patient Registration and Daily Follow-up';

        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: FittedBox(
                child: QueuePosterSheet(
                  orgNameAr: longOrgAr,
                  orgNameEn: longOrgEn,
                  queueNameAr: longQueueAr,
                  queueNameEn: longQueueEn,
                  qrUrl: 'https://dawr-staging.web.app/q/K7M4P9',
                  fallbackCode: 'K7M4P9',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text(longOrgAr), findsOneWidget);
        expect(find.text(longOrgEn), findsOneWidget);
        expect(find.text(longQueueAr), findsOneWidget);
        expect(find.text(longQueueEn), findsOneWidget);
      },
    );

    testWidgets('single-language venue and queue name appear once', (
      tester,
    ) async {
      await loadDawrFonts();
      await tester.pumpWidget(
        const MaterialApp(
          home: Center(
            child: FittedBox(
              child: QueuePosterSheet(
                orgNameAr: null,
                orgNameEn: 'Only English Clinic',
                queueNameAr: 'الاستقبال فقط',
                queueNameEn: null,
                qrUrl: 'https://dawr-staging.web.app/q/K7M4P9',
                fallbackCode: 'K7M4P9',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Only English Clinic'), findsOneWidget);
      expect(find.text('الاستقبال فقط'), findsOneWidget);
    });
  });

  group('QueuePosterScreen app seam', () {
    testWidgets(
      'Admin opens poster from Queue codes, saves PDF & PNG, shares, with no Print button',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final exporter = FakeFileExportAdapter();
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          fileExportAdapter: exporter,
          initialLocation: AppRoutes.adminQueueCodes(
            FakeBackend.primaryQueueId,
          ),
        );

        await tapKey(tester, const Key('queue_codes_open_poster'));
        expect(find.byKey(const Key('poster_screen')), findsOneWidget);
        expect(find.byKey(const Key('dawr_bottom_nav')), findsNothing);
        // No Print button anywhere.
        expect(find.text('Print'), findsNothing);
        expect(find.textContaining('Print poster'), findsNothing);

        // Save PDF (default).
        Future<void> tapSaveAndWait(int expectedSaves) async {
          await tester.ensureVisible(find.byKey(const Key('poster_save')));
          await tester.pump();
          await tester.tap(find.byKey(const Key('poster_save')));
          await tester.pump();
          await tester.runAsync(() async {
            final deadline = DateTime.now().add(const Duration(seconds: 15));
            while (exporter.saves.length < expectedSaves &&
                DateTime.now().isBefore(deadline)) {
              await Future<void>.delayed(const Duration(milliseconds: 25));
            }
          });
          await tester.pumpAndSettle();
        }

        await tapSaveAndWait(1);
        expect(exporter.saves, hasLength(1));
        expect(exporter.saves.single.mimeType, 'application/pdf');
        expect(exporter.saves.single.fileName, 'dawr-A-poster.pdf');
        expect(latin1.decode(exporter.saves.single.bytes), startsWith('%PDF-'));
        expect(find.text('PDF poster saved.'), findsOneWidget);

        // Switch to PNG, test canceled & failed.
        await tapKey(tester, const Key('poster_format_png'));
        exporter.saveOutcome = FileSaveOutcome.canceled;
        await tapSaveAndWait(2);
        expect(exporter.saves.last.mimeType, 'image/png');
        expect(exporter.saves.last.fileName, 'dawr-A-poster.png');
        expect(find.text('Save canceled. Nothing was saved.'), findsOneWidget);

        exporter.saveOutcome = FileSaveOutcome.failed;
        await tapSaveAndWait(3);
        expect(
          find.text(
            'Couldn’t save the poster. Please try again or pick another destination.',
          ),
          findsOneWidget,
        );

        // Share outcomes: shared, dismissed, unknown, failed.
        Future<void> tapShareAndWait(int expectedShares) async {
          await tester.ensureVisible(find.byKey(const Key('poster_share')));
          await tester.pump();
          await tester.tap(find.byKey(const Key('poster_share')));
          await tester.pump();
          await tester.runAsync(() async {
            final deadline = DateTime.now().add(const Duration(seconds: 15));
            while (exporter.shares.length < expectedShares &&
                DateTime.now().isBefore(deadline)) {
              await Future<void>.delayed(const Duration(milliseconds: 25));
            }
          });
          await tester.pumpAndSettle();
        }

        exporter.shareOutcome = ShareOutcome.shared;
        await tapShareAndWait(1);
        expect(find.text('Poster shared.'), findsOneWidget);

        exporter.shareOutcome = ShareOutcome.dismissed;
        await tapShareAndWait(2);
        expect(
          find.text('Share canceled. Nothing was shared or saved.'),
          findsOneWidget,
        );

        exporter.shareOutcome = ShareOutcome.unknown;
        await tapShareAndWait(3);
        expect(
          find.text(
            'Share result isn’t available. Check the other app to confirm.',
          ),
          findsOneWidget,
        );

        exporter.shareOutcome = ShareOutcome.failed;
        await tapShareAndWait(4);
        expect(
          find.text('Couldn’t share the poster. Please try again.'),
          findsOneWidget,
        );

        // Closing the screen deletes temporary share files and returns to Queue codes (AIR-152-005).
        final deletesBefore = exporter.deleteTemporaryFilesCalls;
        await tapKey(tester, const Key('poster_back'));
        expect(exporter.deleteTemporaryFilesCalls, greaterThan(deletesBefore));
        expect(find.byKey(const Key('queue_codes_screen')), findsOneWidget);

        // Reopen and verify system Back also returns to Queue codes.
        await tapKey(tester, const Key('queue_codes_open_poster'));
        expect(find.byKey(const Key('poster_screen')), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('queue_codes_screen')), findsOneWidget);
      },
    );

    testWidgets(
      'code change while poster is open rebuilds proof and drops old temporary file',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final exporter = FakeFileExportAdapter();
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          fileExportAdapter: exporter,
          initialLocation: AppRoutes.adminQueuePoster(
            FakeBackend.primaryQueueId,
          ),
        );

        final deletesBefore = exporter.deleteTemporaryFilesCalls;
        final replaced = backend.regenerateQueueCode(
          CallerIdentity(
            uid: FakeBackend.primaryAdminUid,
            role: CallerRole.serviceProvider,
            displayName: 'Tariq Admin',
            emailVerified: true,
            lastAuthAt: now,
          ),
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.primaryQueueId,
        );
        await tester.pumpAndSettle();

        expect(exporter.deleteTemporaryFilesCalls, greaterThan(deletesBefore));
        expect(find.textContaining(replaced.fallbackCode), findsOneWidget);
        expect(
          find.text(formatQueueCodePairs(replaced.fallbackCode)),
          findsOneWidget,
        );
      },
    );

    testWidgets('offline disables Save and Share and shows offline note', (
      tester,
    ) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final connectivity = SwitchableConnectivity();
      addTearDown(connectivity.close);
      final auth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeAdminProfile(),
      );

      await pumpDawrApp(
        tester,
        backend: backend,
        connectivity: connectivity,
        authRepository: auth,
        initialLocation: AppRoutes.adminQueuePoster(FakeBackend.primaryQueueId),
      );

      expect(
        tester
            .widget<DawrPrimaryButton>(find.byKey(const Key('poster_save')))
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<DawrSecondaryButton>(find.byKey(const Key('poster_share')))
            .onPressed,
        isNotNull,
      );

      connectivity.online = false;
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('poster_offline_note')), findsOneWidget);
      expect(
        tester
            .widget<DawrPrimaryButton>(find.byKey(const Key('poster_save')))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<DawrSecondaryButton>(find.byKey(const Key('poster_share')))
            .onPressed,
        isNull,
      );
    });

    testWidgets(
      'Staff opens poster for assigned Queue only without raw QR save or Replace codes',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.demoStaffUid),
          initialProfile: makeStaffProfile(),
        );

        await pumpDawrApp(
          tester,
          clock: FixedClock(now),
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.staffDesk,
        );

        final posterBtn = find.byKey(const Key('staff_open_poster'));
        if (posterBtn.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            posterBtn,
            200,
            scrollable: find.descendant(
              of: find.byKey(const Key('staff_desk_list')),
              matching: find.byType(Scrollable),
            ),
          );
          await tester.pumpAndSettle();
        }
        await tapKey(tester, const Key('staff_open_poster'));
        expect(find.byKey(const Key('poster_screen')), findsOneWidget);
        expect(find.byKey(const Key('poster_staff_note')), findsOneWidget);
        expect(find.text('Staff'), findsOneWidget);
        expect(find.byKey(const Key('queue_codes_save_qr')), findsNothing);
        expect(find.byKey(const Key('queue_codes_replace')), findsNothing);
        expect(find.text('Print'), findsNothing);
      },
    );

    testWidgets('unassigned or archived Queue shows unavailable state', (
      tester,
    ) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final staffAuth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: makeUser(FakeBackend.demoStaffUid),
        initialProfile: makeStaffProfile(
          assignedQueueIds: const [FakeBackend.primaryQueueId],
        ),
      );

      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: staffAuth,
        initialLocation: AppRoutes.staffQueuePoster(
          FakeBackend.archivedQueueId,
        ),
      );
      expect(find.byKey(const Key('queue_unavailable_state')), findsOneWidget);
    });

    testWidgets('Staff cannot navigate to Admin poster route', (tester) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final staffAuth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: makeUser(FakeBackend.demoStaffUid),
        initialProfile: makeStaffProfile(
          assignedQueueIds: const [FakeBackend.primaryQueueId],
        ),
      );

      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: staffAuth,
        initialLocation: AppRoutes.adminQueuePoster(FakeBackend.primaryQueueId),
      );
      expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
      expect(find.byKey(const Key('poster_screen')), findsNothing);
    });

    testWidgets('Customer cannot reach poster route', (tester) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final custAuth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: makeUser('cust_poster'),
        initialProfile: makeCustomerProfile(),
      );
      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: custAuth,
        initialLocation: AppRoutes.adminQueuePoster(FakeBackend.primaryQueueId),
      );
      expect(find.byKey(const Key('dawr_customer_shell')), findsOneWidget);
      expect(find.byKey(const Key('poster_screen')), findsNothing);
    });

    testWidgets('local generation error shows inline error with Retry button', (
      tester,
    ) async {
      final backend = FakeBackend(clock: FixedClock(now));
      var shouldFail = true;
      final exporter = FakeFileExportAdapter();
      final auth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeAdminProfile(),
      );

      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        fileExportAdapter: exporter,
        initialLocation: AppRoutes.adminQueueCodes(FakeBackend.primaryQueueId),
      );
      await pushDawrScreen(
        tester,
        QueuePosterScreen(
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.primaryQueueId,
          onBack: () {},
          unavailableFallback: const SizedBox.shrink(),
          capturePng: (_) async {
            if (shouldFail) throw StateError('capture failed');
            return Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]);
          },
          buildPdf: (png) async => png,
        ),
      );

      await tapKey(tester, const Key('poster_save'));
      expect(
        find.text(
          'Couldn’t generate the poster on this device. Please try again.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('poster_retry_generate')), findsOneWidget);

      shouldFail = false;
      await tapKey(tester, const Key('poster_retry_generate'));
      expect(find.byKey(const Key('poster_retry_generate')), findsNothing);
    });

    testWidgets(
      'invalid code pair shows empty state with return-to-codes for Admin only',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        var returnedToCodes = false;

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueueCodes(
            FakeBackend.primaryQueueId,
          ),
          organizationRepositoryFor: (ref) => _CorruptCodeOrgRepository(
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            now: now,
          ),
        );

        await pushDawrScreen(
          tester,
          QueuePosterScreen(
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            onBack: () {},
            onOpenCodes: () => returnedToCodes = true,
            unavailableFallback: const SizedBox.shrink(),
          ),
        );

        expect(find.byKey(const Key('poster_empty')), findsOneWidget);
        expect(find.byKey(const Key('poster_save')), findsNothing);
        expect(find.byKey(const Key('poster_share')), findsNothing);
        await tapKey(tester, const Key('poster_return_to_codes'));
        expect(returnedToCodes, isTrue);

        // Staff empty state hides the return-to-codes action.
        await pushDawrScreen(
          tester,
          const QueuePosterScreen(
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
            isStaff: true,
            onBack: _noop,
            onOpenCodes: _noop,
            unavailableFallback: SizedBox.shrink(),
          ),
        );
        expect(find.byKey(const Key('poster_empty')), findsOneWidget);
        expect(find.byKey(const Key('poster_return_to_codes')), findsNothing);
      },
    );

    testWidgets(
      'code change during active save or share unlocks controls and flags outdated save (AIR-152-001)',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final exporter = FakeFileExportAdapter();
        final saveGate = Completer<void>();
        exporter.saveGate = saveGate;
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          fileExportAdapter: exporter,
          initialLocation: AppRoutes.adminQueueCodes(
            FakeBackend.primaryQueueId,
          ),
        );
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

        // Tap Save while saveGate holds the dialog open.
        await tester.ensureVisible(find.byKey(const Key('poster_save')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('poster_save')));
        await tester.pump();
        await tester.pump();
        expect(exporter.saves, hasLength(1));

        // Code changes while save dialog is open.
        final replaced = backend.regenerateQueueCode(
          CallerIdentity(
            uid: FakeBackend.primaryAdminUid,
            role: CallerRole.serviceProvider,
            displayName: 'Tariq Admin',
            emailVerified: true,
            lastAuthAt: now,
          ),
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.primaryQueueId,
        );
        await tester.pumpAndSettle();

        // Controls are immediately unlocked (not stuck on "Preparing...").
        expect(
          tester
              .widget<DawrPrimaryButton>(find.byKey(const Key('poster_save')))
              .onPressed,
          isNotNull,
        );
        expect(
          tester
              .widget<DawrSecondaryButton>(
                find.byKey(const Key('poster_share')),
              )
              .onPressed,
          isNotNull,
        );
        expect(
          find.text(formatQueueCodePairs(replaced.fallbackCode)),
          findsOneWidget,
        );

        // Completing the outdated save warns the user clearly.
        saveGate.complete();
        await tester.pumpAndSettle();
        expect(
          find.text(
            'The poster you saved has the previous code or details. Save again for the updated version.',
          ),
          findsOneWidget,
        );

        // Repeat with shareGate held open.
        final shareGate = Completer<void>();
        exporter.saveGate = null;
        exporter.shareGate = shareGate;
        await tester.ensureVisible(find.byKey(const Key('poster_share')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('poster_share')));
        await tester.pump();
        await tester.pump();
        expect(exporter.shares, hasLength(1));

        backend.regenerateQueueCode(
          CallerIdentity(
            uid: FakeBackend.primaryAdminUid,
            role: CallerRole.serviceProvider,
            displayName: 'Tariq Admin',
            emailVerified: true,
            lastAuthAt: now,
          ),
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.primaryQueueId,
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<DawrSecondaryButton>(
                find.byKey(const Key('poster_share')),
              )
              .onPressed,
          isNotNull,
        );
        shareGate.complete();
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<DawrPrimaryButton>(find.byKey(const Key('poster_save')))
              .onPressed,
          isNotNull,
        );
        expect(
          find.text(
            'The poster you shared has the previous code or details. Share again to send the updated version.',
          ),
          findsOneWidget,
        );
        expect(
          find.text(
            'The poster you saved has the previous code or details. Save again for the updated version.',
          ),
          findsNothing,
        );

        // Repeat with ShareOutcome.unknown while code changes mid-share.
        final unknownGate = Completer<void>();
        exporter.shareOutcome = ShareOutcome.unknown;
        exporter.shareGate = unknownGate;
        await tester.ensureVisible(find.byKey(const Key('poster_share')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('poster_share')));
        await tester.pump();
        await tester.pump();
        expect(exporter.shares, hasLength(2));

        backend.regenerateQueueCode(
          CallerIdentity(
            uid: FakeBackend.primaryAdminUid,
            role: CallerRole.serviceProvider,
            displayName: 'Tariq Admin',
            emailVerified: true,
            lastAuthAt: now,
          ),
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.primaryQueueId,
        );
        await tester.pumpAndSettle();
        unknownGate.complete();
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Share result isn’t available. If it went through, it used the previous code or details — share again for the updated version.',
          ),
          findsOneWidget,
        );
        expect(
          find.text(
            'The poster you saved has the previous code or details. Save again for the updated version.',
          ),
          findsNothing,
        );

        // Arabic wording is also share-specific and never mentions saving.
        final arMessages = lookupAppLocalizations(const Locale('ar'));
        expect(arMessages.posterSharedOutdatedStatus, contains('شارك'));
        expect(arMessages.posterSharedOutdatedStatus, isNot(contains('حفظ')));
        expect(
          arMessages.posterShareUnknownOutdatedStatus,
          contains('نتيجة المشاركة غير متاحة'),
        );
        expect(
          arMessages.posterShareUnknownOutdatedStatus,
          isNot(contains('حفظ')),
        );
      },
    );

    testWidgets(
      'poster opened immediately after replacement shows returned code even when stream lags (AIR-152-002)',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final oldCode = FakeBackend.primaryCode;
        final controller =
            StreamController<LiveSnapshot<OrganizationAndQueues>>.broadcast();
        addTearDown(controller.close);
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );

        final caller = CallerIdentity(
          uid: FakeBackend.primaryAdminUid,
          role: CallerRole.serviceProvider,
          displayName: 'Tariq Admin',
          emailVerified: true,
          lastAuthAt: now,
        );
        final initialOrg = await backend
            .watchOrganizationAndQueues(caller, FakeBackend.primaryOrgId)
            .first;

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueueCodes(
            FakeBackend.primaryQueueId,
          ),
          organizationRepositoryFor: (ref) {
            final inner = FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            );
            return _LaggingStreamOrgRepository(
              inner: inner,
              stream: controller.stream,
              initialSnapshot: LiveSnapshot(
                initialOrg,
                isFromCache: false,
                serverAttempted: true,
              ),
            );
          },
        );

        await tapKey(tester, const Key('queue_codes_replace'));
        await tapKey(tester, const Key('queue_codes_replace_confirm'));

        final updatedQueue =
            (await backend
                    .watchOrganizationAndQueues(
                      caller,
                      FakeBackend.primaryOrgId,
                    )
                    .first)
                .queues
                .firstWhere((q) => q.queueId == FakeBackend.primaryQueueId);
        final newCode = updatedQueue.fallbackCode;
        expect(newCode, isNot(oldCode));

        // Open poster while the stream still holds the old code.
        await tapKey(tester, const Key('queue_codes_open_poster'));
        expect(find.byKey(const Key('poster_screen')), findsOneWidget);
        expect(find.text(formatQueueCodePairs(newCode)), findsOneWidget);
        expect(find.text(formatQueueCodePairs(oldCode)), findsNothing);
      },
    );

    testWidgets(
      'cached unconfirmed snapshot hides confirmed badge and explains why export is disabled (AIR-152-004)',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final controller =
            StreamController<LiveSnapshot<OrganizationAndQueues>>.broadcast();
        addTearDown(controller.close);
        final caller = CallerIdentity(
          uid: FakeBackend.primaryAdminUid,
          role: CallerRole.serviceProvider,
          displayName: 'Tariq Admin',
          emailVerified: true,
          lastAuthAt: now,
        );
        final initialOrg = await backend
            .watchOrganizationAndQueues(caller, FakeBackend.primaryOrgId)
            .first;
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );

        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueuePoster(
            FakeBackend.primaryQueueId,
          ),
          organizationRepositoryFor: (ref) => _LaggingStreamOrgRepository(
            inner: FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            ),
            stream: controller.stream,
            initialSnapshot: LiveSnapshot(
              initialOrg,
              isFromCache: true,
              serverAttempted: false,
            ),
          ),
        );

        expect(find.text('Live code confirmed'), findsNothing);
        expect(
          find.byKey(const Key('poster_unconfirmed_note')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<DawrPrimaryButton>(find.byKey(const Key('poster_save')))
              .onPressed,
          isNull,
        );

        controller.add(
          LiveSnapshot(initialOrg, isFromCache: false, serverAttempted: true),
        );
        await tester.pumpAndSettle();

        expect(find.text('Live code confirmed'), findsOneWidget);
        expect(find.byKey(const Key('poster_unconfirmed_note')), findsNothing);
        expect(
          tester
              .widget<DawrPrimaryButton>(find.byKey(const Key('poster_save')))
              .onPressed,
          isNotNull,
        );
      },
    );
  });
}

final class _LaggingStreamOrgRepository implements OrganizationRepository {
  _LaggingStreamOrgRepository({
    required this.inner,
    required this.stream,
    required this.initialSnapshot,
  });

  final OrganizationRepository inner;
  final Stream<LiveSnapshot<OrganizationAndQueues>> stream;
  final LiveSnapshot<OrganizationAndQueues> initialSnapshot;

  @override
  Stream<LiveSnapshot<OrganizationAndQueues>> watchOrganizationAndQueues(
    String orgId, {
    bool includeArchived = false,
  }) async* {
    yield initialSnapshot;
    yield* stream;
  }

  @override
  Future<RegenerateQueueCodeResult> regenerateQueueCode({
    required String orgId,
    required String queueId,
  }) => inner.regenerateQueueCode(orgId: orgId, queueId: queueId);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void _noop() {}

final class _CorruptCodeOrgRepository implements OrganizationRepository {
  _CorruptCodeOrgRepository({
    required this.orgId,
    required this.queueId,
    required this.now,
  });

  final String orgId;
  final String queueId;
  final DateTime now;

  @override
  Stream<LiveSnapshot<OrganizationAndQueues>> watchOrganizationAndQueues(
    String orgId, {
    bool includeArchived = false,
  }) => Stream.value(
    LiveSnapshot(
      OrganizationAndQueues(
        organization: Organization(
          orgId: this.orgId,
          nameAr: 'عيادة النيل',
          nameEn: 'Nile Clinic',
          category: OrganizationCategory.clinic,
          adminUid: FakeBackend.primaryAdminUid,
          activeQueueCount: 1,
          staffCount: 0,
          createdAt: now,
          updatedAt: now,
        ),
        queues: [
          QueueConfig(
            queueId: queueId,
            orgId: this.orgId,
            nameAr: 'الاستقبال',
            nameEn: 'Reception',
            prefix: 'A',
            fallbackCode: 'BAD00L',
            qrUrl: '',
            status: QueueStatus.closed,
            archived: false,
            defaultServiceMinutes: 5,
            alertThreshold: 2,
            graceTimerMinutes: 3,
            capacityCap: null,
            effectiveAvgServiceMinutes: 5,
            currentSessionId: null,
            createdAt: now,
            updatedAt: now,
          ),
        ],
      ),
      isFromCache: false,
      serverAttempted: true,
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
