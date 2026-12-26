import 'dart:ui' as ui;

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/data/fake_organization_repository.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

  UserAccount makeStaffProfile() => UserAccount(
    uid: FakeBackend.demoStaffUid,
    role: AccountRole.serviceProvider,
    displayName: 'Mona Staff',
    language: 'en',
    orgId: FakeBackend.primaryOrgId,
    memberRole: MemberRole.staff,
    assignedQueueIds: const [FakeBackend.primaryQueueId],
    hasFcmToken: false,
    createdAt: now,
    updatedAt: now,
  );

  UserAccount makeCustomerProfile() => UserAccount(
    uid: 'cust_1',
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

  group('Queue QR renderer', () {
    test(
      'renders pure black-on-white PNG with full 4-module quiet zone',
      () async {
        const url = 'https://dawr-staging.web.app/q/K7M4P9';
        final bytes = await renderQueueQrPngBytes(url, imageSizePx: 256);

        expect(bytes.length, greaterThan(100));
        // PNG signature bytes.
        expect(bytes.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);

        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        final image = frame.image;
        try {
          expect(image.width, 256);
          expect(image.height, 256);
          final raw = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          int pixelAt(int x, int y) {
            final offset = (y * image.width + x) * 4;
            return raw.getUint8(offset); // grayscale R channel
          }

          // All four corners inside the quiet zone must be pure white.
          expect(pixelAt(0, 0), 255);
          expect(pixelAt(255, 0), 255);
          expect(pixelAt(0, 255), 255);
          expect(pixelAt(255, 255), 255);
          expect(pixelAt(12, 12), 255);

          // Interior must contain pure black modules.
          var sawBlack = false;
          for (var y = 0; y < image.height && !sawBlack; y++) {
            for (var x = 0; x < image.width && !sawBlack; x++) {
              if (pixelAt(x, y) == 0) sawBlack = true;
            }
          }
          expect(sawBlack, isTrue);
        } finally {
          image.dispose();
          codec.dispose();
        }
      },
    );
  });

  group('QueueCodesScreen display, copy, and save', () {
    testWidgets(
      'shows real black-on-white QR, LTR pairs, read-aloud semantics, and copies plain code',
      (tester) async {
        final copiedTexts = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.setData') {
                final args = call.arguments as Map<dynamic, dynamic>;
                copiedTexts.add(args['text'] as String);
              }
              return null;
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null),
        );

        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          brightness: Brightness.dark,
          initialLocation: AppRoutes.adminQueueCodes(
            FakeBackend.primaryQueueId,
          ),
        );

        expect(find.byKey(const Key('queue_codes_screen')), findsOneWidget);
        expect(find.byKey(const Key('dawr_bottom_nav')), findsNothing);
        expect(find.textContaining('SAMPLE'), findsNothing);

        // Live QR is black on white even in dark mode.
        final qrWidget = tester.widget<QrImageView>(find.byType(QrImageView));
        expect(qrWidget.backgroundColor, Colors.white);
        expect(qrWidget.eyeStyle.color, Colors.black);
        expect(qrWidget.dataModuleStyle.color, Colors.black);

        final queue =
            (await backend
                    .watchOrganizationAndQueues(
                      CallerIdentity(
                        uid: FakeBackend.primaryAdminUid,
                        role: CallerRole.serviceProvider,
                        displayName: 'Tariq Admin',
                        emailVerified: true,
                        lastAuthAt: now,
                      ),
                      FakeBackend.primaryOrgId,
                    )
                    .first)
                .queues
                .firstWhere((q) => q.queueId == FakeBackend.primaryQueueId);

        // Code displayed in LTR pairs.
        expect(
          find.text(formatQueueCodePairs(queue.fallbackCode)),
          findsOneWidget,
        );
        expect(
          Directionality.of(
            tester.element(find.byKey(const Key('queue_codes_value'))),
          ),
          TextDirection.ltr,
        );

        // Read-aloud semantics exposes letter-by-letter reading.
        final semantics = tester.getSemantics(
          find.byKey(const Key('queue_codes_semantics')),
        );
        expect(
          semantics.label,
          contains(queueCodeCharacters(queue.fallbackCode).join(', ')),
        );

        // Copy uses the plain six-character value (no spaces or bidi marks).
        await tapKey(tester, const Key('queue_codes_copy'));
        expect(copiedTexts, [queue.fallbackCode]);
        expect(find.text('Code copied.'), findsOneWidget);
      },
    );

    testWidgets(
      'Save QR image reports saved, canceled, and failed without requesting storage permission',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final exporter = FakeFileExportAdapter(
          saveOutcome: FileSaveOutcome.saved,
        );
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

        Future<void> tapSaveAndWait(int expectedCount) async {
          await tester.ensureVisible(
            find.byKey(const Key('queue_codes_save_qr')),
          );
          await tester.pump();
          await tester.tap(find.byKey(const Key('queue_codes_save_qr')));
          await tester.pump();
          await tester.runAsync(() async {
            final deadline = DateTime.now().add(const Duration(seconds: 5));
            while (exporter.saves.length < expectedCount &&
                DateTime.now().isBefore(deadline)) {
              await Future<void>.delayed(const Duration(milliseconds: 20));
            }
          });
          await tester.pumpAndSettle();
        }

        await tapSaveAndWait(1);
        expect(exporter.saves, hasLength(1));
        expect(exporter.saves.single.mimeType, 'image/png');
        expect(exporter.saves.single.fileName, 'dawr-A-qr.png');
        expect(exporter.saves.single.bytes.length, greaterThan(100));
        expect(find.text('QR image saved.'), findsOneWidget);

        exporter.saveOutcome = FileSaveOutcome.canceled;
        await tapSaveAndWait(2);
        expect(find.text('Save canceled. Nothing was saved.'), findsOneWidget);

        exporter.saveOutcome = FileSaveOutcome.failed;
        await tapSaveAndWait(3);
        expect(
          find.text('Couldn’t save the QR image. Your codes haven’t changed.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('deletes temporary share files when screen closes', (
      tester,
    ) async {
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
        initialLocation: AppRoutes.adminQueueCodes(FakeBackend.primaryQueueId),
      );

      expect(exporter.deleteTemporaryFilesCalls, 0);
      await tapKey(tester, const Key('queue_codes_back'));
      expect(find.byKey(const Key('queue_directory_screen')), findsOneWidget);
      expect(exporter.deleteTemporaryFilesCalls, 1);
    });
  });

  group('Replace codes, shared fake invalidation, and unconfirmed state', () {
    testWidgets(
      'confirms replacement with current code, invalidates old code for Customers, keeps existing Tickets valid',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final oldCode = FakeBackend.primaryCode;
        // A Customer joins using the original code before replacement.
        final ticket = backend.joinQueue('cust_keep', 'Nadia', oldCode);
        expect(ticket.status, TicketStatus.waiting);

        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueueCodes(
            FakeBackend.primaryQueueId,
          ),
        );

        await tapKey(tester, const Key('queue_codes_replace'));
        expect(
          find.byKey(const Key('queue_codes_replace_sheet')),
          findsOneWidget,
        );
        expect(find.textContaining(oldCode), findsWidgets);
        expect(
          find.text('People already in line keep their tickets.'),
          findsOneWidget,
        );

        // Cancel keeps the code unchanged.
        await tapKey(tester, const Key('queue_codes_replace_cancel'));
        expect(
          find.byKey(const Key('queue_codes_replace_sheet')),
          findsNothing,
        );
        expect(find.text(formatQueueCodePairs(oldCode)), findsOneWidget);

        // Confirm replaces the code.
        await tapKey(tester, const Key('queue_codes_replace'));
        await tapKey(tester, const Key('queue_codes_replace_confirm'));

        final updatedQueue =
            (await backend
                    .watchOrganizationAndQueues(
                      CallerIdentity(
                        uid: FakeBackend.primaryAdminUid,
                        role: CallerRole.serviceProvider,
                        displayName: 'Tariq Admin',
                        emailVerified: true,
                        lastAuthAt: now,
                      ),
                      FakeBackend.primaryOrgId,
                    )
                    .first)
                .queues
                .firstWhere((q) => q.queueId == FakeBackend.primaryQueueId);
        final newCode = updatedQueue.fallbackCode;

        expect(newCode, isNot(oldCode));
        expect(newCode, matches(RegExp(r'^[A-HJ-KM-NP-Z2-9]{6}$')));
        expect(find.text(formatQueueCodePairs(newCode)), findsOneWidget);
        expect(
          find.byKey(const Key('queue_codes_replaced_reminder')),
          findsOneWidget,
        );

        // Old code stops working for a Customer.
        expect(
          () => backend.lookupQueue('cust_new', oldCode),
          throwsA(
            isA<ApiFailure>().having(
              (f) => f.errorCode,
              'errorCode',
              'queue_code_invalid',
            ),
          ),
        );
        // New code works for a Customer.
        final preview = backend.lookupQueue('cust_new', newCode);
        expect(preview.queueId, FakeBackend.primaryQueueId);

        // Existing Ticket stays valid!
        final seen = <({List<Ticket> active, List<Ticket> finalized})>[];
        final sub = backend
            .watchCustomerActiveTickets('cust_keep')
            .listen(seen.add);
        await tester.pump();
        expect(seen.first.active.single.ticketId, ticket.ticketId);
        expect(seen.first.active.single.status, TicketStatus.waiting);
        addTearDown(sub.cancel);
      },
    );

    testWidgets(
      'unconfirmed replacement hides QR and code, disables Save, and checks live code',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final oldCode = FakeBackend.primaryCode;
        var commitBeforeThrow = false;
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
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
            return _InterceptingRegenerateRepository(
              inner,
              onRegenerate: (orgId, queueId) async {
                if (commitBeforeThrow) {
                  await inner.regenerateQueueCode(
                    orgId: orgId,
                    queueId: queueId,
                  );
                }
                throw const ApiFailure(errorCode: 'service_unavailable');
              },
            );
          },
        );

        await tapKey(tester, const Key('queue_codes_replace'));
        await tapKey(tester, const Key('queue_codes_replace_confirm'));

        // QR, code, and copy button are completely hidden; save is disabled.
        expect(find.byKey(const Key('queue_codes_uncertain')), findsOneWidget);
        expect(find.byType(QrImageView), findsNothing);
        expect(find.byKey(const Key('queue_codes_value')), findsNothing);
        expect(find.byKey(const Key('queue_codes_copy')), findsNothing);
        expect(
          tester
              .widget<DawrSecondaryButton>(
                find.byKey(const Key('queue_codes_save_qr')),
              )
              .onPressed,
          isNull,
        );

        // First check: unchanged -> reveals current code and re-enables save.
        await tapKey(tester, const Key('queue_codes_check_current'));
        expect(find.byKey(const Key('queue_codes_uncertain')), findsNothing);
        expect(find.byType(QrImageView), findsOneWidget);
        expect(find.text(formatQueueCodePairs(oldCode)), findsOneWidget);
        expect(find.textContaining('Nothing changed'), findsOneWidget);
        expect(
          tester
              .widget<DawrPrimaryButton>(
                find.byKey(const Key('queue_codes_save_qr')),
              )
              .onPressed,
          isNotNull,
        );

        // Second attempt commits before throwing -> check reveals new code + reminder.
        commitBeforeThrow = true;
        await tapKey(tester, const Key('queue_codes_replace'));
        await tapKey(tester, const Key('queue_codes_replace_confirm'));
        expect(find.byKey(const Key('queue_codes_uncertain')), findsOneWidget);
        await tapKey(tester, const Key('queue_codes_check_current'));

        expect(find.byType(QrImageView), findsOneWidget);
        expect(
          find.byKey(const Key('queue_codes_replaced_reminder')),
          findsOneWidget,
        );
      },
    );

    testWidgets('failed check keeps QR and code hidden and Save disabled', (
      tester,
    ) async {
      final backend = FakeBackend(clock: FixedClock(now));
      addTearDown(backend.close);
      var failCheckReads = false;
      final auth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeAdminProfile(),
      );
      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        initialLocation: AppRoutes.adminQueueCodes(FakeBackend.primaryQueueId),
        organizationRepositoryFor: (ref) {
          final inner = FakeOrganizationRepository(
            backend: ref.watch(fakeBackendProvider),
            caller: ref.watch(providerCallerProvider)!,
          );
          return _InterceptingRegenerateRepository(
            inner,
            onRegenerate: (_, _) async =>
                throw const ApiFailure(errorCode: 'service_unavailable'),
            onWatchOrg: (orgId, {includeArchived = false}) => failCheckReads
                ? Stream.error(
                    const ApiFailure(errorCode: 'service_unavailable'),
                  )
                : inner.watchOrganizationAndQueues(
                    orgId,
                    includeArchived: includeArchived,
                  ),
          );
        },
      );

      await tapKey(tester, const Key('queue_codes_replace'));
      await tapKey(tester, const Key('queue_codes_replace_confirm'));
      expect(find.byKey(const Key('queue_codes_uncertain')), findsOneWidget);

      failCheckReads = true;
      await tapKey(tester, const Key('queue_codes_check_current'));

      expect(find.byKey(const Key('queue_codes_uncertain')), findsOneWidget);
      expect(find.byKey(const Key('queue_codes_check_status')), findsOneWidget);
      expect(find.byType(QrImageView), findsNothing);
      expect(find.byKey(const Key('queue_codes_value')), findsNothing);
      expect(
        tester
            .widget<DawrSecondaryButton>(
              find.byKey(const Key('queue_codes_save_qr')),
            )
            .onPressed,
        isNull,
      );
    });

    testWidgets(
      'offline disables Replace codes on screen and inside an open confirmation sheet',
      (tester) async {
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
          authRepository: auth,
          connectivity: connectivity,
          initialLocation: AppRoutes.adminQueueCodes(
            FakeBackend.primaryQueueId,
          ),
        );

        // Open confirm sheet while online, then lose connection.
        await tapKey(tester, const Key('queue_codes_replace'));
        expect(
          tester
              .widget<DawrDestructiveButton>(
                find.byKey(const Key('queue_codes_replace_confirm')),
              )
              .onPressed,
          isNotNull,
        );
        connectivity.online = false;
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('queue_codes_replace_sheet_offline')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<DawrDestructiveButton>(
                find.byKey(const Key('queue_codes_replace_confirm')),
              )
              .onPressed,
          isNull,
        );

        // Close sheet; replace button on screen is also disabled.
        await tapKey(tester, const Key('queue_codes_replace_cancel'));
        expect(
          tester
              .widget<DawrDestructiveButton>(
                find.byKey(const Key('queue_codes_replace')),
              )
              .onPressed,
          isNull,
        );
      },
    );
  });

  group('Navigation, first Queue creation, and role guards', () {
    testWidgets('creating the first Queue opens its codes screen', (
      tester,
    ) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final caller = CallerIdentity(
        uid: 'fresh_admin',
        role: CallerRole.serviceProvider,
        displayName: 'Admin',
        emailVerified: true,
        lastAuthAt: now,
      );
      final org = backend.createOrganization(
        caller,
        requestId: '00000000-0000-4000-8000-000000000001',
        nameEn: 'Fresh Clinic',
        category: OrganizationCategory.clinic,
      );
      final auth = FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: makeUser('fresh_admin'),
        initialProfile: makeAdminProfile(uid: 'fresh_admin', orgId: org.orgId),
      );
      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        initialLocation: AppRoutes.adminOverview,
      );

      await tapKey(tester, const Key('admin_overview_add_queue'));
      expect(find.byKey(const Key('queue_new_screen')), findsOneWidget);

      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('queue_field_name_en')),
          matching: find.byType(TextField),
        ),
        'Reception',
      );
      await tester.pumpAndSettle();
      await tapKey(tester, const Key('queue_editor_review_button'));
      await tapKey(tester, const Key('queue_confirm_submit'));

      expect(find.byKey(const Key('queue_codes_screen')), findsOneWidget);
      expect(
        find.byKey(const Key('queue_codes_created_notice')),
        findsOneWidget,
      );
    });

    testWidgets(
      'directory QR and code button opens QueueCodesScreen for that Queue',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueues,
        );

        await tapKey(
          tester,
          const Key('directory_queue_codes_${FakeBackend.primaryQueueId}'),
        );
        expect(find.byKey(const Key('queue_codes_screen')), findsOneWidget);
      },
    );

    testWidgets(
      'archived or unknown Queue shows unavailable state; Staff and Customer cannot reach codes route',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final adminAuth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: adminAuth,
          initialLocation: AppRoutes.adminQueueCodes(
            FakeBackend.archivedQueueId,
          ),
        );
        expect(
          find.byKey(const Key('queue_unavailable_state')),
          findsOneWidget,
        );

        final staffAuth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.demoStaffUid),
          initialProfile: makeStaffProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: staffAuth,
          initialLocation: AppRoutes.adminQueueCodes(
            FakeBackend.primaryQueueId,
          ),
        );
        expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
        expect(find.byKey(const Key('queue_codes_screen')), findsNothing);

        final custAuth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser('cust_1'),
          initialProfile: makeCustomerProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: custAuth,
          initialLocation: AppRoutes.adminQueueCodes(
            FakeBackend.primaryQueueId,
          ),
        );
        expect(find.byKey(const Key('dawr_customer_shell')), findsOneWidget);
        expect(find.byKey(const Key('queue_codes_screen')), findsNothing);
      },
    );

    testWidgets(
      'code changed on another device closes open replace confirm sheet',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueueCodes(
            FakeBackend.primaryQueueId,
          ),
        );

        await tapKey(tester, const Key('queue_codes_replace'));
        expect(
          find.byKey(const Key('queue_codes_replace_sheet')),
          findsOneWidget,
        );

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
          find.byKey(const Key('queue_codes_replace_sheet')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'system back clears the first-Queue created notice so reopening codes hides it (AIR-146-001)',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final caller = CallerIdentity(
          uid: 'fresh_admin_back',
          role: CallerRole.serviceProvider,
          displayName: 'Admin',
          emailVerified: true,
          lastAuthAt: now,
        );
        final org = backend.createOrganization(
          caller,
          requestId: '00000000-0000-4000-8000-000000000001',
          nameEn: 'Back Test Clinic',
          category: OrganizationCategory.clinic,
        );
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser('fresh_admin_back'),
          initialProfile: makeAdminProfile(
            uid: 'fresh_admin_back',
            orgId: org.orgId,
          ),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminOverview,
        );

        await tapKey(tester, const Key('admin_overview_add_queue'));
        await tester.enterText(
          find.descendant(
            of: find.byKey(const Key('queue_field_name_en')),
            matching: find.byType(TextField),
          ),
          'Reception',
        );
        await tester.pumpAndSettle();
        await tapKey(tester, const Key('queue_editor_review_button'));
        await tapKey(tester, const Key('queue_confirm_submit'));

        expect(find.byKey(const Key('queue_codes_screen')), findsOneWidget);
        expect(
          find.byKey(const Key('queue_codes_created_notice')),
          findsOneWidget,
        );

        // Leave via Android system back rather than the app-bar button.
        final navigator = tester.state<NavigatorState>(
          find.byType(Navigator).first,
        );
        await navigator.maybePop();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('queue_directory_screen')), findsOneWidget);

        // Reopen the same Queue's codes from the directory: notice must stay gone.
        final codesButton = find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith(
                'directory_queue_codes_',
              ),
        );
        await tapKey(tester, codesButton.evaluate().single.widget.key!);
        expect(find.byKey(const Key('queue_codes_screen')), findsOneWidget);
        expect(
          find.byKey(const Key('queue_codes_created_notice')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'rapid double tap on Replace codes opens only one confirmation sheet (AIR-146-002)',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueueCodes(
            FakeBackend.primaryQueueId,
          ),
        );

        final button = find.byKey(const Key('queue_codes_replace'));
        await tester.ensureVisible(button);
        await tester.pump();
        final onPressed = tester
            .widget<DawrDestructiveButton>(button)
            .onPressed!;
        // Invoke twice synchronously before the modal barrier mounts.
        onPressed();
        onPressed();
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('queue_codes_replace_sheet')),
          findsOneWidget,
        );

        // Closing the single sheet must keep the live-change guard intact.
        await tapKey(tester, const Key('queue_codes_replace_cancel'));
        expect(
          find.byKey(const Key('queue_codes_replace_sheet')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'idempotent retry of first Queue creation still opens QueueCodesScreen (AIR-146-003)',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
        final caller = CallerIdentity(
          uid: 'fresh_admin_retry',
          role: CallerRole.serviceProvider,
          displayName: 'Admin',
          emailVerified: true,
          lastAuthAt: now,
        );
        final org = backend.createOrganization(
          caller,
          requestId: '00000000-0000-4000-8000-000000000001',
          nameEn: 'Retry Clinic',
          category: OrganizationCategory.clinic,
        );
        final auth = FakeAuthRepository(
          clock: FixedClock(now),
          initialUser: makeUser('fresh_admin_retry'),
          initialProfile: makeAdminProfile(
            uid: 'fresh_admin_retry',
            orgId: org.orgId,
          ),
        );
        var commitAndDrop = true;
        await pumpDawrApp(
          tester,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminOverview,
          organizationRepositoryFor: (ref) {
            final inner = FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            );
            return _InterceptingRegenerateRepository(
              inner,
              onRegenerate: (orgId, queueId) =>
                  inner.regenerateQueueCode(orgId: orgId, queueId: queueId),
              onCreateQueue:
                  ({
                    required requestId,
                    required orgId,
                    nameAr,
                    nameEn,
                    prefix,
                    defaultServiceMinutes,
                    alertThreshold,
                    graceTimerMinutes,
                    capacityCap,
                  }) async {
                    final created = await inner.createQueue(
                      requestId: requestId,
                      orgId: orgId,
                      nameAr: nameAr,
                      nameEn: nameEn,
                      prefix: prefix,
                      defaultServiceMinutes: defaultServiceMinutes,
                      alertThreshold: alertThreshold,
                      graceTimerMinutes: graceTimerMinutes,
                      capacityCap: capacityCap,
                    );
                    if (commitAndDrop) {
                      commitAndDrop = false;
                      throw const ApiFailure(errorCode: 'service_unavailable');
                    }
                    return created;
                  },
            );
          },
        );

        await tapKey(tester, const Key('admin_overview_add_queue'));
        await tester.enterText(
          find.descendant(
            of: find.byKey(const Key('queue_field_name_en')),
            matching: find.byType(TextField),
          ),
          'Reception',
        );
        await tester.pumpAndSettle();
        await tapKey(tester, const Key('queue_editor_review_button'));
        await tapKey(tester, const Key('queue_confirm_submit'));

        expect(find.byKey(const Key('queue_create_uncertain')), findsOneWidget);

        // Retry replays the committed requestId after the Queue is already live.
        await tapKey(tester, const Key('queue_try_again'));
        expect(find.byKey(const Key('queue_codes_screen')), findsOneWidget);
        expect(
          find.byKey(const Key('queue_codes_created_notice')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'offline banner during unconfirmed replacement does not claim view/copy/save are available (AIR-146-004)',
      (tester) async {
        final backend = FakeBackend(clock: FixedClock(now));
        addTearDown(backend.close);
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
          authRepository: auth,
          connectivity: connectivity,
          initialLocation: AppRoutes.adminQueueCodes(
            FakeBackend.primaryQueueId,
          ),
          organizationRepositoryFor: (ref) {
            final inner = FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            );
            return _InterceptingRegenerateRepository(
              inner,
              onRegenerate: (_, _) async =>
                  throw const ApiFailure(errorCode: 'service_unavailable'),
            );
          },
        );

        await tapKey(tester, const Key('queue_codes_replace'));
        await tapKey(tester, const Key('queue_codes_replace_confirm'));
        expect(find.byKey(const Key('queue_codes_uncertain')), findsOneWidget);

        connectivity.online = false;
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('queue_codes_offline_note')),
          findsOneWidget,
        );
        expect(
          find.textContaining('You can still view, copy, and save'),
          findsNothing,
        );
        expect(
          find.textContaining('Connect to check the current codes'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'replacement immediately displays, copies, and uses returned code even when stream lags (AIR-146-005)',
      (tester) async {
        final copiedTexts = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
              if (call.method == 'Clipboard.setData') {
                final args = call.arguments as Map<dynamic, dynamic>;
                copiedTexts.add(args['text'] as String);
              }
              return null;
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null),
        );

        final clock = FixedClock(now);
        final backend = FakeBackend(clock: clock);
        addTearDown(backend.close);
        final exporter = FakeFileExportAdapter();
        final auth = FakeAuthRepository(
          clock: clock,
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeAdminProfile(),
        );
        final oldCode = FakeBackend.primaryCode;
        const returnedCode = 'N8T3Q6';
        const returnedUrl = 'https://dawr-staging.web.app/q/$returnedCode';

        await pumpDawrApp(
          tester,
          clock: clock,
          backend: backend,
          authRepository: auth,
          fileExportAdapter: exporter,
          initialLocation: AppRoutes.adminQueueCodes(
            FakeBackend.primaryQueueId,
          ),
          organizationRepositoryFor: (ref) {
            final inner = FakeOrganizationRepository(
              backend: ref.watch(fakeBackendProvider),
              caller: ref.watch(providerCallerProvider)!,
            );
            return _InterceptingRegenerateRepository(
              inner,
              onRegenerate: (_, queueId) async => RegenerateQueueCodeResult(
                queueId: queueId,
                fallbackCode: returnedCode,
                qrUrl: returnedUrl,
                updatedAt: now.add(const Duration(seconds: 1)),
              ),
            );
          },
        );

        expect(find.text(formatQueueCodePairs(oldCode)), findsOneWidget);

        // API-13 returns N8T3Q6 while watchOrganizationAndQueues still holds oldCode.
        await tapKey(tester, const Key('queue_codes_replace'));
        await tapKey(tester, const Key('queue_codes_replace_confirm'));

        expect(find.text(formatQueueCodePairs(returnedCode)), findsOneWidget);
        expect(find.text(formatQueueCodePairs(oldCode)), findsNothing);
        expect(
          tester
              .widget<QueueQrView>(find.byKey(const Key('queue_codes_qr')))
              .qrUrl,
          returnedUrl,
        );

        // Copy uses the newly returned code, not the stale stream code.
        await tapKey(tester, const Key('queue_codes_copy'));
        expect(copiedTexts, [returnedCode]);

        // Once the stream advances to a newer rotation, the screen yields to it.
        clock.time = now.add(const Duration(seconds: 5));
        final rotated = backend.regenerateQueueCode(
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
          find.text(formatQueueCodePairs(rotated.fallbackCode)),
          findsOneWidget,
        );
        expect(find.text(formatQueueCodePairs(returnedCode)), findsNothing);
        expect(
          tester
              .widget<QueueQrView>(find.byKey(const Key('queue_codes_qr')))
              .qrUrl,
          rotated.qrUrl,
        );
      },
    );
  });
}

