/// Pure-Dart application identity constants for DAWR.
///
/// Kept free of Flutter UI and Firebase imports per AD-11 domain rules.
abstract final class AppIdentity {
  /// English brand name shown on the launch surface and app metadata.
  static const String englishName = 'DAWR';

  /// Arabic brand name shown on the launch surface.
  static const String arabicName = 'دور';

  /// Concise baseline subtitle for the pre-feature scaffold.
  static const String baselineSubtitle = 'Virtual Queue Management';
}
