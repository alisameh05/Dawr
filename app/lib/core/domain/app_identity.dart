/// Pure-Dart application identity constants for DAWR.
///
/// Kept free of Flutter UI and Firebase imports per AD-11 domain rules.
abstract final class AppIdentity {
  /// English brand name shown on the launch surface and app metadata.
  static const String englishName = 'DAWR';

  /// Arabic brand name shown on the launch surface.
  static const String arabicName = 'دور';

  /// Origin of the public static pages: QR fallback and privacy policy.
  static const String hostingOrigin = 'https://dawr-prod.web.app';
}