final class _InterceptingRegenerateRepository
    implements OrganizationRepository {
  _InterceptingRegenerateRepository(
    this.inner, {
    required this.onRegenerate,
    this.onWatchOrg,
    this.onCreateQueue,
  });

  final OrganizationRepository inner;
  final Future<RegenerateQueueCodeResult> Function(String orgId, String queueId)
  onRegenerate;
  final Stream<LiveSnapshot<OrganizationAndQueues>> Function(
    String orgId, {
    bool includeArchived,
  })?
  onWatchOrg;
  final Future<QueueConfig> Function({
    required String requestId,
    required String orgId,
    String? nameAr,
    String? nameEn,
    String? prefix,
    int? defaultServiceMinutes,
    int? alertThreshold,
    int? graceTimerMinutes,
    int? capacityCap,
  })?
  onCreateQueue;

  @override
  Future<RegenerateQueueCodeResult> regenerateQueueCode({
    required String orgId,
    required String queueId,
  }) => onRegenerate(orgId, queueId);

  @override
  Future<ArchiveQueueResult> archiveQueue({
    required String orgId,
    required String queueId,
  }) => inner.archiveQueue(orgId: orgId, queueId: queueId);

  @override
  Future<StaffMember> assignStaffQueues({
    required String orgId,
    required String staffUid,
    required List<String> assignedQueueIds,
  }) => inner.assignStaffQueues(
    orgId: orgId,
    staffUid: staffUid,
    assignedQueueIds: assignedQueueIds,
  );

  @override
  Future<Organization> createOrganization({
    required String requestId,
    String? nameAr,
    String? nameEn,
    required OrganizationCategory category,
  }) => inner.createOrganization(
    requestId: requestId,
    nameAr: nameAr,
    nameEn: nameEn,
    category: category,
  );

  @override
  Future<QueueConfig> createQueue({
    required String requestId,
    required String orgId,
    String? nameAr,
    String? nameEn,
    String? prefix,
    int? defaultServiceMinutes,
    int? alertThreshold,
    int? graceTimerMinutes,
    int? capacityCap,
  }) =>
      onCreateQueue?.call(
        requestId: requestId,
        orgId: orgId,
        nameAr: nameAr,
        nameEn: nameEn,
        prefix: prefix,
        defaultServiceMinutes: defaultServiceMinutes,
        alertThreshold: alertThreshold,
        graceTimerMinutes: graceTimerMinutes,
        capacityCap: capacityCap,
      ) ??
      inner.createQueue(
        requestId: requestId,
        orgId: orgId,
        nameAr: nameAr,
        nameEn: nameEn,
        prefix: prefix,
        defaultServiceMinutes: defaultServiceMinutes,
        alertThreshold: alertThreshold,
        graceTimerMinutes: graceTimerMinutes,
        capacityCap: capacityCap,
      );

  @override
  Future<CreateStaffInviteResult> createStaffInvite({
    required String requestId,
    required String orgId,
    required List<String> assignedQueueIds,
    String? email,
  }) => inner.createStaffInvite(
    requestId: requestId,
    orgId: orgId,
    assignedQueueIds: assignedQueueIds,
    email: email,
  );

  @override
  Future<DeleteOrganizationResult> deleteOrganization({
    required String orgId,
    required String confirmPhrase,
  }) => inner.deleteOrganization(orgId: orgId, confirmPhrase: confirmPhrase);

  @override
  Future<RedeemStaffInviteResult> redeemStaffInvite(String inviteCode) =>
      inner.redeemStaffInvite(inviteCode);

  @override
  Future<void> removeStaffMember({
    required String orgId,
    required String staffUid,
  }) => inner.removeStaffMember(orgId: orgId, staffUid: staffUid);

  @override
  Future<void> revokeStaffInvite({
    required String orgId,
    required String inviteId,
  }) => inner.revokeStaffInvite(orgId: orgId, inviteId: inviteId);

  @override
  Future<Organization> updateOrganization({
    required String orgId,
    FieldPatch<String?> nameAr = const FieldPatch.keep(),
    FieldPatch<String?> nameEn = const FieldPatch.keep(),
    OrganizationCategory? category,
  }) => inner.updateOrganization(
    orgId: orgId,
    nameAr: nameAr,
    nameEn: nameEn,
    category: category,
  );

  @override
  Future<QueueConfig> updateQueueConfig({
    required String orgId,
    required String queueId,
    FieldPatch<String?> nameAr = const FieldPatch.keep(),
    FieldPatch<String?> nameEn = const FieldPatch.keep(),
    String? prefix,
    int? defaultServiceMinutes,
    int? alertThreshold,
    int? graceTimerMinutes,
    FieldPatch<int?> capacityCap = const FieldPatch.keep(),
  }) => inner.updateQueueConfig(
    orgId: orgId,
    queueId: queueId,
    nameAr: nameAr,
    nameEn: nameEn,
    prefix: prefix,
    defaultServiceMinutes: defaultServiceMinutes,
    alertThreshold: alertThreshold,
    graceTimerMinutes: graceTimerMinutes,
    capacityCap: capacityCap,
  );

  @override
  Stream<LiveSnapshot<OrganizationAndQueues>> watchOrganizationAndQueues(
    String orgId, {
    bool includeArchived = false,
  }) =>
      onWatchOrg?.call(orgId, includeArchived: includeArchived) ??
      inner.watchOrganizationAndQueues(orgId, includeArchived: includeArchived);

  @override
  Stream<LiveSnapshot<OrganizationTeam>> watchOrganizationTeam(String orgId) =>
      inner.watchOrganizationTeam(orgId);
}
