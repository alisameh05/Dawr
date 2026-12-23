import 'dart:async';
import 'dart:ui' show CheckedState;

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_startup_config_repository.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/flaky_auth_repository.dart';

/// Every kind of account that has a profile.
enum _Account { customer, providerWithoutOrg, staff, admin }

void main() {
  group('One Settings for every role', () {
    testWidgets('the Customer Account tab is Settings with the tab bar', (
      tester,
    ) async {
      await _pump(tester, _repository());
      await _openAccountTab(tester);

      expect(find.text('Settings'), findsOneWidget);
      _expectAccountSections();
      expect(_navBar, findsOneWidget);
      expect(find.byType(BackButton), findsNothing);
      expect(find.byTooltip('Back'), findsNothing);
      await _close(tester);
    });

    for (final (tab, name) in [(0, 'Home'), (1, 'History')]) {
      testWidgets('the $name header opens the Account tab, not a second copy', (
        tester,
      ) async {
        await _pump(tester, _repository());
        await tester.tap(find.byKey(Key('dawr_nav_tab_$tab')));
        await tester.pumpAndSettle();
        await _tap(tester, find.text('Settings'));

        _expectAccountSections();
        expect(find.byKey(const Key('dawr_nav_marker_2')), findsOneWidget);
        expect(find.byType(BackButton), findsNothing);
        await _close(tester);
      });
    }

    for (final (account, home) in [
      (_Account.providerWithoutOrg, 'dawr_provider_onboarding'),
      (_Account.staff, 'dawr_staff_shell'),
      (_Account.admin, 'dawr_admin_shell'),
    ]) {
      testWidgets('${account.name} opens the same Settings without Customer '
          'content', (tester) async {
        await _pump(tester, _repository(account: account));
        expect(find.byKey(Key(home)), findsOneWidget);
        await _tap(tester, find.text('Settings'));

        _expectAccountSections();
        expect(_navBar, findsNothing);
        for (final customerOnly in [
          'Home',
          'History',
          'Account',
          'Active pass preview',
          'No active tickets',
        ]) {
          expect(find.text(customerOnly), findsNothing, reason: customerOnly);
        }

        await _tap(tester, find.byType(BackButton));
        expect(find.byKey(Key(home)), findsOneWidget);
        await _close(tester);
      });
    }

    for (final (description, repository, home) in [
      ('signed out', () => _repository(account: null), _welcome),
      (
        'signed in without a role',
        () => _repository(account: null, signedIn: true),
        find.byKey(const Key('dawr_role_selection')),
      ),
      (
        'signed in with a failed account check',
        () => _repository()..profileErrors.add(_refused),
        find.byKey(const Key('dawr_session_error')),
      ),
    ]) {
      testWidgets('Settings shows only Language and Appearance while '
          '$description', (tester) async {
        await _pump(tester, repository());
        expect(home, findsOneWidget);
        await _tap(tester, find.text('Settings'));

        expect(find.text('Language'), findsOneWidget);
        expect(find.text('Appearance'), findsOneWidget);
        for (final accountOnly in [
          'Name',
          'Save name',
          'Privacy policy',
          'Sign out',
          'Retry saving',
        ]) {
          expect(find.text(accountOnly), findsNothing, reason: accountOnly);
        }
        await _close(tester);
      });
    }
  });

  group('Display name', () {
    testWidgets('is saved trimmed and appears in the profile', (tester) async {
      final auth = _repository()..updateGate = Completer<void>();
      await _pump(tester, auth);
      await _openAccountTab(tester);
      expect(_nameText(tester), 'Nour Hassan');
      expect(_isEnabled(tester, 'Save name'), isFalse);

      await _enterName(tester, '  Nour Ali ');
      expect(_isEnabled(tester, 'Save name'), isTrue);
      await _tap(tester, find.text('Save name'));
      expect(auth.profileUpdates, [(displayName: 'Nour Ali', language: null)]);
      expect(find.text('Saving name…'), findsWidgets);
      expect(_isEnabled(tester, 'Saving name…'), isFalse);
      expect(find.text('Name saved'), findsNothing);

      auth.updateGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Saving name…'), findsNothing);
      expect(find.text('Name saved'), findsOneWidget);
      expect(_nameText(tester), 'Nour Ali');
      expect(_isEnabled(tester, 'Save name'), isFalse);
      expect((await _savedProfile(tester, auth)).displayName, 'Nour Ali');
      expect((await _savedProfile(tester, auth)).language, 'en');
      expect(auth.profileUpdates, hasLength(1));

      await _enterName(tester, 'Nour Alia');
      expect(find.text('Name saved'), findsNothing);
      await _close(tester);
    });

    testWidgets('spaces around the saved name are not a change', (
      tester,
    ) async {
      await _pump(tester, _repository());
      await _openAccountTab(tester);
      await _enterName(tester, ' Nour Hassan  ');
      expect(_isEnabled(tester, 'Save name'), isFalse);
      await _close(tester);
    });

    for (final (description, name) in [
      ('nothing', ''),
      ('only spaces', '    '),
      ('1 character inside spaces', '  N  '),
      ('51 characters', 'N' * 51),
    ]) {
      testWidgets('of $description is refused by the field and not sent', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        final auth = _repository();
        await _pump(tester, auth);
        await _openAccountTab(tester);
        await _enterName(tester, name);
        expect(find.text(_nameError), findsNothing);
        await _tap(tester, find.text('Save name'));

        expect(find.text(_nameError), findsOneWidget);
        expect(_announced(tester), [_nameError]);
        expect(_nameFocused(tester), isTrue);
        expect(_nameText(tester), name);
        expect(auth.profileUpdates, isEmpty);

        await _enterName(tester, 'Nour Ali');
        expect(find.text(_nameError), findsNothing);
        await _tap(tester, find.text('Save name'));
        expect((await _savedProfile(tester, auth)).displayName, 'Nour Ali');
        semantics.dispose();
        await _close(tester);
      });
    }

    for (final (length, name) in [(2, 'No'), (50, 'N' * 50)]) {
      testWidgets('of $length characters is accepted', (tester) async {
        final auth = _repository();
        await _pump(tester, auth);
        await _openAccountTab(tester);
        await _enterName(tester, name);
        await _tap(tester, find.text('Save name'));
        expect((await _savedProfile(tester, auth)).displayName, name);
        await _close(tester);
      });
    }

    testWidgets('Done on the keyboard saves under the same rules', (
      tester,
    ) async {
      final connectivity = _connectivity();
      final auth = _repository();
      await _pump(tester, auth, connectivity: connectivity);
      await _openAccountTab(tester);

      await _done(tester);
      expect(auth.profileUpdates, isEmpty, reason: 'unchanged');

      await _enterName(tester, 'N');
      await _done(tester);
      expect(find.text(_nameError), findsOneWidget);
      expect(_nameFocused(tester), isTrue);
      expect(auth.profileUpdates, isEmpty, reason: 'invalid');

      await _enterName(tester, 'Nour Ali');
      connectivity.online = false;
      await tester.pumpAndSettle();
      await _done(tester);
      expect(auth.profileUpdates, isEmpty, reason: 'offline');

      connectivity.online = true;
      await tester.pumpAndSettle();
      expect(auth.profileUpdates, isEmpty, reason: 'reconnected');
      await _done(tester);
      expect(auth.profileUpdates, [(displayName: 'Nour Ali', language: null)]);
      expect(find.text('Name saved'), findsOneWidget);
      await _close(tester);
    });

    testWidgets('keeps the text after a failure, which a later save clears', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final auth = _repository()..updateErrors.add(_unavailable);
      await _pump(tester, auth);
      await _openAccountTab(tester);
      await _enterName(tester, 'Nour Ali');
      await _tap(tester, find.text('Save name'));

      expect(find.text(_unavailableCopy), findsOneWidget);
      expect(_announced(tester), [_unavailableCopy]);
      expect(_nameText(tester), 'Nour Ali');
      expect((await _savedProfile(tester, auth)).displayName, 'Nour Hassan');

      await _tap(tester, find.text('Save name'));
      expect(find.text(_unavailableCopy), findsNothing);
      expect(find.text('Name saved'), findsOneWidget);
      expect((await _savedProfile(tester, auth)).displayName, 'Nour Ali');
      semantics.dispose();
      await _close(tester);
    });

    testWidgets('counts as saved when only the reply was lost', (tester) async {
      final auth = _repository()..lostUpdateResponses.add(_unavailable);
      await _pump(tester, auth);
      await _openAccountTab(tester);
      await _enterName(tester, 'Nour Ali');
      await _tap(tester, find.text('Save name'));

      expect(find.text('Name saved'), findsOneWidget);
      expect(find.text(_unavailableCopy), findsNothing);
      expect(_isEnabled(tester, 'Save name'), isFalse);
      expect(auth.profileUpdates, hasLength(1));
      await _close(tester);
    });

    testWidgets('refused by the server is shown by the field', (tester) async {
      final semantics = tester.ensureSemantics();
      final auth = _repository()
        ..updateErrors.add(
          const ApiFailure(
            errorCode: 'invalid_input',
            params: {'field': 'displayName'},
          ),
        );
      await _pump(tester, auth);
      await _openAccountTab(tester);
      await _enterName(tester, 'Nour Ali');
      await _tap(tester, find.text('Save name'));

      expect(find.text(_nameError), findsOneWidget);
      expect(_announced(tester), [_nameError]);
      expect(_nameFocused(tester), isTrue);
      expect(find.textContaining('displayName'), findsNothing);

      await _enterName(tester, 'Nour Alia');
      expect(find.text(_nameError), findsNothing);
      semantics.dispose();
      await _close(tester);
    });

    testWidgets('cannot be saved offline and is not sent on reconnect', (
      tester,
    ) async {
      final connectivity = _connectivity();
      final auth = _repository();
      await _pump(tester, auth, connectivity: connectivity);
      await _openAccountTab(tester);
      await _enterName(tester, 'Nour Ali');
      connectivity.online = false;
      await tester.pumpAndSettle();

      expect(_isEnabled(tester, 'Save name'), isFalse);
      expect(
        find.text('You’re offline. Connect to the internet to save your name.'),
        findsOneWidget,
      );

      connectivity.online = true;
      await tester.pumpAndSettle();
      expect(find.textContaining('to save your name'), findsNothing);
      expect(_nameText(tester), 'Nour Ali');
      expect(_isEnabled(tester, 'Save name'), isTrue);
      expect(auth.profileUpdates, isEmpty);
      await _close(tester);
    });

    testWidgets('follows another device until the person edits it', (
      tester,
    ) async {
      final auth = _repository();
      await _pump(tester, auth);
      await _openAccountTab(tester);
      auth.inner.setUserProfile('u1', _profile(name: 'Mona Ali'));
      await tester.pumpAndSettle();
      expect(_nameText(tester), 'Mona Ali');
      expect(_isEnabled(tester, 'Save name'), isFalse);

      await _enterName(tester, 'Salma Adel');
      auth.inner.setUserProfile('u1', _profile(name: 'Mona Samir'));
      await tester.pumpAndSettle();
      expect(_nameText(tester), 'Salma Adel');
      expect(_isEnabled(tester, 'Save name'), isTrue);
      await _close(tester);
    });

    testWidgets('typed text survives other tabs, Privacy and scrolling', (
      tester,
    ) async {
      await _pump(tester, _repository());
      await _openAccountTab(tester);
      await _enterName(tester, 'Nour Ali');
      await _tap(tester, find.byKey(const Key('dawr_nav_tab_0')));
      await _openAccountTab(tester);
      await _tap(tester, find.text('Privacy policy'));
      await _tap(tester, find.byType(BackButton));
      tester.view.physicalSize = const Size(390, 400);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(_nameText(tester), 'Nour Ali');
      await _close(tester);
    });

    testWidgets('of the next account replaces the last one', (tester) async {
      final auth = _repository(account: _Account.providerWithoutOrg);
      await _pump(tester, auth);
      await _tap(tester, find.text('Settings'));
      await _enterName(tester, 'Nour Ali');
      auth.inner.setActiveSession(
        user: _user('u2'),
        profile: _profile(
          uid: 'u2',
          account: _Account.providerWithoutOrg,
          name: 'Mona Ali',
        ),
      );
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Settings'));
      expect(_nameText(tester), 'Mona Ali');
      await _close(tester);
    });
  });

  group('Changing the language', () {
    testWidgets('applies at once, then saves to the account', (tester) async {
      final auth = _repository()..updateGate = Completer<void>();
      final preferences = MemoryPreferences();
      await _pump(tester, auth, preferences: preferences);
      await _openAccountTab(tester);
      expect(find.text('Saved to your account'), findsNothing);
      await _tap(tester, find.text('العربية'));

      expect(find.text('الإعدادات'), findsOneWidget);
      expect(await preferences.readString('display.language'), 'ar');
      expect(find.text('جارٍ حفظ اللغة…'), findsOneWidget);
      expect((await _savedProfile(tester, auth)).language, 'en');

      auth.updateGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('جارٍ حفظ اللغة…'), findsNothing);
      expect(find.text('محفوظة في حسابك'), findsOneWidget);
      expect((await _savedProfile(tester, auth)).language, 'ar');
      expect((await _savedProfile(tester, auth)).displayName, 'Nour Hassan');
      expect(auth.languageUpdates, ['ar']);
      await _close(tester);
    });

    testWidgets('stays after a failed save, which only Retry sends again', (
      tester,
    ) async {
      final auth = _repository(language: 'ar')
        ..updateErrors.addAll([_unavailable, _unavailable]);
      await _pump(tester, auth, language: 'ar');
      await _openAccountTab(tester);
      await _tap(tester, find.text('English'));

      expect(find.text('Settings'), findsOneWidget);
      expect(_isChosen(tester, 'English'), isTrue);
      expect(find.text(_languageUnsaved), findsOneWidget);
      expect(find.text('Saved to your account'), findsNothing);
      expect((await _savedProfile(tester, auth)).language, 'ar');

      // Neither coming back to the app nor a new snapshot sends it again.
      _sendToBackgroundAndBack(tester);
      auth.inner.setUserProfile(
        'u1',
        _profile(language: 'ar', name: 'Mona Ali'),
      );
      await tester.pumpAndSettle();
      expect(auth.languageUpdates, ['en']);

      await _tap(tester, find.text('Retry saving'));
      expect(auth.languageUpdates, ['en', 'en']);
      expect(find.text(_languageUnsaved), findsOneWidget);

      await _tap(tester, find.text('Retry saving'));
      expect(auth.languageUpdates, ['en', 'en', 'en']);
      expect(find.text(_languageUnsaved), findsNothing);
      expect(find.text('Retry saving'), findsNothing);
      expect(find.text('Saved to your account'), findsOneWidget);
      expect((await _savedProfile(tester, auth)).language, 'en');
      await _close(tester);
    });

    testWidgets('offline is kept on the device, and reconnecting sends nothing '
        'until Retry', (tester) async {
      final connectivity = _connectivity();
      final auth = _repository();
      await _pump(tester, auth, connectivity: connectivity);
      await _openAccountTab(tester);
      connectivity.online = false;
      await tester.pumpAndSettle();
      await _tap(tester, find.text('العربية'));

      expect(find.text('الإعدادات'), findsOneWidget);
      expect(find.text(_languageUnsavedAr), findsOneWidget);
      expect(_isEnabled(tester, 'إعادة الحفظ'), isFalse);

      connectivity.online = true;
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 1));
      expect(auth.profileUpdates, isEmpty);
      expect(find.text(_languageUnsavedAr), findsOneWidget);
      expect(_isEnabled(tester, 'إعادة الحفظ'), isTrue);

      await _tap(tester, find.text('إعادة الحفظ'));
      expect(auth.languageUpdates, ['ar']);
      expect(find.text('محفوظة في حسابك'), findsOneWidget);
      expect((await _savedProfile(tester, auth)).language, 'ar');
      await _close(tester);
    });

    testWidgets('back to the saved one while offline leaves nothing to save', (
      tester,
    ) async {
      final connectivity = _connectivity();
      final auth = _repository();
      await _pump(tester, auth, connectivity: connectivity);
      await _openAccountTab(tester);
      connectivity.online = false;
      await tester.pumpAndSettle();
      await _tap(tester, find.text('العربية'));
      await _tap(tester, find.text('English'));

      expect(find.text(_languageUnsaved), findsNothing);
      expect(find.text('Retry saving'), findsNothing);
      connectivity.online = true;
      await tester.pumpAndSettle();
      expect(auth.profileUpdates, isEmpty);
      await _close(tester);
    });

    testWidgets('quickly there and back ends with the last choice', (
      tester,
    ) async {
      final auth = _repository(language: 'ar')..updateGate = Completer<void>();
      await _pump(tester, auth, language: 'ar');
      await _openAccountTab(tester);
      await _tap(tester, find.text('English'));
      await _tap(tester, find.text('العربية'));
      await _tap(tester, find.text('English'));
      await _tap(tester, find.text('العربية'));
      await _tap(tester, find.text('English'));
      expect(auth.languageUpdates, ['en'], reason: 'one request at a time');
      expect(find.text('Saving language…'), findsOneWidget);

      auth.updateGate!.complete();
      await tester.pumpAndSettle();
      expect(auth.languageUpdates, ['en', 'en']);
      expect(find.text('Saved to your account'), findsOneWidget);
      expect((await _savedProfile(tester, auth)).language, 'en');
      await _close(tester);
    });

    testWidgets('again during a save is sent even if that save fails', (
      tester,
    ) async {
      final auth = _repository(language: 'ar')
        ..updateGate = Completer<void>()
        ..updateErrors.add(_unavailable);
      await _pump(tester, auth, language: 'ar');
      await _openAccountTab(tester);
      await _tap(tester, find.text('English'));
      await _tap(tester, find.text('العربية'));
      auth.updateGate!.complete();
      await tester.pumpAndSettle();

      expect(auth.languageUpdates, ['en', 'ar']);
      expect(find.text(_languageUnsavedAr), findsNothing);
      expect(find.text('محفوظة في حسابك'), findsOneWidget);
      expect((await _savedProfile(tester, auth)).language, 'ar');
      await _close(tester);
    });

    testWidgets('again during a save waits for Retry once offline', (
      tester,
    ) async {
      final connectivity = _connectivity();
      final auth = _repository()..updateGate = Completer<void>();
      await _pump(tester, auth, connectivity: connectivity);
      await _openAccountTab(tester);
      await _tap(tester, find.text('العربية'));
      await _tap(tester, find.text('English'));
      connectivity.online = false;
      await tester.pumpAndSettle();
      auth.updateGate!.complete();
      auth.updateGate = null;
      await tester.pumpAndSettle();
      connectivity.online = true;
      await tester.pumpAndSettle();

      expect(auth.languageUpdates, ['ar']);
      expect((await _savedProfile(tester, auth)).language, 'ar');
      expect(find.text(_languageUnsaved), findsOneWidget);
      await _tap(tester, find.text('Retry saving'));
      expect((await _savedProfile(tester, auth)).language, 'en');
      await _close(tester);
    });

    testWidgets('counts as saved when only the reply was lost', (tester) async {
      final auth = _repository()..lostUpdateResponses.add(_unavailable);
      await _pump(tester, auth);
      await _openAccountTab(tester);
      await _tap(tester, find.text('العربية'));

      expect((await _savedProfile(tester, auth)).language, 'ar');
      expect(find.text(_languageUnsavedAr), findsNothing);
      expect(find.text('إعادة الحفظ'), findsNothing);
      expect(auth.languageUpdates, ['ar']);
      await _close(tester);
    });

    testWidgets('with the keyboard keeps the focus on the choice', (
      tester,
    ) async {
      await _pump(tester, _repository());
      await _openAccountTab(tester);
      final arabic = find.widgetWithText(RadioListTile<Locale>, 'العربية');
      final english = find.widgetWithText(RadioListTile<Locale>, 'English');
      bool focused(Finder option) => find
          .descendant(
            of: option,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Focus && (widget.focusNode?.hasFocus ?? false),
            ),
          )
          .evaluate()
          .isNotEmpty;
      expect(focused(english), isFalse);
      for (var i = 0; i < 20 && !focused(english); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }
      expect(focused(english), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(find.text('الإعدادات'), findsOneWidget);
      expect(focused(arabic), isTrue);
      expect(focused(english), isFalse);
      await _close(tester);
    });

    testWidgets('sends nothing when the device could not keep it', (
      tester,
    ) async {
      final auth = _repository();
      await _pump(
        tester,
        auth,
        preferences: _DevicePreferences(failWrites: true),
      );
      await _openAccountTab(tester);
      await _tap(tester, find.text('العربية'));

      expect(
        find.text('We couldn’t save this choice on this device. Try again.'),
        findsOneWidget,
      );
      expect(_isChosen(tester, 'English'), isTrue);
      expect(auth.profileUpdates, isEmpty);
      expect(find.text(_languageUnsaved), findsNothing);
      await _close(tester);
    });

    testWidgets('that the device could not keep leaves the last one to retry', (
      tester,
    ) async {
      final preferences = _DevicePreferences();
      final auth = _repository()..updateErrors.add(_unavailable);
      await _pump(tester, auth, preferences: preferences);
      await _openAccountTab(tester);
      await _tap(tester, find.text('العربية'));
      preferences.failWrites = true;
      await _tap(tester, find.text('English'));

      expect(_isChosen(tester, 'العربية'), isTrue);
      expect(find.text(_languageUnsavedAr), findsOneWidget);
      expect(auth.languageUpdates, ['ar']);
      await _tap(tester, find.text('إعادة الحفظ'));
      expect(auth.languageUpdates, ['ar', 'ar']);
      await _close(tester);
    });

    testWidgets('is saved independently of the name', (tester) async {
      final auth = _repository()..updateGate = Completer<void>();
      await _pump(tester, auth);
      await _openAccountTab(tester);
      await _enterName(tester, 'Nour Ali');
      await _tap(tester, find.text('Save name'));
      await _tap(tester, find.text('العربية'));
      expect(auth.profileUpdates, [
        (displayName: 'Nour Ali', language: null),
        (displayName: null, language: 'ar'),
      ]);

      auth.updateGate!.complete();
      await tester.pumpAndSettle();
      final saved = await _savedProfile(tester, auth);
      expect((saved.displayName, saved.language), ('Nour Ali', 'ar'));
      await _close(tester);
    });
  });

  group('Signing in saves the device language', () {
    for (final (device, account) in [('ar', 'en'), ('en', 'ar')]) {
      testWidgets('$device once over $account', (tester) async {
        final auth = _repository(account: null);
        await _pump(tester, auth, language: device);
        auth.inner.setActiveSession(
          user: _user('u1'),
          profile: _profile(language: account),
        );
        await tester.pumpAndSettle();
        expect(auth.languageUpdates, [device]);
        expect((await _savedProfile(tester, auth)).language, device);

        // Another device may choose otherwise. The two must not fight.
        auth.inner.setUserProfile('u1', _profile(language: account));
        await tester.pumpAndSettle();
        _sendToBackgroundAndBack(tester);
        await tester.pumpAndSettle();
        expect(auth.languageUpdates, [device]);
        expect((await _savedProfile(tester, auth)).language, account);
        await _openAccountTab(tester);
        expect(_isChosen(tester, 'English'), device == 'en');
        await _close(tester);
      });
    }

    testWidgets('unless they already match', (tester) async {
      final auth = _repository(language: 'ar');
      await _pump(tester, auth, language: 'ar');
      expect(auth.profileUpdates, isEmpty);
      auth.inner.setUserProfile('u1', _profile(language: 'en'));
      await tester.pumpAndSettle();
      expect(auth.profileUpdates, isEmpty);
      await _close(tester);
    });

    testWidgets('chosen in Settings over the phone’s own', (tester) async {
      final auth = _repository();
      await _pump(
        tester,
        auth,
        preferences: MemoryPreferences({'display.language': 'ar'}),
      );
      expect(auth.languageUpdates, ['ar']);
      await _close(tester);
    });

    testWidgets('for each new sign-in', (tester) async {
      final auth = _repository(language: 'ar');
      await _pump(tester, auth);
      expect(auth.languageUpdates, ['en']);
      await _openAccountTab(tester);
      await _tap(tester, find.text('Sign out'));

      auth.inner.setActiveSession(
        user: _user('u1'),
        profile: _profile(language: 'ar'),
      );
      await tester.pumpAndSettle();
      expect(auth.languageUpdates, ['en', 'en']);

      auth.inner.setActiveSession(
        user: _user('u2'),
        profile: _profile(uid: 'u2', language: 'ar'),
      );
      await tester.pumpAndSettle();
      expect(auth.languageUpdates, ['en', 'en', 'en']);
      expect((await _savedProfile(tester, auth)).uid, 'u2');
      expect((await _savedProfile(tester, auth)).language, 'en');
      await _close(tester);
    });

    testWidgets('only by hand when it started offline', (tester) async {
      final connectivity = _connectivity(online: false);
      final auth = _repository(language: 'ar');
      await _pump(tester, auth, connectivity: connectivity);
      await _openAccountTab(tester);
      expect(find.text(_languageUnsaved), findsOneWidget);

      connectivity.online = true;
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 1));
      expect(auth.profileUpdates, isEmpty);
      await _tap(tester, find.text('Retry saving'));
      expect(auth.languageUpdates, ['en']);
      expect(find.text('Saved to your account'), findsOneWidget);
      await _close(tester);
    });

    testWidgets('and offers Retry when that failed', (tester) async {
      final auth = _repository(language: 'ar')..updateErrors.add(_unavailable);
      await _pump(tester, auth);
      await _openAccountTab(tester);
      expect(auth.languageUpdates, ['en']);
      expect(find.text(_languageUnsaved), findsOneWidget);
      await _tap(tester, find.text('Retry saving'));
      expect((await _savedProfile(tester, auth)).language, 'en');
      await _close(tester);
    });

    testWidgets('once the server has answered, not from the cached profile', (
      tester,
    ) async {
      final auth = _repository()..profileFromCache = true;
      await _pump(tester, auth);
      expect(auth.profileUpdates, isEmpty);

      auth.profileFromCache = false;
      auth.inner.setUserProfile('u1', _profile(language: 'ar'));
      await tester.pumpAndSettle();
      expect(auth.languageUpdates, ['en']);
      await _close(tester);
    });

    testWidgets('chosen while the account could not be read', (tester) async {
      final auth = _repository()..profileErrors.add(_refused);
      await _pump(tester, auth);
      await _tap(tester, find.text('Settings'));
      await _tap(tester, find.text('العربية'));
      expect(auth.profileUpdates, isEmpty);
      await _tap(tester, find.byType(BackButton));
      await _tap(tester, find.text('إعادة المحاولة'));

      expect(_navBar, findsOneWidget);
      expect(auth.languageUpdates, ['ar']);
      await _close(tester);
    });

    testWidgets('chosen after losing access to a profile read before', (
      tester,
    ) async {
      final auth = _repository();
      await _pump(tester, auth);
      auth.failOpenProfileReads(_refused);
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Settings'));
      await _tap(tester, find.text('العربية'));
      await _tap(tester, find.byType(BackButton));
      await _tap(tester, find.text('إعادة المحاولة'));

      expect(_navBar, findsOneWidget);
      expect(auth.languageUpdates, ['ar']);
      await _close(tester);
    });

    testWidgets('but not while maintenance blocks the app', (tester) async {
      final auth = _repository(language: 'ar');
      final config = FakeStartupConfigRepository(
        activated: _startupConfig(maintenance: true),
      );
      await _pump(tester, auth, startupConfig: config);
      expect(find.byType(MaintenanceScreen), findsOneWidget);
      expect(auth.profileUpdates, isEmpty);

      config.setActivated(_startupConfig(maintenance: false));
      await _tap(tester, find.text('Check again'));
      expect(_navBar, findsOneWidget);
      expect(auth.languageUpdates, ['en']);
      await _close(tester);
    });
  });

  group('A language save that outlives its session', () {
    for (final (description, fails) in [('fails', true), ('succeeds', false)]) {
      testWidgets('and $description says nothing to the next account', (
        tester,
      ) async {
        final reply = Completer<void>();
        final auth = _repository()..updateReplyGate = reply;
        if (fails) auth.lostUpdateResponses.add(_unavailable);
        await _pump(tester, auth);
        await _openAccountTab(tester);
        await _tap(tester, find.text('العربية'));
        // Waits for the first save, so it must be dropped with its session.
        await _tap(tester, find.text('English'));
        await _tap(tester, find.text('Sign out'));
        expect(_welcome, findsOneWidget);

        auth.inner.setActiveSession(
          user: _user('u2'),
          profile: _profile(uid: 'u2'),
        );
        await tester.pumpAndSettle();
        await _openAccountTab(tester);
        reply.complete();
        await tester.pumpAndSettle();

        expect(auth.languageUpdates, ['ar']);
        for (final status in [
          'Saving language…',
          'Saved to your account',
          _languageUnsaved,
        ]) {
          expect(find.text(status), findsNothing, reason: status);
        }
        await _close(tester);
      });
    }

    testWidgets('never sends a waiting choice for the next account', (
      tester,
    ) async {
      final auth = _repository()..updateReplyGate = Completer<void>();
      await _pump(tester, auth);
      await _openAccountTab(tester);
      await _tap(tester, find.text('العربية'));
      await _tap(tester, find.text('English'));

      // The reply arrives before the app has noticed the other account.
      auth.inner.setActiveSession(
        user: _user('u2'),
        profile: _profile(uid: 'u2'),
      );
      auth.updateReplyGate!.complete();
      await tester.pumpAndSettle();
      expect(auth.languageUpdates, ['ar']);
      await _close(tester);
    });

    testWidgets('does not hold back the next account’s own save', (
      tester,
    ) async {
      final reply = Completer<void>();
      final auth = _repository()..updateReplyGate = reply;
      await _pump(tester, auth);
      await _openAccountTab(tester);
      await _tap(tester, find.text('العربية'));
      await _tap(tester, find.text('تسجيل الخروج'));
      auth
        ..updateReplyGate = null
        ..inner.setActiveSession(
          user: _user('u2'),
          profile: _profile(uid: 'u2'),
        );
      await tester.pumpAndSettle();
      expect(auth.languageUpdates, ['ar', 'ar']);
      expect((await _savedProfile(tester, auth)).uid, 'u2');
      expect((await _savedProfile(tester, auth)).language, 'ar');
      reply.complete();
      await tester.pumpAndSettle();
      await _close(tester);
    });
  });

  group('Announcements', () {
    testWidgets('a language change announces only its own status', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final auth = _repository();
      await _pump(tester, auth);
      await _openAccountTab(tester);

      await _enterName(tester, 'Nour Ali');
      expect(await _heard(tester, () => tester.tap(find.text('Save name'))), [
        'Name saved',
      ]);
      expect(await _heard(tester, () => tester.tap(find.text('العربية'))), [
        'محفوظة في حسابك',
      ]);
      auth.updateErrors.add(_unavailable);
      expect(await _heard(tester, () => tester.tap(find.text('English'))), [
        _languageUnsaved,
      ]);
      auth.updateGate = Completer<void>();
      expect(await _heard(tester, () => tester.tap(find.text('العربية'))), [
        'جارٍ حفظ اللغة…',
      ]);
      expect(await _heard(tester, () async => auth.updateGate!.complete()), [
        'محفوظة في حسابك',
      ]);
      semantics.dispose();
      await _close(tester);
    });

    for (final (state, prepare) in [
      (
        'a pending',
        (WidgetTester tester, FlakyAuthRepository auth) async {
          auth.updateGate = Completer<void>();
          await _enterName(tester, 'Nour Ali');
          await _tap(tester, find.text('Save name'));
          auth.updateGate = null;
        },
      ),
      (
        'a failed',
        (WidgetTester tester, FlakyAuthRepository auth) async {
          auth.updateErrors.add(_unavailable);
          await _enterName(tester, 'Nour Ali');
          await _tap(tester, find.text('Save name'));
        },
      ),
      (
        'an invalid',
        (WidgetTester tester, FlakyAuthRepository auth) async {
          await _enterName(tester, 'N');
          await _tap(tester, find.text('Save name'));
        },
      ),
    ]) {
      testWidgets('a language change does not repeat $state name', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        final auth = _repository();
        await _pump(tester, auth);
        await _openAccountTab(tester);
        await prepare(tester, auth);
        expect(_announced(tester), hasLength(1));

        expect(await _heard(tester, () => tester.tap(find.text('العربية'))), [
          'محفوظة في حسابك',
        ]);
        semantics.dispose();
        await _close(tester);
      });
    }

    testWidgets('an old alert is not repeated in the new language', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final preferences = _DevicePreferences();
      final auth = _repository()..updateErrors.add(_unavailable);
      await _pump(tester, auth, preferences: preferences);
      await _openAccountTab(tester);
      await _tap(tester, find.text('العربية'));
      expect(_announced(tester), [_languageUnsavedAr]);

      preferences.writeGate = Completer<void>();
      expect(
        await _heard(tester, () => tester.tap(find.text('English'))),
        isEmpty,
      );
      expect(
        await _heard(tester, () async => preferences.writeGate!.complete()),
        ['Saved to your account'],
      );
      semantics.dispose();
      await _close(tester);
    });

    testWidgets('a finished save is not repeated on coming back', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, _repository());
      await _openAccountTab(tester);
      await _enterName(tester, 'Nour Ali');
      await _tap(tester, find.text('Save name'));
      expect(_announced(tester), ['Name saved']);
      await _tap(tester, find.text('Privacy policy'));
      await _tap(tester, find.byType(BackButton));
      expect(_announced(tester), isEmpty);

      await _tap(tester, find.text('العربية'));
      expect(_announced(tester), ['محفوظة في حسابك']);
      await _tap(tester, find.byKey(const Key('dawr_nav_tab_0')));
      await _openAccountTab(tester);
      expect(_announced(tester), isEmpty);
      semantics.dispose();
      await _close(tester);
    });

    testWidgets('a save that finished elsewhere is not announced here', (
      tester,
    ) async {
      final auth = _repository()..updateGate = Completer<void>();
      await _pump(tester, auth);
      await _openAccountTab(tester);
      await _tap(tester, find.text('العربية'));
      await _tap(tester, find.byKey(const Key('dawr_nav_tab_0')));
      auth.updateGate!.complete();
      await tester.pumpAndSettle();
      await _openAccountTab(tester);
      expect(find.text('محفوظة في حسابك'), findsNothing);
      expect(find.text('جارٍ حفظ اللغة…'), findsNothing);
      await _close(tester);
    });
  });

  group('Privacy', () {
    testWidgets('opens from the Account tab and returns to it', (tester) async {
      await _pump(tester, _repository());
      await _openAccountTab(tester);
      await _tap(tester, find.text('Privacy policy'));
      expect(_privacy, findsOneWidget);
      expect(_navBar, findsNothing);

      await _tap(tester, find.byType(BackButton));
      expect(_privacy, findsNothing);
      expect(_navBar, findsOneWidget);
      _expectAccountSections();
      await _close(tester);
    });

    testWidgets('opens from pushed Settings and system Back returns to it', (
      tester,
    ) async {
      await _pump(tester, _repository(account: _Account.staff));
      await _tap(tester, find.text('Settings'));
      await _tap(tester, find.text('Privacy policy'));
      expect(_privacy, findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_privacy, findsNothing);
      _expectAccountSections();
      await _tap(tester, find.byType(BackButton));
      expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
      await _close(tester);
    });

    for (final (language, label) in [
      ('en', 'Privacy policy'),
      ('ar', 'سياسة الخصوصية'),
    ]) {
      testWidgets('is one button whose chevron points onward ($language)', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await _pump(
          tester,
          _repository(language: language),
          language: language,
        );
        await _openAccountTab(tester);

        final data = tester.getSemantics(find.text(label)).getSemanticsData();
        expect(data.label, label);
        expect(data.flagsCollection.isButton, isTrue);
        final chevron = find.byIcon(Icons.chevron_right_rounded);
        final icon = tester.widget<Icon>(chevron).icon!;
        expect(icon.matchTextDirection, isTrue);
        expect(
          tester.getCenter(chevron).dx,
          language == 'ar' ? lessThan(195) : greaterThan(195),
        );
        semantics.dispose();
        await _close(tester);
      });
    }
  });

  group('Sign out', () {
    for (final account in _Account.values) {
      testWidgets('returns ${account.name} to Welcome', (tester) async {
        final auth = _repository(account: account);
        await _pump(tester, auth);
        await _openSettings(tester, account);
        await _tap(tester, find.text('Sign out'));

        expect(_welcome, findsOneWidget);
        expect(find.byType(BackButton), findsNothing);
        expect(auth.currentUser, isNull);
        expect(auth.signOuts, 1);
        await _close(tester);
      });
    }

    for (final (language, label, copy) in [
      (
        'en',
        'Sign out',
        'The service is temporarily unavailable. Check your connection and '
            'try again shortly.',
      ),
      (
        'ar',
        'تسجيل الخروج',
        'الخدمة غير متاحة مؤقتًا. تحقّق من اتصالك وحاول مرة أخرى بعد قليل.',
      ),
    ]) {
      testWidgets('explains a failure and can be tried again ($language)', (
        tester,
      ) async {
        final auth = _repository(language: language)
          ..signOutErrors.add(_unavailable);
        await _pump(tester, auth, language: language);
        await _openAccountTab(tester);
        await _tap(tester, find.text(label));

        expect(find.text(copy), findsOneWidget);
        expect(_navBar, findsOneWidget);
        expect(auth.currentUser, isNotNull);

        // The message covers the button until it leaves.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        expect(find.text(copy), findsNothing);
        await _tap(tester, find.text(label));
        expect(_welcome, findsOneWidget);
        await _close(tester);
      });
    }

    testWidgets('ignores more taps while pending', (tester) async {
      final auth = _repository()..signOutGate = Completer<void>();
      await _pump(tester, auth);
      await _openAccountTab(tester);
      await _tap(tester, find.text('Sign out'));
      await _tap(tester, find.text('Sign out'));
      expect(auth.signOuts, 1);

      auth.signOutGate!.complete();
      await tester.pumpAndSettle();
      expect(_welcome, findsOneWidget);
      expect(auth.signOuts, 1);
      await _close(tester);
    });

    testWidgets('keeps the language and appearance', (tester) async {
      final preferences = MemoryPreferences();
      await _pump(tester, _repository(), preferences: preferences);
      await _openAccountTab(tester);
      await _tap(tester, find.text('Dark'));
      await _tap(tester, find.text('العربية'));
      await _tap(tester, find.text('تسجيل الخروج'));

      expect(find.text('انتظر دورك بلا طابور'), findsOneWidget);
      expect(Theme.brightnessOf(tester.element(_welcome)), Brightness.dark);
      await _tap(tester, find.text('الإعدادات'));
      expect(_isChosen(tester, 'العربية'), isTrue);
      expect(_isChosen(tester, 'داكن'), isTrue);
      expect(await preferences.readString('display.language'), 'ar');
      expect(await preferences.readString('display.appearance'), 'dark');
      await _close(tester);
    });
  });
}

