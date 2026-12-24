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
/// A sign-in and every language change leave one thing to settle: whether the
/// account has the app language. It is sent without another tap only if the app
/// has not been offline since. Later profile snapshots send nothing: another
/// device may set another language, and the two must not fight.
final class AccountLanguage extends Notifier<AccountLanguageStatus> {
  String? _uid;

  /// Whether a sign-in or language change is still to be settled.
  bool _isPending = false;

  /// Whether settling it may send. Otherwise it ends as unsaved.
  bool _maySend = false;

  /// The account's language by the last snapshot or reply, or null while that
  /// is unknown: a request may have landed even if it failed.
  String? _accountLanguage;
  UserAccount? _lastProfile;
  Timer? _settling;

  @override
  AccountLanguageStatus build() {
    // Each sign-in starts over.
    _uid = ref.watch(authStateProvider.select((user) => user.value?.uid));
    _isPending = true;
    _maySend = !ref.read(offlineGuardProvider).isOffline;
    _accountLanguage = null;
    _lastProfile = null;
    ref.listen(offlineGuardProvider, (_, next) {
      // Reads that are still starting also rule out canMutate at sign-in.
      if (next.isOffline ||
          state == AccountLanguageStatus.saving && !next.canMutate) {
        _maySend = false;
      }
      _scheduleSettle();
    });
    ref.listen(accountSessionProvider, (_, _) => _scheduleSettle());
    ref.listen(displayPreferencesProvider, (_, _) => _scheduleSettle());
    ref.onDispose(() => _settling?.cancel());
    _scheduleSettle();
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
        _scheduleSettle();
      }
      rethrow;
    }
    if (ref.mounted) _settleChange();
  }

  /// Saves the phone's new language, unless one was chosen in the app.
  void followPhone() {
    final choices = ref.read(displayPreferencesProvider).value;
    if (choices != null && choices.locale == null) _settleChange();
  }

  Future<void> retry() async {
    final language = _appLanguage;
    if (state == AccountLanguageStatus.unsaved &&
        language != null &&
        _canSend) {
      await _save(language);
    }
  }

  UserAccount? get _profile => ref.read(accountSessionProvider).profile;

  /// The uid is compared because the next account may be signed in before this
  /// provider has started over.
  bool get _canSend =>
      ref.read(offlineGuardProvider).canMutate &&
      ref.read(authRepositoryProvider).currentUser?.uid == _uid;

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

  void _settleChange() {
    final connection = ref.read(offlineGuardProvider);
    _isPending = true;
    // Without a profile the failed read itself rules out canMutate.
    _maySend = _profile == null ? !connection.isOffline : connection.canMutate;
    _settle();
  }

  /// Runs in its own event, for two reasons. Listeners can fire while another
  /// provider builds, when Riverpod forbids changing this one. And the server
  /// snapshot that allows mutations is delivered just after they are allowed,
  /// so settling in between would compare the cached profile.
  void _scheduleSettle() {
    _settling?.cancel();
    _settling = Timer(Duration.zero, _settle);
  }

  void _settle() {
    final language = _appLanguage;
    // A save settles what is pending once it ends.
    if (state == AccountLanguageStatus.saving ||
        _profile == null ||
        language == null) {
      return;
    }
    // Reads are still starting.
    if (_isPending && _maySend && !_canSend) return;
    _readAccountLanguage();
    if (_accountLanguage == language) {
      state = AccountLanguageStatus.inStep;
    } else if (_isPending && _maySend) {
      unawaited(_save(language));
    } else if (_isPending) {
      state = AccountLanguageStatus.unsaved;
    }
    _isPending = false;
  }

  /// Sends one request at a time. A change made meanwhile goes after it, so the
  /// last one wins on the server.
  Future<void> _save(String language) async {
    final ref = this.ref;
    final repository = ref.read(authRepositoryProvider);
    state = AccountLanguageStatus.saving;
    while (true) {
      _isPending = false;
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
      // A snapshot may show that only the reply was lost.
      _readAccountLanguage();
      if (saved) _accountLanguage = language;
      if (!_isPending) break;
      language = _appLanguage ?? language;
      if (_accountLanguage == language || !_maySend || !_canSend) break;
    }
    _isPending = false;
    state = _accountLanguage == language
        ? AccountLanguageStatus.inStep
        : AccountLanguageStatus.unsaved;
  }
}

/// Keeps [accountLanguageProvider] running while [child] is shown, and tells it
/// when the phone's language changes.
class AccountLanguageKeeper extends ConsumerStatefulWidget {
  const AccountLanguageKeeper({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<AccountLanguageKeeper> createState() =>
      _AccountLanguageKeeperState();
}

class _AccountLanguageKeeperState extends ConsumerState<AccountLanguageKeeper>
    with WidgetsBindingObserver {
  late Locale _phoneLanguage;

  @override
  void initState() {
    super.initState();
    _phoneLanguage = _readPhoneLanguage();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    final next = _readPhoneLanguage();
    if (next == _phoneLanguage) return;
    _phoneLanguage = next;
    ref.read(accountLanguageProvider.notifier).followPhone();
  }

  static Locale _readPhoneLanguage() =>
      resolveDeviceLocale(WidgetsBinding.instance.platformDispatcher.locales);

  @override
  Widget build(BuildContext context) {
    ref.listen(accountLanguageProvider, (_, _) {});
    return widget.child;
  }
}
