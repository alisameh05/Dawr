import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';
import 'package:dawr/features/organization/data/fake_organization_repository.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/flaky_organization_repository.dart';
import 'support/screen_checks.dart';

final _now = DateTime.utc(2026, 12, 20, 12);

FakeAuthRepository _providerAuth(String language) => FakeAuthRepository(
  clock: FixedClock(_now),
  initialUser: AuthUser(
    uid: 'invited_visual',
    email: 'invited@example.com',
    emailVerified: true,
    lastAuthAt: _now,
  ),
  initialProfile: UserAccount(
    uid: 'invited_visual',
    role: AccountRole.serviceProvider,
    displayName: 'Mona Staff',
    language: language,
    orgId: null,
    memberRole: null,
    assignedQueueIds: const [],
    hasFcmToken: false,
    createdAt: _now,
    updatedAt: _now,
  ),
);

Future<FlakyOrganizationHooks> _pumpProviderScreen(
  WidgetTester tester,
  ScreenLook look, {
  FakeBackend? backend,
  FakeAuthRepository? auth,
  Size viewport = const Size(390, 884),
}) async {
  final actualBackend = backend ?? FakeBackend(clock: FixedClock(_now));
  if (backend == null) addTearDown(actualBackend.close);
  final actualAuth = auth ?? _providerAuth(look.language);
  if (auth == null) addTearDown(actualAuth.dispose);
  final hooks = FlakyOrganizationHooks();

  await pumpDawrApp(
    tester,
    clock: FixedClock(_now),
    connectivity: look.connectivity,
    backend: actualBackend,
    authRepository: actualAuth,
    locales: [Locale(look.language)],
    brightness: look.brightness,
    textScale: look.textScale,
    viewport: viewport,
    organizationRepositoryFor: (ref) {
      final caller = ref.watch(providerCallerProvider);
      if (caller == null) return null;
      return FlakyOrganizationRepository(
        FakeOrganizationRepository(
          backend: ref.watch(fakeBackendProvider),
          caller: caller,
        ),
        hooks,
      );
    },
  );
  return hooks;
}

