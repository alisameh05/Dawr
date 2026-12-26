import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/domain/ticket_models.dart';

/// R-04 / R-05 limits and defaults shared by Queue creation and editing.
abstract final class QueueRuleLimits {
  static const int maxActiveQueues = 5;

  static const int minNameLength = 2;
  static const int maxNameLength = 60;

  static const int minPrefixLength = 1;
  static const int maxPrefixLength = 3;
  static const String defaultPrefix = 'A';

  static const int defaultServiceMinutes = 5;
  static const int minServiceMinutes = 1;
  static const int maxServiceMinutes = 120;

  static const int defaultAlertThreshold = 2;
  static const int minAlertThreshold = 1;
  static const int maxAlertThreshold = 10;

  static const int defaultGraceTimerMinutes = 3;
  static const int minGraceTimerMinutes = 1;
  static const int maxGraceTimerMinutes = 10;

  static const int minCapacityCap = 10;
  static const int maxCapacityCap = 500;
}

final _prefixFormat = RegExp(r'^[A-Z]{1,3}$');
final _controlCharacter = RegExp(r'[\u0000-\u001f\u007f]');
final _wholeNumber = RegExp(r'^-?[0-9]+$');
const _latinDigits = '0123456789';
const _arabicIndicDigits = '٠١٢٣٤٥٦٧٨٩';
const _easternArabicIndicDigits = '۰۱۲۳۴۵۶۷۸۹';

/// Editable fields in the Queue create and edit forms.
enum QueueField {
  nameAr,
  nameEn,
  prefix,
  defaultServiceMinutes,
  alertThreshold,
  graceTimerMinutes,
  capacityCap,
}

/// Maps an API-11/API-12 `invalid_input` `params['field']` wire name to a
/// [QueueField], or `null` for non-field errors.
QueueField? queueFieldFromWireName(String? field) => switch (field) {
  'nameAr' => QueueField.nameAr,
  'nameEn' => QueueField.nameEn,
  'prefix' => QueueField.prefix,
  'defaultServiceMinutes' => QueueField.defaultServiceMinutes,
  'alertThreshold' => QueueField.alertThreshold,
  'graceTimerMinutes' => QueueField.graceTimerMinutes,
  'capacityCap' => QueueField.capacityCap,
  _ => null,
};

/// Typed validation errors mapped to localized copy in presentation.
sealed class QueueFieldError {
  const QueueFieldError();
}

final class BothNamesEmptyError extends QueueFieldError {
  const BothNamesEmptyError();
}

final class NameLengthError extends QueueFieldError {
  const NameLengthError();
}

final class NameControlCharsError extends QueueFieldError {
  const NameControlCharsError();
}

final class PrefixFormatError extends QueueFieldError {
  const PrefixFormatError();
}

final class PrefixDuplicateError extends QueueFieldError {
  const PrefixDuplicateError(this.conflictingQueue);

  final QueueConfig conflictingQueue;
}

final class PrefixLockedError extends QueueFieldError {
  const PrefixLockedError();
}

final class ServiceMinutesRangeError extends QueueFieldError {
  const ServiceMinutesRangeError();
}

final class AlertThresholdRangeError extends QueueFieldError {
  const AlertThresholdRangeError();
}

final class GraceTimerMinutesRangeError extends QueueFieldError {
  const GraceTimerMinutesRangeError();
}

final class CapacityCapRangeError extends QueueFieldError {
  const CapacityCapRangeError();
}

/// Raw user input currently held in the Queue form.
final class QueueDraft {
  const QueueDraft({
    required this.nameAr,
    required this.nameEn,
    required this.prefix,
    required this.defaultServiceMinutes,
    required this.alertThreshold,
    required this.graceTimerMinutes,
    required this.capacityCap,
    required this.capacityUnlimited,
  });

  factory QueueDraft.forCreate({required String suggestedPrefix}) => QueueDraft(
    nameAr: '',
    nameEn: '',
    prefix: suggestedPrefix,
    defaultServiceMinutes: '${QueueRuleLimits.defaultServiceMinutes}',
    alertThreshold: '${QueueRuleLimits.defaultAlertThreshold}',
    graceTimerMinutes: '${QueueRuleLimits.defaultGraceTimerMinutes}',
    capacityCap: '',
    capacityUnlimited: true,
  );

