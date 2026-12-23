import 'package:dawr/core/core.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final displayPreferencesProvider =
    AsyncNotifierProvider<DisplayPreferences, DisplayChoices>(
      DisplayPreferences.new,
    );

/// Waits for a choice that already applies on screen to reach the device, and
/// says so when it could not be saved.
Future<void> saveDisplayChoice(BuildContext context, Future<void> write) async {
  try {
    await write;
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context)!.settingsSaveFailed)),
    );
  }
}

typedef DisplayChoices = ({Locale? locale, ThemeMode appearance});

/// Device display choices have the lifetime of the root app scope.
final class DisplayPreferences extends AsyncNotifier<DisplayChoices> {
  static const _appearanceKey = 'display.appearance';
  static const _languageKey = 'display.language';
  Future<void> _pendingWrite = Future.value();
  int _languageRevision = 0;
  int _appearanceRevision = 0;

  @override
  Future<DisplayChoices> build() async {
    await _pendingWrite;
    final store = ref.watch(preferencesStoreProvider);
    final [language, appearance] = await Future.wait([
      _read(store, _languageKey),
      _read(store, _appearanceKey),
    ]);
    return (
      locale: switch (language) {
        'ar' => const Locale('ar'),
        'en' => const Locale('en'),
        _ => null,
      },
      appearance: ThemeMode.values.firstWhere(
        (mode) => mode.name == appearance,
        orElse: () => ThemeMode.system,
      ),
    );
  }

  Future<String?> _read(PreferencesStore store, String key) =>
      store.readString(key).onError<Exception>((_, _) => null);

  Future<void> setLanguage(Locale locale) {
    final code = locale.languageCode;
    if (code != 'ar' && code != 'en') {
      throw ArgumentError.value(locale, 'locale', 'Unsupported locale');
    }
    final normalized = Locale(code);
    final current = state.requireValue;
    final previous = current.locale;
    final revision = ++_languageRevision;
    state = AsyncData((locale: normalized, appearance: current.appearance));
    return _save(
      _languageKey,
      code,
      onError: () {
        if (ref.mounted && _languageRevision == revision) {
          state = AsyncData((
            locale: previous,
            appearance: state.requireValue.appearance,
          ));
        }
      },
    );
  }

  Future<void> setAppearance(ThemeMode appearance) {
    final current = state.requireValue;
    final previous = current.appearance;
    final revision = ++_appearanceRevision;
    state = AsyncData((locale: current.locale, appearance: appearance));
    return _save(
      _appearanceKey,
      appearance.name,
      onError: () {
        if (ref.mounted && _appearanceRevision == revision) {
          state = AsyncData((
            locale: state.requireValue.locale,
            appearance: previous,
          ));
        }
      },
    );
  }

  Future<void> _save(
    String key,
    String value, {
    required void Function() onError,
  }) {
    final store = ref.read(preferencesStoreProvider);
    final write = _pendingWrite.then((_) => store.writeString(key, value));
    final handled = write.catchError((Object error, StackTrace stack) {
      onError();
      Error.throwWithStackTrace(error, stack);
    });
    _pendingWrite = handled.onError<Object>((_, _) {});
    return handled;
  }
}