final _now = DateTime.utc(2026, 12, 20, 12);
const _unavailable = ApiFailure(errorCode: 'service_unavailable');
const _refused = ApiFailure(errorCode: 'forbidden_role');

const _unavailableCopy =
    'The service is temporarily unavailable. Check your connection and try '
    'again shortly.';
const _nameError = 'Enter a name of 2 to 50 characters.';

const _languageUnsaved =
    'Couldn’t save language to your account. Active here for now.';
const _languageUnsavedAr = 'تعذّر حفظ اللغة في حسابك. مفعّلة هنا مؤقتًا.';

final _welcome = find.byKey(const Key('dawr_welcome_screen'));
final _privacy = find.byKey(const Key('dawr_privacy'));
final _navBar = find.byKey(const Key('dawr_bottom_nav'));

AuthUser _user(String uid) =>
    AuthUser(uid: uid, email: '$uid@example.com', lastAuthAt: _now);

UserAccount _profile({
  String uid = 'u1',
  _Account account = _Account.customer,
  String name = 'Nour Hassan',
  String language = 'en',
}) => UserAccount(
  uid: uid,
  role: account == _Account.customer
      ? AccountRole.customer
      : AccountRole.serviceProvider,
  displayName: name,
  language: language,
  orgId: switch (account) {
    _Account.staff || _Account.admin => 'org_university',
    _ => null,
  },
  memberRole: switch (account) {
    _Account.staff => MemberRole.staff,
    _Account.admin => MemberRole.admin,
    _ => null,
  },
  assignedQueueIds: const [],
  hasFcmToken: false,
  createdAt: _now,
  updatedAt: _now,
);

