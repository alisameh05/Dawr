import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/account_deletion_harness.dart';
import 'support/account_entry_harness.dart'
    show buttonLabeled, isButtonEnabled, testNow, testPassword, unavailable;
import 'support/app_harness.dart';
import 'support/screen_checks.dart';
import 'support/snapshot_repository.dart';

/// Every state of deleting an account, in both languages and themes and at 1×
/// and 2× text.
void main() {
  eachScreenVariant('What a Customer loses', (tester, look) async {
    final world = await look.open(tester, withTickets: true);
    final m = look.messages;
    await look.expectSound(
      tester,
      shows: [
        m.deleteAccountAction,
        m.deleteAccountTitle,
        m.deleteAccountPermanent,
        m.deleteAccountTicketsHeading,
        // The longest names there are.
        look.pick(
          en:
              'Central Office for Student Affairs, International Programs and '
              'Institutes',
          ar:
              'الإدارة المركزية لشؤون التعليم والطلاب للمعاهد والبرامج '
              'الدولية',
        ),
        m.ticketStatusWaiting,
        m.ticketStatusCalled,
        m.deleteAccountServing,
        m.deleteAccountHistory,
        m.deleteAccountErasure(look.pick(en: '24', ar: '٢٤')),
        look.confirmLabel,
        m.deleteAccountConfirmHint,
        m.deleteAccountConfirmAction,
        m.cancelAction,
      ],
    );

    await tester.ensureVisible(findField(look.confirmLabel));
    await tester.enterText(findField(look.confirmLabel), 'DELETE');
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(findField(look.confirmLabel));
    expect(field.textDirection, TextDirection.ltr);
    expect(field.textCapitalization, TextCapitalization.none);
    expect(field.autocorrect, isFalse);
    expect(isButtonEnabled(tester, m.deleteAccountConfirmAction), isTrue);
    await look.expectSound(tester, shows: [m.deleteAccountConfirmAction]);

    look.connectivity.online = false;
    await tester.pumpAndSettle();
    // The banner is live too.
    await look.expectSound(
      tester,
      shows: [m.deleteAccountOffline],
      announces: null,
    );
    expect(world.auth.deletions, 0);
  });

  eachScreenVariant('What a Staff member loses', (tester, look) async {
    await look.open(tester, person: Person.staff, orgId: 'org_registrar');
    final m = look.messages;
    final venue = look.pick(
      en:
          'Central Office for Student Affairs, International Programs and '
          'Institutes',
      ar: 'الإدارة المركزية لشؤون التعليم والطلاب للمعاهد والبرامج الدولية',
    );
    await look.expectSound(
      tester,
      shows: [
        m.deleteAccountStaffEnds(venue),
        m.deleteAccountVenueContinues(venue),
        m.deleteAccountConfirmAction,
      ],
    );
  });

  eachScreenVariant('An Admin’s order', (tester, look) async {
    await look.open(tester, person: Person.admin, orgId: 'org_registrar');
    final m = look.messages;
    await look.expectSound(
      tester,
      shows: [
        m.deleteAccountOwnerTitle(
          look.pick(
            en:
                'Central Office for Student Affairs, International Programs '
                'and Institutes',
            ar:
                'الإدارة المركزية لشؤون التعليم والطلاب للمعاهد والبرامج '
                'الدولية',
          ),
        ),
        m.deleteAccountOwnerBody,
        look.pick(en: '1.', ar: '١.'),
        m.deleteAccountOwnerCloseQueues,
        m.deleteAccountOwnerDeleteOrganization,
        m.deleteAccountOwnerReturn,
        m.deleteAccountOwnerDeleteOrgAction,
        m.cancelAction,
      ],
      // Overview already loaded the Organization, so this screen opens
      // directly on the Admin's order without replacing a checking step.
      announces: '',
    );
  });

  eachScreenVariant('Checking and a failed check', (tester, look) async {
    final world = await look.create();
    final repository = world.ticketsAnswering(
      const LiveSnapshot([], isFromCache: true, serverAttempted: false),
    );
    await look.start(tester, world, repository: repository);
    final m = look.messages;
    await look.expectSound(
      tester,
      shows: [m.deleteAccountChecking, m.deleteAccountConfirmAction],
      announces: m.deleteAccountChecking,
    );
    repository.tickets.fail(const ApiFailure(errorCode: 'forbidden_role'));
    await tester.pumpAndSettle();
    await look.expectSound(
      tester,
      shows: [m.deleteAccountReadFailed, m.retryAction],
      announces: m.deleteAccountReadFailed,
    );
  });

  eachScreenVariant('Signing in again with a password', (tester, look) async {
    final world = await look.create();
    world.clock.time = testNow.add(const Duration(minutes: 10));
    await look.start(tester, world);
    final m = look.messages;
    await look.expectSound(
      tester,
      shows: [
        m.deleteAccountSignInTitle,
        m.deleteAccountSignInBody(look.pick(en: '5 minutes', ar: '٥ دقائق')),
        m.passwordLabel,
        m.deleteAccountSignInAction,
        m.cancelAction,
      ],
    );

    await tester.ensureVisible(findField(m.passwordLabel));
    await tester.enterText(findField(m.passwordLabel), 'wrong password');
    await look.tap(tester, m.deleteAccountSignInAction, settles: true);
    await look.expectSound(
      tester,
      shows: [m.deleteAccountWrongPassword],
      announces: m.deleteAccountWrongPassword,
    );

    final gate = world.auth.reauthGate = Completer<void>();
    await tester.enterText(findField(m.passwordLabel), testPassword);
    await look.tap(tester, m.deleteAccountSignInAction, settles: true);
    await look.expectSound(
      tester,
      shows: [m.signInPending],
      announces: m.signInPending,
    );
    gate.complete();
    await tester.pumpAndSettle();
    final done = m.deleteAccountSignInDone(look.word);
    await look.expectSound(tester, shows: [done], announces: done);
  });

  eachScreenVariant('Signing in again with Google', (tester, look) async {
    final world = await look.create(withGoogle: true);
    world.clock.time = testNow.add(const Duration(minutes: 10));
    world.auth.reauthErrors.add(StateError('closed'));
    await look.start(tester, world);
    final m = look.messages;
    final google = PaperPassFormat(look.language).identifier('Google');
    await look.tap(tester, m.continueWithGoogle(google), settles: true);
    final failed = m.deleteAccountGoogleFailed(google);
    await look.expectSound(
      tester,
      shows: [failed, m.continueWithGoogle(google)],
      announces: failed,
    );
  });

  eachScreenVariant('Pending, unconfirmed and checked', (tester, look) async {
    final world = await look.open(tester);
    final m = look.messages;
    final reply = world.auth.deleteGate = Completer<void>();
    world.auth
      ..deleteErrors.add(unavailable)
      ..refreshErrors.add(unavailable);
    await look.submit(tester);
    await look.expectSound(
      tester,
      shows: [m.deleteAccountPending, m.deleteAccountPendingBody],
      announces: m.deleteAccountPending,
    );

    reply.complete();
    await tester.pumpAndSettle();
    await look.expectSound(
      tester,
      shows: [
        m.deleteAccountUnknownTitle,
        m.deleteAccountUnknownBody,
        m.deleteAccountCheckAction,
      ],
      announces: m.deleteAccountUnknownBody,
    );

    final check = world.auth.refreshGate = Completer<void>();
    await look.tap(tester, m.deleteAccountCheckAction, settles: true);
    await look.expectSound(
      tester,
      shows: [m.deleteAccountCheckPending],
      announces: m.deleteAccountCheckPending,
    );
    check.complete();
    await tester.pumpAndSettle();
    await look.expectSound(
      tester,
      shows: [m.deleteAccountCheckFailed, m.signOutAction],
      announces: m.deleteAccountCheckFailed,
    );

    world.auth.inner.setUserProfile(world.uid, null);
    await look.tap(tester, m.deleteAccountCheckAction, settles: true);
    await look.expectSound(
      tester,
      shows: [m.deleteAccountUnfinished, m.signOutAction],
      announces: m.deleteAccountUnfinished,
    );
  });

  eachScreenVariant('The receipt', (tester, look) async {
    await look.open(tester, withTickets: true);
    final m = look.messages;
    await look.typeWord(tester);
    final button = find.text(m.deleteAccountConfirmAction);
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    // With reduced motion the route arrives at once. Two more frames let the
    // focus leave the form it replaced, and then nothing may move.
    await tester.pump();
    final route = ModalRoute.of(tester.element(receiptScreen))!;
    expect(route.animation!.isCompleted, isTrue);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.pump(const Duration(milliseconds: 40));
    expect(tester.hasRunningAnimations, isFalse);
    await look.expectSound(
      tester,
      shows: [
        m.accountDeletedTitle,
        m.accountDeletedBody,
        look.pick(en: '2 tickets were canceled.', ar: 'أُلغيت تذكرتان.'),
        m.accountDeletedHistory,
        m.deleteAccountErasure(look.pick(en: '24', ar: '٢٤')),
        m.signInAction,
        m.privacyTitle,
        m.languageArabic,
        m.languageEnglish,
      ],
      announces: m.accountDeletedBody,
    );
  });

  eachScreenVariant('Settings keeps it apart from Sign out', (
    tester,
    look,
  ) async {
    final world = await look.create();
    await look.start(tester, world, opensDeletion: false);
    final m = look.messages;
    await look.expectSound(
      tester,
      shows: [m.signOutAction, m.deleteAccountAction],
    );
    final signOut = tester.getRect(buttonLabeled(m.signOutAction));
    final delete = tester.getRect(buttonLabeled(m.deleteAccountAction));
    expect(
      delete.top - signOut.bottom,
      greaterThanOrEqualTo(PaperPassMetrics.xl),
    );
  });
}