  factory QueueDraft.fromQueue(QueueConfig queue) => QueueDraft(
    nameAr: queue.nameAr ?? '',
    nameEn: queue.nameEn ?? '',
    prefix: queue.prefix,
    defaultServiceMinutes: '${queue.defaultServiceMinutes}',
    alertThreshold: '${queue.alertThreshold}',
    graceTimerMinutes: '${queue.graceTimerMinutes}',
    capacityCap: queue.capacityCap == null ? '' : '${queue.capacityCap}',
    capacityUnlimited: queue.capacityCap == null,
  );

  final String nameAr;
  final String nameEn;
  final String prefix;
  final String defaultServiceMinutes;
  final String alertThreshold;
  final String graceTimerMinutes;
  final String capacityCap;
  final bool capacityUnlimited;
}

/// Validated, normalized Queue configuration ready for API-11 or API-12.
final class ValidatedQueueRules {
  const ValidatedQueueRules({
    required this.nameAr,
    required this.nameEn,
    required this.prefix,
    required this.defaultServiceMinutes,
    required this.alertThreshold,
    required this.graceTimerMinutes,
    required this.capacityCap,
  });

  final String? nameAr;
  final String? nameEn;
  final String prefix;
  final int defaultServiceMinutes;
  final int alertThreshold;
  final int graceTimerMinutes;
  final int? capacityCap;
}

/// Result of validating a [QueueDraft] against R-05 and live active Queues.
final class QueueValidationResult {
  const QueueValidationResult({required this.errors, required this.values});

  final Map<QueueField, QueueFieldError> errors;
  final ValidatedQueueRules? values;

  bool get isValid => errors.isEmpty && values != null;
}

/// Minimal partial update between an existing [QueueConfig] and new values.
final class QueueEditChanges {
  const QueueEditChanges({
    required this.nameAr,
    required this.nameEn,
    required this.prefix,
    required this.defaultServiceMinutes,
    required this.alertThreshold,
    required this.graceTimerMinutes,
    required this.capacityCap,
    required this.changedFields,
    required this.target,
  });

  factory QueueEditChanges.between(
    QueueConfig current,
    ValidatedQueueRules next,
  ) {
    final changed = <QueueField>[];

    final nameArPatch = current.nameAr == next.nameAr
        ? const FieldPatch<String?>.keep()
        : FieldPatch<String?>.set(next.nameAr);
    if (nameArPatch is FieldSet<String?>) changed.add(QueueField.nameAr);

    final nameEnPatch = current.nameEn == next.nameEn
        ? const FieldPatch<String?>.keep()
        : FieldPatch<String?>.set(next.nameEn);
    if (nameEnPatch is FieldSet<String?>) changed.add(QueueField.nameEn);

    final prefixChange = current.prefix == next.prefix ? null : next.prefix;
    if (prefixChange != null) changed.add(QueueField.prefix);

    final serviceChange =
        current.defaultServiceMinutes == next.defaultServiceMinutes
        ? null
        : next.defaultServiceMinutes;
    if (serviceChange != null) changed.add(QueueField.defaultServiceMinutes);

    final alertChange = current.alertThreshold == next.alertThreshold
        ? null
        : next.alertThreshold;
    if (alertChange != null) changed.add(QueueField.alertThreshold);

    final graceChange = current.graceTimerMinutes == next.graceTimerMinutes
        ? null
        : next.graceTimerMinutes;
    if (graceChange != null) changed.add(QueueField.graceTimerMinutes);

    final capacityPatch = current.capacityCap == next.capacityCap
        ? const FieldPatch<int?>.keep()
        : FieldPatch<int?>.set(next.capacityCap);
    if (capacityPatch is FieldSet<int?>) changed.add(QueueField.capacityCap);

    return QueueEditChanges(
      nameAr: nameArPatch,
      nameEn: nameEnPatch,
      prefix: prefixChange,
      defaultServiceMinutes: serviceChange,
      alertThreshold: alertChange,
      graceTimerMinutes: graceChange,
      capacityCap: capacityPatch,
      changedFields: List.unmodifiable(changed),
      target: next,
    );
  }

  final FieldPatch<String?> nameAr;
  final FieldPatch<String?> nameEn;
  final String? prefix;
  final int? defaultServiceMinutes;
  final int? alertThreshold;
  final int? graceTimerMinutes;
  final FieldPatch<int?> capacityCap;
  final List<QueueField> changedFields;
  final ValidatedQueueRules target;

  bool get isEmpty => changedFields.isEmpty;