/// A repository signed in to [account]. Without one it has no profile, and is
/// signed out unless [signedIn].
FlakyAuthRepository _repository({
  _Account? account = _Account.customer,
  String language = 'en',
  bool? signedIn,
}) {
  final inner = FakeAuthRepository(
    clock: FixedClock(_now),
    initialUser: signedIn ?? account != null ? _user('u1') : null,
    initialProfile: account == null
        ? null
        : _profile(account: account, language: language),
  );
  addTearDown(inner.dispose);
  return FlakyAuthRepository(inner);
}

Future<void> _pump(
  WidgetTester tester,
  FlakyAuthRepository auth, {
  String language = 'en',
  SwitchableConnectivity? connectivity,
  PreferencesStore? preferences,
  StartupConfigRepository? startupConfig,
}) => pumpDawrApp(
  tester,
  startupConfig: startupConfig,
  authRepository: auth,
  connectivity: connectivity,
  preferences: preferences,
  locales: [Locale(language)],
);

SwitchableConnectivity _connectivity({bool online = true}) {
  final connectivity = SwitchableConnectivity()..online = online;
  addTearDown(connectivity.close);
  return connectivity;
}

/// The account as the API-22 stream has it.
Future<UserAccount> _savedProfile(
  WidgetTester tester,
  FlakyAuthRepository auth,
) async {
  late UserAccount saved;
  final subscription = auth.inner
      .watchUserProfile(auth.currentUser!.uid)
      .listen((snapshot) => saved = snapshot.data!);
  await tester.pump();
  unawaited(subscription.cancel());
  return saved;
}