extension on ScreenLook {
  String get word => PaperPassFormat(language).identifier('DELETE');
  String get confirmLabel => messages.deleteAccountConfirmLabel(word);

  Future<DeletionWorld> create({
    Person person = Person.customer,
    bool withGoogle = false,
    String? orgId,
  }) => DeletionWorld.create(
    person: person,
    withGoogle: withGoogle,
    language: language,
    orgId: orgId ?? 'org_university',
  );

  Future<DeletionWorld> open(
    WidgetTester tester, {
    Person person = Person.customer,
    bool withTickets = false,
    String? orgId,
  }) async {
    final world = await create(person: person, orgId: orgId);
    if (withTickets) world.takeTickets();
    await start(tester, world);
    return world;
  }

  /// Opens Settings as [world]'s person does, then the delete screen.
  Future<void> start(
    WidgetTester tester,
    DeletionWorld world, {
    SnapshotRepository? repository,
    bool opensDeletion = true,
  }) async {
    await pump(
      tester,
      clock: world.clock,
      authRepository: world.auth,
      backend: world.backend,
      customerRepository: repository,
    );
    await tap(
      tester,
      world.person == Person.customer
          ? messages.navCustomerAccount
          : messages.settingsTitle,
    );
    if (opensDeletion) await tap(tester, messages.deleteAccountAction);
    // The banners about the Tickets' turns end by themselves.
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  }

  Future<void> submit(WidgetTester tester) async {
    await typeWord(tester);
    await tap(tester, messages.deleteAccountConfirmAction, settles: true);
  }

  Future<void> typeWord(WidgetTester tester) async {
    await tester.ensureVisible(findField(confirmLabel));
    await tester.enterText(findField(confirmLabel), 'DELETE');
    await tester.pumpAndSettle();
  }
}
