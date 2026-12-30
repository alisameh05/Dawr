import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dawr/core/domain/error_presenter.dart';

/// Recursively normalizes platform-channel maps (`Map<Object?, Object?>`) into
/// string-keyed maps so JSON decoders can safely ignore unknown fields.
Map<String, Object?> normalizeWireMap(Object? raw) {
  if (raw is! Map) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  final normalized = <String, Object?>{};
  for (final entry in raw.entries) {
    final key = entry.key;
    if (key is String) {
      normalized[key] = normalizeWireValue(entry.value);
    }
  }
  return normalized;
}

/// Recursively normalizes nested wire values returned by Callables or plugins.
Object? normalizeWireValue(Object? value) {
  if (value is Map) {
    final normalized = <String, Object?>{};
    for (final entry in value.entries) {
      final key = entry.key;
      if (key is String) {
        normalized[key] = normalizeWireValue(entry.value);
      }
    }
    return normalized;
  }
  if (value is List) {
    return value.map(normalizeWireValue).toList(growable: false);
  }
  return value;
}

/// Parses an ISO 8601 UTC string, Firestore [Timestamp], or [DateTime] into a
/// UTC [DateTime].
DateTime? parseUtcDateTime(Object? raw) => switch (raw) {
  final Timestamp timestamp => timestamp.toDate().toUtc(),
  final DateTime dateTime => dateTime.toUtc(),
  final String iso when iso.trim().isNotEmpty => DateTime.tryParse(
    iso,
  )?.toUtc(),
  _ => null,
};

/// Reads a required UTC timestamp field or throws `internal_error`.
DateTime requireUtcDateTime(Map<String, Object?> map, String key) {
  final parsed = parseUtcDateTime(map[key]);
  if (parsed == null) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  return parsed;
}

/// Reads a required non-empty string field or throws `internal_error`.
String requireNonEmptyString(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is! String || value.isEmpty) {
    throw const ApiFailure(errorCode: 'internal_error');
  }
  return value;
}

/// Reads an optional non-empty string field, treating blank strings as `null`.
String? readOptionalNonEmptyString(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is String && value.isNotEmpty) return value;
  return null;
}

/// Reads a string list, skipping non-string entries for forward compatibility.
List<String> readStringList(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is! List) return const [];
  return List.unmodifiable(value.whereType<String>());
}

/// Reads a nested required map field or throws `internal_error`.
Map<String, Object?> requireWireMap(Map<String, Object?> map, String key) =>
    normalizeWireMap(map[key]);
