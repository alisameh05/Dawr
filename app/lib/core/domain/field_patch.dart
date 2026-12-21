/// A partial-update field that distinguishes omitted from an explicit value.
///
/// API-05 and API-12 leave an omitted field unchanged and clear a nullable
/// field when it is sent as explicit `null` (API.md Conventions).
sealed class FieldPatch<T> {
  const FieldPatch();

  /// Leave the stored value unchanged (field omitted from the request).
  const factory FieldPatch.keep() = FieldKept<T>;

  /// Replace the stored value; use `null` to clear a nullable field.
  const factory FieldPatch.set(T value) = FieldSet<T>;
}

final class FieldKept<T> extends FieldPatch<T> {
  const FieldKept();
}

final class FieldSet<T> extends FieldPatch<T> {
  const FieldSet(this.value);

  final T value;
}

extension FieldPatchResolution<T> on FieldPatch<T> {
  /// The patched value, or [current] when the field was omitted.
  T or(T current) => switch (this) {
    FieldSet(:final value) => value,
    FieldKept() => current,
  };
}
