import 'package:dawr/core/domain/ticket_models.dart';

/// R-03 / API-04 Organization name limits.
abstract final class OrganizationRuleLimits {
  static const int minNameLength = 2;
  static const int maxNameLength = 80;
}

final _controlCharacter = RegExp(r'[\u0000-\u001f\u007f]');

/// Editable fields in the Organization creation form.
enum OrganizationField { nameAr, nameEn, category }

/// Maps an API-04 `invalid_input` `params['field']` wire name to an
/// [OrganizationField], or `null` for non-field errors.
OrganizationField? organizationFieldFromWireName(String? field) =>
    switch (field) {
      'nameAr' => OrganizationField.nameAr,
      'nameEn' => OrganizationField.nameEn,
      'category' => OrganizationField.category,
      _ => null,
    };

/// Typed validation errors mapped to localized copy in presentation.
sealed class OrganizationFieldError {
  const OrganizationFieldError();
}

final class BothOrgNamesEmptyError extends OrganizationFieldError {
  const BothOrgNamesEmptyError();
}

final class OrgNameLengthError extends OrganizationFieldError {
  const OrgNameLengthError();
}

final class OrgNameControlCharsError extends OrganizationFieldError {
  const OrgNameControlCharsError();
}

final class OrgCategoryRequiredError extends OrganizationFieldError {
  const OrgCategoryRequiredError();
}

/// Raw user input currently held in the Organization creation form.
final class OrganizationDraft {
  const OrganizationDraft({
    required this.nameAr,
    required this.nameEn,
    required this.category,
  });

  final String nameAr;
  final String nameEn;
  final OrganizationCategory? category;
}

/// Validated, normalized Organization input ready for API-04.
final class ValidatedOrganization {
  const ValidatedOrganization({
    required this.nameAr,
    required this.nameEn,
    required this.category,
  });

  final String? nameAr;
  final String? nameEn;
  final OrganizationCategory category;
}

/// Result of validating an [OrganizationDraft] against R-03 / API-04 rules.
final class OrganizationValidationResult {
  const OrganizationValidationResult({
    required this.errors,
    required this.values,
  });

  final Map<OrganizationField, OrganizationFieldError> errors;
  final ValidatedOrganization? values;

  bool get isValid => errors.isEmpty && values != null;
}

/// Validates [draft] before calling API-04 `createOrganization`.
OrganizationValidationResult validateOrganizationDraft(
  OrganizationDraft draft, {
  OrganizationField primaryNameField = OrganizationField.nameEn,
}) {
  final errors = <OrganizationField, OrganizationFieldError>{};

  final arabic = _validateName(draft.nameAr, OrganizationField.nameAr, errors);
  final english = _validateName(draft.nameEn, OrganizationField.nameEn, errors);
  if (arabic == null &&
      english == null &&
      !errors.containsKey(OrganizationField.nameAr) &&
      !errors.containsKey(OrganizationField.nameEn)) {
    errors[primaryNameField] = const BothOrgNamesEmptyError();
  }

  final category = draft.category;
  if (category == null) {
    errors[OrganizationField.category] = const OrgCategoryRequiredError();
  }

  if (errors.isNotEmpty) {
    return OrganizationValidationResult(
      errors: Map.unmodifiable(errors),
      values: null,
    );
  }

  return OrganizationValidationResult(
    errors: const {},
    values: ValidatedOrganization(
      nameAr: arabic,
      nameEn: english,
      category: category!,
    ),
  );
}

String? _validateName(
  String raw,
  OrganizationField field,
  Map<OrganizationField, OrganizationFieldError> errors,
) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  if (_controlCharacter.hasMatch(trimmed)) {
    errors[field] = const OrgNameControlCharsError();
    return null;
  }
  if (trimmed.length < OrganizationRuleLimits.minNameLength ||
      trimmed.length > OrganizationRuleLimits.maxNameLength) {
    errors[field] = const OrgNameLengthError();
    return null;
  }
  return trimmed;
}
