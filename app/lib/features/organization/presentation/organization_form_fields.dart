import 'dart:ui' show SemanticsRole;

import 'package:dawr/core/core.dart';
import 'package:dawr/features/organization/domain/organization_validation.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';

/// Localized label for each [OrganizationCategory] value.
String organizationCategoryLabel(
  AppLocalizations messages,
  OrganizationCategory category,
) => switch (category) {
  OrganizationCategory.universityOffice => messages.orgCategoryUniversityOffice,
  OrganizationCategory.clinic => messages.orgCategoryClinic,
  OrganizationCategory.barbershop => messages.orgCategoryBarbershop,
  OrganizationCategory.serviceCenter => messages.orgCategoryServiceCenter,
  OrganizationCategory.other => messages.orgCategoryOther,
};

/// Maps a typed [OrganizationFieldError] to localized inline field copy.
String organizationFieldErrorText(
  AppLocalizations messages,
  OrganizationFieldError error,
) => switch (error) {
  BothOrgNamesEmptyError() => messages.createOrgErrorBothNamesEmpty,
  OrgNameLengthError() => messages.createOrgErrorNameLength,
  OrgNameControlCharsError() => messages.createOrgErrorNameControlChars,
  OrgCategoryRequiredError() => messages.createOrgErrorCategoryRequired,
};

/// Maps a server `invalid_input` failure naming [field] to localized field copy.
String organizationServerFieldErrorMessage(
  AppLocalizations messages,
  OrganizationField field,
  ApiFailure failure, {
  required String nameAr,
  required String nameEn,
}) {
  final trimmedAr = nameAr.trim();
  final trimmedEn = nameEn.trim();
  switch (field) {
    case OrganizationField.category:
      return messages.createOrgErrorCategoryRequired;
    case OrganizationField.nameAr || OrganizationField.nameEn:
      final value = field == OrganizationField.nameAr ? trimmedAr : trimmedEn;
      if (trimmedAr.isEmpty && trimmedEn.isEmpty) {
        return messages.createOrgErrorBothNamesEmpty;
      }
      if (value.isNotEmpty && hasOrgNameControlChars(value)) {
        return messages.createOrgErrorNameControlChars;
      }
      if (value.isNotEmpty &&
          (value.length < OrganizationRuleLimits.minNameLength ||
              value.length > OrganizationRuleLimits.maxNameLength)) {
        return messages.createOrgErrorNameLength;
      }
      return errorPresenterFor(messages).present(failure);
  }
}

/// Shows the Organization category bottom sheet picker.
Future<OrganizationCategory?> showOrganizationCategoryPicker(
  BuildContext context, {
  required OrganizationCategory? initial,
}) => showModalBottomSheet<OrganizationCategory>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _OrganizationCategoryPickerSheet(initial: initial),
);

