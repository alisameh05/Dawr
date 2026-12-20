import 'package:dawr/core/core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final displayPreferencesProvider =
    AsyncNotifierProvider<DisplayPreferences, DisplayChoices>(
      DisplayPreferences.new,
    );

typedef DisplayChoices = ({Locale? locale, ThemeMode appearance});

/// Device display choices have the lifetime of the root app scope.
final class DisplayPreferences extends AsyncNotifier<DisplayChoices> {
  static const _appearanceKey = 'display.appearance';
  static const _languageKey = 'display.language';
  Future<void> _pendingWrite = Future.value();

  @override
  Future<DisplayChoices> build() async {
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
      store.readString(key).onError<Object>((_, _) => null);

  Future<void> setLanguage(Locale locale) {
    state = AsyncData((
      locale: locale,
      appearance: state.requireValue.appearance,
    ));
    return _save(_languageKey, locale.languageCode);
  }

  Future<void> setAppearance(ThemeMode appearance) {
    state = AsyncData((
      locale: state.requireValue.locale,
      appearance: appearance,
    ));
    return _save(_appearanceKey, appearance.name);
  }

  Future<void> _save(String key, String value) {
    final store = ref.read(preferencesStoreProvider);
    final write = _pendingWrite.then((_) => store.writeString(key, value));
    _pendingWrite = write.onError<Object>((_, _) {});
    return write;
  }
}