Future<void> _close(WidgetTester tester) =>
    tester.pumpWidget(const SizedBox.shrink());

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _openAccountTab(WidgetTester tester) =>
    _tap(tester, find.byKey(const Key('dawr_nav_tab_2')));

Future<void> _openSettings(WidgetTester tester, _Account account) =>
    account == _Account.customer
    ? _openAccountTab(tester)
    : _tap(tester, find.text('Settings'));

void _expectAccountSections() {
  for (final section in [
    'Name',
    'Save name',
    'Language',
    'Appearance',
    'Privacy policy',
    'Sign out',
  ]) {
    expect(find.text(section), findsOneWidget, reason: section);
  }
}

Future<void> _enterName(WidgetTester tester, String name) async {
  await tester.ensureVisible(findField('Name'));
  await tester.enterText(findField('Name'), name);
  await tester.pumpAndSettle();
}

StartupConfig _startupConfig({required bool maintenance}) => StartupConfig(
  maintenanceEnabled: maintenance,
  maintenanceMessageAr: 'التطبيق تحت الصيانة.',
  maintenanceMessageEn: 'Dawr is under maintenance.',
  minSupportedBuildNumber: 1,
  updateDownloadUrl: 'https://github.com/alisameh05/Dawr/releases/latest',
);

/// A device store whose writes a test can hold or refuse.
final class _DevicePreferences implements PreferencesStore {
  _DevicePreferences({this.failWrites = false});

