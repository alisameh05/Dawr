import 'package:dawr/app.dart';
import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/request_id.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/core/presentation/request_id_provider.dart';
import 'package:dawr/dev/fake_repository_overrides.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/features/queue_ops/data/fake_queue_ops_repository.dart';
import 'package:dawr/features/queue_ops/queue_ops.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_harness.dart';
import 'fake_device_permissions.dart';
import 'flaky_queue_ops_repository.dart';

/// A running app signed in as Staff on the seeded Certificates Window desk.
typedef StaffDeskApp = ({
  ProviderContainer container,
  FakeBackend backend,
  FakeAuthRepository auth,
});

final staffDeskNow = DateTime.utc(2026, 12, 20, 12);

/// Pumps the real app as the Staff member `staff_desk` assigned to the seeded
/// `que_certificates` Queue of `org_university`.
///
Future<StaffDeskApp> pumpStaffDesk(
  WidgetTester tester, {
  String language = 'en',
  Brightness brightness = Brightness.light,
  double textScale = 1,
  Clock? clock,
  ConnectivitySource connectivity = const _Connected(),
  FlakyQueueOpsRepository? flaky,
  Size viewport = const Size(390, 884),
}) async {
  final effectiveClock = clock ?? FixedClock(staffDeskNow);
  final user = AuthUser(
    uid: 'staff_desk',
    email: 'staff_desk@example.com',
    emailVerified: true,
    lastAuthAt: staffDeskNow,
  );
  final auth = FakeAuthRepository(
    clock: effectiveClock,
    initialUser: user,
    initialProfile: UserAccount(
      uid: user.uid,
      role: AccountRole.serviceProvider,
      displayName: 'Nour Hassan',
      language: language,
      orgId: 'org_university',
      memberRole: MemberRole.staff,
      assignedQueueIds: const [FakeBackend.primaryQueueId],
      hasFcmToken: false,
      createdAt: staffDeskNow,
      updatedAt: staffDeskNow,
    ),
  );
  final platform = tester.binding.platformDispatcher;
  platform.localesTestValue = [Locale(language)];
  platform.platformBrightnessTestValue = brightness;
  platform.textScaleFactorTestValue = textScale;
  platform.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
    disableAnimations: true,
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
          includeAuth: false,
          includeQueueOps: flaky == null,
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
        requestIdGeneratorProvider.overrideWithValue(_SequentialRequestIds()),
        connectivitySourceProvider.overrideWithValue(connectivity),
        if (flaky != null)
          queueOpsRepositoryProvider.overrideWith(
            (ref) => flaky
              ..bind(
                FakeQueueOpsRepository(
                  backend: ref.watch(fakeBackendProvider),
                  caller: ref.watch(providerCallerProvider)!,
                ),
              ),
          ),
      ],
      child: const DawrApp(),
    ),
  );
  await tester.pumpAndSettle();
  final container = ProviderScope.containerOf(
    tester.element(find.byType(DawrApp)),
  );
  return (
    container: container,
    backend: container.read(fakeBackendProvider),
    auth: auth,
  );
}

final class _Connected implements ConnectivitySource {
  const _Connected();

  @override
  Stream<bool> watchOnline() => Stream.value(true);
}

/// Deterministic UUID v4 values for repeatable assertions.
final class _SequentialRequestIds implements RequestIdGenerator {
  int _next = 1;

  @override
  String next() =>
      '00000000-0000-4000-8000-${(_next++).toString().padLeft(12, '0')}';
}