  /// Whether [queue] already holds every changed value of this edit.
  ///
  /// Only [changedFields] are checked so a concurrent change to an untouched
  /// field on another device cannot make an already-applied edit look unsaved.
  bool matchesQueue(QueueConfig queue) {
    for (final field in changedFields) {
      final matches = switch (field) {
        QueueField.nameAr => queue.nameAr == target.nameAr,
        QueueField.nameEn => queue.nameEn == target.nameEn,
        QueueField.prefix => queue.prefix == target.prefix,
        QueueField.defaultServiceMinutes =>
          queue.defaultServiceMinutes == target.defaultServiceMinutes,
        QueueField.alertThreshold =>
          queue.alertThreshold == target.alertThreshold,
        QueueField.graceTimerMinutes =>
          queue.graceTimerMinutes == target.graceTimerMinutes,
        QueueField.capacityCap => queue.capacityCap == target.capacityCap,
      };
      if (!matches) return false;
    }
    return true;
  }

  /// Re-applies only [changedFields] onto [latest] so a manual retry never
  /// silently overwrites untouched fields changed on another device.
  ValidatedQueueRules applyOnto(QueueConfig latest) {
    final changed = changedFields.toSet();
    return ValidatedQueueRules(
      nameAr: changed.contains(QueueField.nameAr)
          ? target.nameAr
          : latest.nameAr,
      nameEn: changed.contains(QueueField.nameEn)
          ? target.nameEn
          : latest.nameEn,
      prefix: changed.contains(QueueField.prefix)
          ? target.prefix
          : latest.prefix,
      defaultServiceMinutes: changed.contains(QueueField.defaultServiceMinutes)
          ? target.defaultServiceMinutes
          : latest.defaultServiceMinutes,
      alertThreshold: changed.contains(QueueField.alertThreshold)
          ? target.alertThreshold
          : latest.alertThreshold,
      graceTimerMinutes: changed.contains(QueueField.graceTimerMinutes)
          ? target.graceTimerMinutes
          : latest.graceTimerMinutes,
      capacityCap: changed.contains(QueueField.capacityCap)
          ? target.capacityCap
          : latest.capacityCap,
    );
  }
}

/// Normalizes a prefix the same way API-11/API-12 do.
String normalizeQueuePrefix(String raw) => raw.trim().toUpperCase();

/// Whether [raw] is a valid 1–3 uppercase ASCII letter prefix after trimming
/// and uppercasing.
bool isValidQueuePrefix(String raw) =>
    _prefixFormat.hasMatch(normalizeQueuePrefix(raw));

/// Returns the live Ticket number preview for [rawPrefix], or `null` when
/// [rawPrefix] is not yet a valid prefix.
String? previewTicketNumber(String rawPrefix) {
  final normalized = normalizeQueuePrefix(rawPrefix);
  return _prefixFormat.hasMatch(normalized) ? '$normalized-001' : null;
}

/// Suggests `A`, or the first unused single uppercase English letter among
/// active (non-archived) Queues. Falls back to two-letter codes if all 26 are
/// occupied.
String suggestQueuePrefix(Iterable<QueueConfig> queues) {
  final used = {
    for (final queue in queues)
      if (!queue.archived) normalizeQueuePrefix(queue.prefix),
  };
  for (var code = 65; code <= 90; code++) {
    final letter = String.fromCharCode(code);
    if (!used.contains(letter)) return letter;
  }
  for (var first = 65; first <= 90; first++) {
    for (var second = 65; second <= 90; second++) {
      final candidate =
          '${String.fromCharCode(first)}${String.fromCharCode(second)}';
      if (!used.contains(candidate)) return candidate;
    }
  }
  return QueueRuleLimits.defaultPrefix;
}

/// Returns the active Queue that already uses [rawPrefix], excluding
/// [excludeQueueId], or `null` when free.
QueueConfig? findPrefixConflict(
  Iterable<QueueConfig> queues,
  String rawPrefix, {
  String? excludeQueueId,
}) {
  final normalized = normalizeQueuePrefix(rawPrefix);
  if (!_prefixFormat.hasMatch(normalized)) return null;
  for (final queue in queues) {
    if (queue.archived) continue;
    if (queue.queueId == excludeQueueId) continue;
    if (normalizeQueuePrefix(queue.prefix) == normalized) return queue;
  }
  return null;
}

