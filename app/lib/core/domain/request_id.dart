import 'dart:math';

final _lowercaseUuidV4 = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

/// Whether [value] is a lowercase UUID v4, the API.md `requestId` format.
bool isUuidV4(String value) => _lowercaseUuidV4.hasMatch(value);

/// Source of the idempotency `requestId` sent with API-04, API-07, API-11,
/// API-19 and API-21 `callNext`.
///
/// Generate one id per user tap and reuse it for every retry of that tap; a new
/// tap gets a new id (API.md Reliability).
abstract interface class RequestIdGenerator {
  String next();
}

/// Generates random lowercase UUID v4 strings.
final class RandomRequestIdGenerator implements RequestIdGenerator {
  RandomRequestIdGenerator([Random? random])
    : _random = random ?? Random.secure();

  final Random _random;

  @override
  String next() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
