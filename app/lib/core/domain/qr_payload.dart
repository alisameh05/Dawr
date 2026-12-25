import 'package:dawr/core/domain/app_identity.dart';

final _qrPath = RegExp(r'^/q/([A-HJ-KM-NP-Z2-9]{6})$');

/// Validates a scanned desk QR payload against [origin] (API-15, R-06).
///
/// Accepts only `https://<origin>/q/<CODE>` with an uppercase six-character
/// Fallback Queue Code (excluding 0, O, 1, I and L), and no credentials,
/// explicit port, extra path segments, trailing slash, query, fragment,
/// percent-encoding or surrounding whitespace. Returns [raw] when valid, or
/// `null` otherwise.
String? parseDeskQrUrl(
  String raw, {
  String origin = AppIdentity.hostingOrigin,
}) {
  if (raw.isEmpty || raw.length > 256 || raw != raw.trim()) return null;
  if (raw.contains('?') || raw.contains('#') || raw.contains('%')) return null;

  final expected = Uri.tryParse(origin);
  if (expected == null ||
      expected.scheme != 'https' ||
      !expected.hasAuthority ||
      expected.host.isEmpty ||
      expected.userInfo.isNotEmpty ||
      expected.hasPort ||
      expected.hasQuery ||
      expected.hasFragment ||
      expected.path.isNotEmpty) {
    return null;
  }

  final uri = Uri.tryParse(raw);
  if (uri == null ||
      uri.scheme != 'https' ||
      !uri.hasAuthority ||
      uri.host != expected.host ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort ||
      uri.hasQuery ||
      uri.hasFragment ||
      !_qrPath.hasMatch(uri.path) ||
      raw != '$origin${uri.path}') {
    return null;
  }

  return raw;
}