/// Parses an integer entered in ASCII, Arabic-Indic, or Eastern Arabic-Indic
/// digits. Returns `null` when blank or not strictly a whole number.
int? parseQueueInteger(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final buffer = StringBuffer();
  for (var i = 0; i < trimmed.length; i++) {
    final ch = trimmed[i];
    final arabicIdx = _arabicIndicDigits.indexOf(ch);
    if (arabicIdx >= 0) {
      buffer.write(_latinDigits[arabicIdx]);
      continue;
    }
    final easternIdx = _easternArabicIndicDigits.indexOf(ch);
    if (easternIdx >= 0) {
      buffer.write(_latinDigits[easternIdx]);
      continue;
    }
    buffer.write(ch);
  }
  final normalized = buffer.toString();
  if (!_wholeNumber.hasMatch(normalized)) return null;
  return int.tryParse(normalized);
}

/// Validates [draft] against R-05 limits, live active Queues, and (when
/// editing) the prefix lock rule.
QueueValidationResult validateQueueDraft(
  QueueDraft draft, {
  required Iterable<QueueConfig> activeQueues,
  QueueConfig? editing,
  QueueField primaryNameField = QueueField.nameEn,
}) {
  final errors = <QueueField, QueueFieldError>{};

  final arabic = _validateName(draft.nameAr, QueueField.nameAr, errors);
  final english = _validateName(draft.nameEn, QueueField.nameEn, errors);
  if (arabic == null &&
      english == null &&
      !errors.containsKey(QueueField.nameAr) &&
      !errors.containsKey(QueueField.nameEn)) {
    errors[primaryNameField] = const BothNamesEmptyError();
  }

  final prefix = normalizeQueuePrefix(draft.prefix);
  if (!_prefixFormat.hasMatch(prefix)) {
    errors[QueueField.prefix] = const PrefixFormatError();
  } else if (editing != null &&
      editing.status != QueueStatus.closed &&
      prefix != normalizeQueuePrefix(editing.prefix)) {
    errors[QueueField.prefix] = const PrefixLockedError();
  } else {
    final conflict = findPrefixConflict(
      activeQueues,
      prefix,
      excludeQueueId: editing?.queueId,
    );
    if (conflict != null) {
      errors[QueueField.prefix] = PrefixDuplicateError(conflict);
    }
  }

  final service = _validateRange(
    draft.defaultServiceMinutes,
    QueueRuleLimits.minServiceMinutes,
    QueueRuleLimits.maxServiceMinutes,
    QueueField.defaultServiceMinutes,
    const ServiceMinutesRangeError(),
    errors,
  );
  final alert = _validateRange(
    draft.alertThreshold,
    QueueRuleLimits.minAlertThreshold,
    QueueRuleLimits.maxAlertThreshold,
    QueueField.alertThreshold,
    const AlertThresholdRangeError(),
    errors,
  );
  final grace = _validateRange(
    draft.graceTimerMinutes,
    QueueRuleLimits.minGraceTimerMinutes,
    QueueRuleLimits.maxGraceTimerMinutes,
    QueueField.graceTimerMinutes,
    const GraceTimerMinutesRangeError(),
    errors,
  );
  final cap = draft.capacityUnlimited
      ? null
      : _validateRange(
          draft.capacityCap,
          QueueRuleLimits.minCapacityCap,
          QueueRuleLimits.maxCapacityCap,
          QueueField.capacityCap,
          const CapacityCapRangeError(),
          errors,
        );

  if (errors.isNotEmpty) {
    return QueueValidationResult(
      errors: Map.unmodifiable(errors),
      values: null,
    );
  }

  return QueueValidationResult(
    errors: const {},
    values: ValidatedQueueRules(
      nameAr: arabic,
      nameEn: english,
      prefix: prefix,
      defaultServiceMinutes: service!,
      alertThreshold: alert!,
      graceTimerMinutes: grace!,
      capacityCap: cap,
    ),
  );
}

String? _validateName(
  String raw,
  QueueField field,
  Map<QueueField, QueueFieldError> errors,
) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  if (_controlCharacter.hasMatch(trimmed)) {
    errors[field] = const NameControlCharsError();
    return null;
  }
  if (trimmed.length < QueueRuleLimits.minNameLength ||
      trimmed.length > QueueRuleLimits.maxNameLength) {
    errors[field] = const NameLengthError();
    return null;
  }
  return trimmed;
}

int? _validateRange(
  String raw,
  int min,
  int max,
  QueueField field,
  QueueFieldError error,
  Map<QueueField, QueueFieldError> errors,
) {
  final value = parseQueueInteger(raw);
  if (value == null || value < min || value > max) {
    errors[field] = error;
    return null;
  }
  return value;
}
