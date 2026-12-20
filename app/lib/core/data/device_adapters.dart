import 'package:dawr/core/domain/device_services.dart';
import 'package:shared_preferences/shared_preferences.dart';

final class SystemClock implements Clock {
  const SystemClock();

  @override
  DateTime now() => DateTime.now();
}

final class DevicePreferencesStore implements PreferencesStore {
  DevicePreferencesStore() : _preferences = SharedPreferencesAsync();

  final SharedPreferencesAsync _preferences;

  @override
  Future<String?> readString(String key) => _preferences.getString(key);

  @override
  Future<void> writeString(String key, String? value) => value == null
      ? _preferences.remove(key)
      : _preferences.setString(key, value);
}