/// Text field with inline character count and error message for Organization
/// Arabic/English names (R-03).
class OrganizationCountedNameField extends StatelessWidget {
  const OrganizationCountedNameField({
    required this.controller,
    required this.focusNode,
    required this.label,
    required this.countText,
    required this.error,
    required this.enabled,
    required this.textDirection,
    required this.onChanged,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String label;
  final String countText;
  final String? error;
  final bool enabled;
  final TextDirection textDirection;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Focus(
      canRequestFocus: false,
      child: Builder(
        builder: (context) {
          final focused = Focus.of(context).hasFocus;
          OutlineInputBorder errorBorder(double width) => OutlineInputBorder(
            borderRadius: const BorderRadius.all(
              Radius.circular(PaperPassMetrics.largeRadius),
            ),
            borderSide: BorderSide(color: scheme.error, width: width),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MergeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: PaperPassMetrics.sm,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      spacing: PaperPassMetrics.sm,
                      children: [
                        Expanded(
                          child: Text(label, style: theme.textTheme.labelLarge),
                        ),
                        Text(
                          countText,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: error == null
                                ? scheme.onSurfaceVariant
                                : scheme.error,
                          ),
                        ),
                      ],
                    ),
                    PaperPassTheme.focusRing(
                      scheme.surface,
                      TextField(
                        controller: controller,
                        focusNode: focusNode,
                        enabled: enabled,
                        textDirection: textDirection,
                        textInputAction: TextInputAction.next,
                        onChanged: onChanged,
                        decoration: InputDecoration(
                          enabledBorder: error == null ? null : errorBorder(1),
                          focusedBorder: error == null ? null : errorBorder(2),
                        ),
                      ),
                      focused: focused,
                    ),
                  ],
                ),
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: PaperPassMetrics.md,
                    end: PaperPassMetrics.md,
                    top: PaperPassMetrics.sm,
                  ),
                  child: Semantics(
                    role: SemanticsRole.alert,
                    container: true,
                    explicitChildNodes: true,
                    child: Semantics(
                      liveRegion: focused,
                      child: Text(
                        error!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.error,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Interactive selector field for an Organization's venue category.
class OrganizationCategoryField extends StatelessWidget {
  const OrganizationCategoryField({
    required this.focusNode,
    required this.focused,
    required this.onFocusChange,
    required this.label,
    required this.placeholder,
    required this.selectedLabel,
    required this.error,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final FocusNode focusNode;
  final bool focused;
  final ValueChanged<bool> onFocusChange;
  final String label;
  final String placeholder;
  final String? selectedLabel;
  final String? error;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasSelection = selectedLabel != null;
    final borderColor = error != null
        ? scheme.error
        : focused
        ? scheme.primary
        : scheme.outline;
    final borderWidth = focused ? 2.0 : 1.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: PaperPassMetrics.sm,
            children: [
              Text(label, style: theme.textTheme.labelLarge),
              PaperPassTheme.focusRing(
                scheme.surface,
                Material(
                  color: scheme.surface,
                  shape: RoundedRectangleBorder(
                    side: BorderSide(color: borderColor, width: borderWidth),
                    borderRadius: const BorderRadius.all(
                      Radius.circular(PaperPassMetrics.largeRadius),
                    ),
                  ),
                  child: InkWell(
                    focusNode: focusNode,
                    onFocusChange: onFocusChange,
                    borderRadius: const BorderRadius.all(
                      Radius.circular(PaperPassMetrics.largeRadius),
                    ),
                    onTap: enabled ? onTap : null,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: PaperPassMetrics.minimumTarget,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: PaperPassMetrics.md,
                          vertical: PaperPassMetrics.sm + PaperPassMetrics.xs,
                        ),
                        child: Row(
                          spacing: PaperPassMetrics.sm,
                          children: [
                            Expanded(
                              child: Text(
                                hasSelection ? selectedLabel! : placeholder,
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  color: !enabled
                                      ? scheme.onSurface.withValues(alpha: 0.38)
                                      : hasSelection
                                      ? scheme.onSurface
                                      : scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.expand_more_rounded,
                              color: scheme.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                focused: focused,
              ),
            ],
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: PaperPassMetrics.md,
              end: PaperPassMetrics.md,
              top: PaperPassMetrics.sm,
            ),
            child: Semantics(
              role: SemanticsRole.alert,
              container: true,
              explicitChildNodes: true,
              child: Semantics(
                liveRegion: focused,
                child: Text(
                  error!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.error,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _OrganizationCategoryPickerSheet extends StatefulWidget {
  const _OrganizationCategoryPickerSheet({required this.initial});

  final OrganizationCategory? initial;

  @override
  State<_OrganizationCategoryPickerSheet> createState() =>
      _OrganizationCategoryPickerSheetState();
}

class _OrganizationCategoryPickerSheetState
    extends State<_OrganizationCategoryPickerSheet> {
  late OrganizationCategory? _selected = widget.initial;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          PaperPassMetrics.pageMargin,
          0,
          PaperPassMetrics.pageMargin,
          PaperPassMetrics.lg,
        ),
        child: Column(
          key: const Key('create_org_category_sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: PaperPassMetrics.sm,
          children: [
            Semantics(
              header: true,
              child: Text(
                messages.createOrgCategorySheetTitle,
                style: theme.textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: PaperPassMetrics.xs),
            RadioGroup<OrganizationCategory>(
              groupValue: _selected,
              onChanged: (value) {
                if (value != null) setState(() => _selected = value);
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: PaperPassMetrics.sm,
                children: [
                  for (final category in OrganizationCategory.values)
                    DawrRadioTile<OrganizationCategory>(
                      key: Key('org_category_option_${category.wireValue}'),
                      value: category,
                      label: organizationCategoryLabel(messages, category),
                      enabled: true,
                      chosen: _selected == category,
                    ),
                ],
              ),
            ),
            const SizedBox(height: PaperPassMetrics.sm),
            DawrPrimaryButton(
              key: const Key('create_org_category_done'),
              label: messages.createOrgCategoryDone,
              onPressed: _selected == null
                  ? null
                  : () => Navigator.of(context).pop(_selected),
            ),
          ],
        ),
      ),
    );
  }
}