  bool failWrites;
  Completer<void>? writeGate;

  @override
  Future<String?> readString(String key) async => null;

  @override
  Future<void> writeString(String key, String? value) async {
    await writeGate?.future;
    if (failWrites) throw Exception('write failed');
  }
}

extension on FlakyAuthRepository {
  List<String> get languageUpdates => [
    for (final update in profileUpdates) ?update.language,
  ];
}

void _sendToBackgroundAndBack(WidgetTester tester) {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

/// Every status read out from [act] on, frame by frame.
Future<List<String>> _heard(
  WidgetTester tester,
  Future<void> Function() act,
) async {
  final heard = <String>[];
  var live = _announced(tester);
  await act();
  for (var frame = 0; frame < 30; frame++) {
    await tester.pump(const Duration(milliseconds: 16));
    final now = _announced(tester);
    heard.addAll(now.where((status) => !live.contains(status)));
    live = now;
  }
  return heard;
}

/// Presses Done while the name has focus.
Future<void> _done(WidgetTester tester) async {
  await tester.showKeyboard(findField('Name'));
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

String _nameText(WidgetTester tester) =>
    tester.widget<TextField>(findField('Name')).controller!.text;

bool _nameFocused(WidgetTester tester) =>
    tester.widget<TextField>(findField('Name')).focusNode!.hasFocus;

bool _isEnabled(WidgetTester tester, String button) =>
    tester
        .widget<ButtonStyleButton>(
          find.ancestor(
            of: find.text(button),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          ),
        )
        .onPressed !=
    null;

/// What TalkBack would read out for the current screen's status.
List<String> _announced(WidgetTester tester) => [
  for (final node
      in find.semantics
          .byPredicate((node) => node.flagsCollection.isLiveRegion)
          .evaluate())
    node.label,
];

bool _isChosen(WidgetTester tester, String option) =>
    tester
        .getSemantics(find.bySemanticsLabel(option))
        .getSemanticsData()
        .flagsCollection
        .isChecked ==
    CheckedState.isTrue;