void main() {
  eachScreenVariant('join with invite states meet layout and a11y checks', (
    tester,
    look,
  ) async {
    final m = look.messages;
    final hooks = await _pumpProviderScreen(tester, look);

    // Entry screen.
    await look.expectSound(tester, shows: [m.redeemInviteAction]);
    await look.tap(tester, m.redeemInviteAction, settles: true);
    await look.expectSound(tester, shows: [m.inviteJoinHelp]);

    // Six-character Queue code message.
    final field = find.byKey(const Key('invite_code_field'));
    await tester.enterText(field, 'K7M4P9');
    await tester.pumpAndSettle();
    await look.expectSound(
      tester,
      shows: [m.inviteCodeQueueLength],
      announces: null,
    );

    // Invalid/used/revoked/expired message.
    await tester.enterText(field, 'W4L9R2NP');
    await look.tap(tester, m.inviteJoinAction, settles: true);
    await look.expectSound(
      tester,
      shows: [m.errorInviteInvalidOrExpired],
      announces: m.errorInviteInvalidOrExpired,
    );

    // Offline note disables Join without competing announcement.
    look.connectivity.online = false;
    await tester.pumpAndSettle();
    await look.expectSound(
      tester,
      shows: [m.inviteJoinOffline],
      announces: null,
    );
    look.connectivity.online = true;
    await tester.pumpAndSettle();

    // rate_limited countdown.
    hooks.onRedeem = (_) async => throw const ApiFailure(
      errorCode: 'rate_limited',
      params: {'retryAfterSeconds': 30},
    );
    await look.tap(tester, m.inviteJoinAction);
    expect(tester.binding.transientCallbackCount, 0);
    await look.expectSound(
      tester,
      shows: [m.joinRateLimitTitle, m.joinRetryIn('\u206600:30\u2069')],
      announces: m.joinRateLimitTitle,
    );
  });

  eachScreenVariant(
    'staff_cap, unconfirmed, already_in_org and long-name receipt',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(_now));
      addTearDown(backend.close);
      final m = look.messages;
      final hooks = await _pumpProviderScreen(tester, look, backend: backend);

      await look.tap(tester, m.redeemInviteAction, settles: true);
      final field = find.byKey(const Key('invite_code_field'));
      await tester.enterText(field, 'W4L9R2NP');
      await tester.pumpAndSettle();

      // staff_cap_reached.
      hooks.onRedeem = (_) async =>
          throw const ApiFailure(errorCode: 'staff_cap_reached');
      await look.tap(tester, m.inviteJoinAction, settles: true);
      await look.expectSound(
        tester,
        shows: [m.inviteStaffCapReached, m.inviteJoinBackToEntry],
        announces: m.inviteStaffCapReached,
      );

      // Unconfirmed result and not-a-member-yet feedback.
      hooks.onRedeem = (_) async =>
          throw const ApiFailure(errorCode: 'service_unavailable');
      await look.tap(tester, m.inviteJoinAction, settles: true);
      await look.expectSound(
        tester,
        shows: [m.inviteCheckMembershipAction],
        announces: m.inviteUnconfirmedStatus,
      );
      await look.tap(tester, m.inviteCheckMembershipAction, settles: true);
      await look.expectSound(
        tester,
        shows: [m.inviteNotMemberAfterCheck],
        announces: m.inviteNotMemberAfterCheck,
      );

      // already_in_organization.
      hooks.onRedeem = (_) async =>
          throw const ApiFailure(errorCode: 'already_in_organization');
      await look.tap(tester, m.inviteJoinAction);
      expect(tester.binding.transientCallbackCount, 0);
      await look.expectSound(
        tester,
        shows: [m.errorAlreadyInOrganization, m.inviteAlreadyInOrgAction],
        announces: m.errorAlreadyInOrganization,
      );
      // Go back via check (still no org in this fake scenario).
      await look.tap(tester, m.inviteAlreadyInOrgAction, settles: true);
      await look.expectSound(
        tester,
        shows: [m.inviteAlreadyInOrgStillNone],
        announces: m.inviteAlreadyInOrgStillNone,
      );
    },
  );

  eachScreenVariant(
    'long-name receipt and queue error meet layout and a11y checks',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(_now));
      addTearDown(backend.close);
      final m = look.messages;
      final hooks = await _pumpProviderScreen(tester, look, backend: backend);

      final longInvite = backend.createStaffInvite(
        CallerIdentity(
          uid: 'admin_org_registrar',
          role: CallerRole.serviceProvider,
          displayName: 'Admin',
          emailVerified: true,
          lastAuthAt: _now,
        ),
        requestId: '55555555-5555-4555-8555-555555555555',
        orgId: 'org_registrar',
        assignedQueueIds: const ['que_registrar'],
      );
      hooks.failNextQueuesStream = true;
      await look.tap(tester, m.redeemInviteAction, settles: true);
      await tester.enterText(
        find.byKey(const Key('invite_code_field')),
        longInvite.invite.inviteCode,
      );
      await tester.pumpAndSettle();
      await look.tap(tester, m.inviteJoinAction, settles: true);

      final longName = look.pick(
        en: 'Central Office for Student Affairs, International Programs and Institutes',
        ar: 'الإدارة المركزية لشؤون التعليم والطلاب للمعاهد والبرامج الدولية',
      );
      await look.expectSound(
        tester,
        shows: [m.inviteJoinedTitle, longName, m.inviteJoinedQueuesError],
        announces: m.inviteJoinedAnnounced(longName),
      );
      await look.tap(tester, m.inviteJoinRetryQueues, settles: true);
      await look.expectSound(
        tester,
        shows: [
          longName,
          look.pick(
            en: 'Enrollment, Course Registration and Student Records',
            ar: 'شباك القيد وتسجيل المقررات وإصدار الإفادات للطلاب',
          ),
        ],
        announces: m.inviteJoinedAnnounced(longName),
      );
    },
  );

  testWidgets('join and single-language receipt pass checks at tablet width', (
    tester,
  ) async {
    final look = ScreenLook('en', Brightness.light, 1.0);
    addTearDown(look.connectivity.close);
    final semantics = tester.ensureSemantics();
    final backend = FakeBackend(clock: FixedClock(_now));
    addTearDown(backend.close);
    final invite = backend.createStaffInvite(
      CallerIdentity(
        uid: 'admin_org_clinic',
        role: CallerRole.serviceProvider,
        displayName: 'Clinic Admin',
        emailVerified: true,
        lastAuthAt: _now,
      ),
      requestId: '66666666-6666-4666-8666-666666666666',
      orgId: 'org_clinic',
      assignedQueueIds: const ['que_clinic'],
    );
    await _pumpProviderScreen(
      tester,
      look,
      backend: backend,
      viewport: const Size(834, 1194),
    );
    final m = look.messages;
    await look.tap(tester, m.redeemInviteAction, settles: true);
    await look.expectSound(tester, shows: [m.inviteJoinHelp]);

    await tester.enterText(
      find.byKey(const Key('invite_code_field')),
      invite.invite.inviteCode,
    );
    await tester.pumpAndSettle();
    await look.tap(tester, m.inviteJoinAction, settles: true);
    await look.expectSound(
      tester,
      shows: [m.inviteJoinedTitle, 'عيادة النيل', m.inviteJoinedRoleStaff],
      announces: m.inviteJoinedAnnounced('عيادة النيل'),
    );
    semantics.dispose();
  });

  eachScreenVariant(
    'Customer join field invite guard meets layout and a11y checks',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(_now));
      addTearDown(backend.close);
      final customerRepo = FakeCustomerTicketRepository(
        backend: backend,
        customerUid: 'cust_visual',
        displayLabel: () => 'Nour',
      );
      final auth = FakeAuthRepository(
        clock: FixedClock(_now),
        initialUser: AuthUser(uid: 'cust_visual', lastAuthAt: _now),
        initialProfile: UserAccount(
          uid: 'cust_visual',
          role: AccountRole.customer,
          displayName: 'Nour',
          language: look.language,
          orgId: null,
          memberRole: null,
          assignedQueueIds: const [],
          hasFcmToken: false,
          createdAt: _now,
          updatedAt: _now,
        ),
      );
      addTearDown(auth.dispose);
      final m = look.messages;

      await pumpDawrApp(
        tester,
        clock: FixedClock(_now),
        connectivity: look.connectivity,
        backend: backend,
        authRepository: auth,
        customerRepository: customerRepo,
        locales: [Locale(look.language)],
        brightness: look.brightness,
        textScale: look.textScale,
      );

      await look.tap(tester, m.enterCodeAction, settles: true);
      await tester.enterText(find.byType(TextField), 'W4L9R2NP');
      await tester.pumpAndSettle();
      await look.expectSound(
        tester,
        shows: [m.errorCustomerCannotRedeemInvite, m.signOutAction],
        announces: m.errorCustomerCannotRedeemInvite,
      );
    },
  );
}
