/// Source of local time for behavior that depends on the clock.
abstract interface class Clock {
  DateTime now();
}

/// Device-local preferences. A null write removes the value.
abstract interface class PreferencesStore {
  Future<String?> readString(String key);
  Future<void> writeString(String key, String? value);
}

/// Build metadata consumed by the app independently of its platform source.
final class BuildInformation {
  const BuildInformation({required this.number});

  final int number;
}
