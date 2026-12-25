import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/customer_ticket.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_harness.dart';

/// The uid [Look.pump] signs in for `user: 'customer'`.
const variantCustomer = 'design_customer';

typedef VariantBody = Future<void> Function(WidgetTester tester, Look look);

/// Runs [body] in both languages, both themes and at 1× and 2× text.
void eachVariant(String description, VariantBody body) {
  for (final brightness in Brightness.values) {
    for (final language in ['en', 'ar']) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('$description (${brightness.name} $language ${scale}x)', (
          tester,
        ) async {
          final semantics = tester.ensureSemantics();
          await body(tester, Look(language, brightness, scale));
          expect(tester.takeException(), isNull);
          semantics.dispose();
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }
    }
  }
}

final class Look {
  const Look(this.language, this.brightness, this.textScale);

  final String language;
  final Brightness brightness;
  final double textScale;

  T pick<T>({required T en, required T ar}) => language == 'ar' ? ar : en;

  /// Pumps the app signed in as [user], or signed out when it is null.
  Future<FakeBackend> pump(
    WidgetTester tester, {
    String? user,
    ConnectivitySource? connectivity,
    CustomerTicketRepository? customerRepository,
    NotificationPermission? notificationPermission,
    String? initialLocation,
    Size viewport = const Size(390, 884),
    DateTime? time,
  }) async {
    final now = time ?? DateTime.utc(2026, 12, 20, 12);
    final clock = FixedClock(now);
    final isMember = user == 'staff' || user == 'admin';
    final uid = user == 'admin' ? FakeBackend.primaryAdminUid : 'design_$user';
    final auth = FakeAuthRepository(
      clock: clock,
      initialUser: user == null ? null : AuthUser(uid: uid, lastAuthAt: now),
      initialProfile: user == null || user == 'new'
          ? null
          : UserAccount(
              uid: uid,
              role: user == 'customer'
                  ? AccountRole.customer
                  : AccountRole.serviceProvider,
              displayName: 'Nour',
              language: language,
              orgId: isMember ? FakeBackend.primaryOrgId : null,
              memberRole: switch (user) {
                'staff' => MemberRole.staff,
                'admin' => MemberRole.admin,
                _ => null,
              },
              assignedQueueIds: [
                if (user == 'staff') FakeBackend.primaryQueueId,
              ],
              hasFcmToken: false,
              createdAt: now,
              updatedAt: now,
            ),
    );
    addTearDown(auth.dispose);
    await pumpDawrApp(
      tester,
      clock: clock,
      authRepository: auth,
      locales: [Locale(language)],
      brightness: brightness,
      textScale: textScale,
      connectivity: connectivity,
      customerRepository: customerRepository,
      notificationPermission: notificationPermission,
      initialLocation: initialLocation,
      viewport: viewport,
    );
    return ProviderScope.containerOf(
      tester.element(find.byType(Navigator).first),
    ).read(fakeBackendProvider);
  }
}
