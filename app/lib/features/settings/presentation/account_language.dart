import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/settings/presentation/display_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum AccountLanguageStatus {
  /// Nothing to say: the language is saved, or there is no account to save to.
  inStep,
  saving,

  /// The language applies here only, until [AccountLanguage.retry].
  unsaved,
}

final accountLanguageProvider =
    NotifierProvider<AccountLanguage, AccountLanguageStatus>(
      AccountLanguage.new,
    );

/// Saves the app language to the signed-in account (API-02), because pushes use
/// the account's language (R-17).
///
/// Only a choice, [retry] or the one check of each sign-in sends anything.
/// Later profile snapshots never do: another device may set another language,
/// and the two must not fight.
final class AccountLanguage extends Notifier<AccountLanguageStatus> {
  String? _uid;

  /// Whether this sign-in's check is used up.
  bool _checked = false;

  /// The account's language by the last snapshot or reply, or null while that
  /// is unknown: a request may have landed even if it failed.
  String? _accountLanguage;
  UserAccount? _lastProfile;

  /// The choice to send once the request in flight ends.
  String? _next;
  Timer? _update;

  @override
  AccountLanguageStatus build() {
    // Each sign-in starts over.
    _uid = ref.watch(authStateProvider.select((user) => user.value?.uid));
    _checked = false;
    _accountLanguage = null;
    _lastProfile = null;
    _next = null;
    ref.listen(accountSessionProvider, (_, _) => _scheduleUpdate());
    ref.listen(offlineGuardProvider, (_, _) => _scheduleUpdate());
    ref.listen(displayPreferencesProvider, (_, _) => _scheduleUpdate());
    ref.onDispose(() => _update?.cancel());
    _scheduleUpdate();
    return AccountLanguageStatus.inStep;
  }

  /// Applies [locale] on the device, then saves it to the account. Throws only
  /// if the device can't keep it, when nothing is sent.
  Future<void> choose(Locale locale) async {
    final ref = this.ref;
    final wasUnsaved = state == AccountLanguageStatus.unsaved;
    // The old alert would be read out again in the new language.
    if (wasUnsaved) state = AccountLanguageStatus.inStep;
    try {
      await ref.read(displayPreferencesProvider.notifier).setLanguage(locale);
    } catch (_) {
      if (ref.mounted && wasUnsaved) {
        state = AccountLanguageStatus.unsaved;
        _scheduleUpdate();
      }
      rethrow;
    }
    if (!ref.mounted) return;
    if (_profile == null && state != AccountLanguageStatus.saving) {
      // Compared once there is a profile to read.
      _checked = false;
      return;
    }
    _checked = true;
    await _save(locale.languageCode);
  }

  Future<void> retry() async {
    final language = _appLanguage;
    if (state != AccountLanguageStatus.unsaved ||
        language == null ||
        !ref.read(offlineGuardProvider).canMutate) {
      return;
    }
    await _save(language);
  }

  UserAccount? get _profile => ref.read(accountSessionProvider).profile;

  String? get _appLanguage {
    final choices = ref.read(displayPreferencesProvider).value;
    if (choices == null) return null;
    final locales = WidgetsBinding.instance.platformDispatcher.locales;
    return (choices.locale ?? resolveDeviceLocale(locales)).languageCode;
  }

  void _readAccountLanguage() {
    final profile = _profile;
    if (profile == null || identical(profile, _lastProfile)) return;
    _lastProfile = profile;
    _accountLanguage = profile.language;
  }

  /// Runs in its own event, for two reasons. Listeners can fire while another
  /// provider builds, when Riverpod forbids changing this one. And the server
  /// snapshot that allows mutations is delivered just after they are allowed,
  /// so an update in between would compare the cached profile.
  void _scheduleUpdate() {
    _update?.cancel();
    _update = Timer(Duration.zero, _runUpdate);
  }

  void _runUpdate() {
    final language = _appLanguage;
    if (_profile == null || language == null) return;
    _readAccountLanguage();
    final matches = _accountLanguage == language;
    if (_checked) {
      if (matches && state == AccountLanguageStatus.unsaved) {
        state = AccountLanguageStatus.inStep;
      }
      return;
    }
    final connection = ref.read(offlineGuardProvider);
    // Reads are still starting.
    if (!connection.canMutate && !connection.isOffline) return;
    _checked = true;
    if (!matches) unawaited(_save(language));
  }

  /// Sends one request at a time. A choice made meanwhile goes after it, so the
  /// last one wins on the server.
  Future<void> _save(String language) async {
    _next = language;
    if (state == AccountLanguageStatus.saving) return;
    final ref = this.ref;
    final uid = _uid;
    final repository = ref.read(authRepositoryProvider);
    while (_next != null) {
      language = _next!;
      _next = null;
      // The account may have changed while the last request was in flight.
      if (!ref.read(offlineGuardProvider).canMutate ||
          repository.currentUser?.uid != uid) {
        break;
      }
      state = AccountLanguageStatus.saving;
      _readAccountLanguage();
      _accountLanguage = null;
      var saved = false;
      try {
        await repository.updateUserProfile(language: language);
        saved = true;
      } catch (_) {
        // Shown as unsaved below, with a retry.
      }
      // Someone else may be signed in by now.
      if (!ref.mounted) return;
      _readAccountLanguage();
      if (saved) _accountLanguage = language;
    }
    // A snapshot may show that only the reply was lost.
    state = _accountLanguage == language
        ? AccountLanguageStatus.inStep
        : AccountLanguageStatus.unsaved;
  }
}

/// Keeps [accountLanguageProvider] running while [child] is shown.
class AccountLanguageKeeper extends ConsumerWidget {
  const AccountLanguageKeeper({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(accountLanguageProvider, (_, _) {});
    return child;
  }
}
