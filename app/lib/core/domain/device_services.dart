/// Source of local time for behavior that depends on the clock.
abstract interface class Clock {
  DateTime now();
}

/// Emits the current network state on subscription and subsequent changes.
/// A network interface can be available while live reads still serve cache.
abstract interface class ConnectivitySource {
  Stream<bool> watchOnline();
}

/// Plays the bundled turn alert. The ID identifies the event for test captures.
abstract interface class ChimePlayer {
  Future<void> play(String eventId);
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

/// Reads installed build metadata from the host platform.
abstract interface class BuildInformationReader {
  Future<BuildInformation> read();
}

/// Opens external HTTPS URLs outside the app.
abstract interface class ExternalLinkLauncher {
  Future<bool> openExternalHttps(Uri uri);
}
