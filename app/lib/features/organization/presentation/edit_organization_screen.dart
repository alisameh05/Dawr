import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:dawr/core/core.dart';
import 'package:dawr/core/domain/dawr_language.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/features/organization/domain/organization_validation.dart';
import 'package:dawr/features/organization/presentation/organization_form_fields.dart';
import 'package:dawr/features/organization/presentation/organization_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum _EditStep { form, review }

/// Matches `serverReadWait` so an unanswered live check never leaves the
/// review step stuck.
const _organizationCheckTimeout = Duration(seconds: 3);

/// Admin screen for editing the Organization's Arabic name, English name, and
/// category (R-03, API-05).
///
/// Validates against R-03 limits, allows clearing one language's name while
/// the other remains filled, presents a before-and-after summary listing only
/// changed fields, and sends only changed fields via `FieldPatch` (explicit
/// `null` to clear, `keep()` to omit). Because API-05 has no `requestId`, an
/// unconfirmed result offers a check of the live Organization first and never
/// retries automatically.
class EditOrganizationScreen extends ConsumerStatefulWidget {
  const EditOrganizationScreen({
    required this.orgId,
    required this.onBack,
    required this.onSaved,
    this.onDeleteOrganization,
    super.key,
  });

  final String orgId;
  final VoidCallback onBack;
  final VoidCallback onSaved;
  final VoidCallback? onDeleteOrganization;

  @override
  ConsumerState<EditOrganizationScreen> createState() =>
      _EditOrganizationScreenState();
}

class _EditOrganizationScreenState
    extends ConsumerState<EditOrganizationScreen> {
  final _nameArController = TextEditingController();
  final _nameEnController = TextEditingController();
  final _nameArFocus = FocusNode();
  final _nameEnFocus = FocusNode();
  final _categoryFocus = FocusNode();

  bool _initialized = false;
  Organization? _baseline;
  Organization? _reviewBaseline;
  OrganizationCategory? _category;
  bool _categoryFocused = false;
  _EditStep _step = _EditStep.form;

  Map<OrganizationField, OrganizationFieldError> _fieldErrors = const {};
  Map<OrganizationField, String> _serverFieldErrors = const {};
  OrganizationEditChanges? _reviewChanges;
  bool _saving = false;
  bool _checkingLive = false;
  bool _unconfirmed = false;
  String? _statusBanner;
  bool _statusIsAlert = false;

  @override
  void didUpdateWidget(EditOrganizationScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orgId != widget.orgId) {
      _initialized = false;
      _baseline = null;
      _reviewBaseline = null;
      _category = null;
      _step = _EditStep.form;
      _fieldErrors = const {};
      _serverFieldErrors = const {};
      _reviewChanges = null;
      _saving = false;
      _checkingLive = false;
      _unconfirmed = false;
      _statusBanner = null;
      _statusIsAlert = false;
    }
  }

  @override
  void dispose() {
    _nameArController.dispose();
    _nameEnController.dispose();
    _nameArFocus.dispose();
    _nameEnFocus.dispose();
    _categoryFocus.dispose();
    super.dispose();
  }

  OrganizationField _primaryNameField(AppLocalizations messages) =>
      DawrLanguage.fromTag(messages.localeName) == DawrLanguage.arabic
      ? OrganizationField.nameAr
      : OrganizationField.nameEn;

  String? _normalizedName(String raw) {
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  OrganizationDraft _currentDraft() => OrganizationDraft(
    nameAr: _nameArController.text,
    nameEn: _nameEnController.text,
    category: _category,
  );

  bool _hasRawChanges(Organization baseline) =>
      _normalizedName(_nameArController.text) != baseline.nameAr ||
      _normalizedName(_nameEnController.text) != baseline.nameEn ||
      _category != baseline.category;

  void _initializeFromOrganization(Organization org) {
    if (_initialized) return;
    _initialized = true;
    _baseline = org;
    final draft = OrganizationDraft.fromOrganization(org);
    _nameArController.text = draft.nameAr;
    _nameEnController.text = draft.nameEn;
    _category = draft.category;
  }

  /// Syncs untouched form fields to [liveOrg] so concurrent edits from another
  /// device are not reverted when saving.
  void _syncLiveOrganization(Organization liveOrg, AppLocalizations messages) {
    final prev = _baseline;
    if (!_initialized || prev == null) return;
    final unchangedMetadata =
        prev.nameAr == liveOrg.nameAr &&
        prev.nameEn == liveOrg.nameEn &&
        prev.category == liveOrg.category;
    if (unchangedMetadata) return;

    final prevDraft = OrganizationDraft.fromOrganization(prev);
    final liveDraft = OrganizationDraft.fromOrganization(liveOrg);
    var formChanged = false;

    if (_nameArController.text == prevDraft.nameAr &&
        _nameArController.text != liveDraft.nameAr) {
      _nameArController.text = liveDraft.nameAr;
      formChanged = true;
    }
    if (_nameEnController.text == prevDraft.nameEn &&
        _nameEnController.text != liveDraft.nameEn) {
      _nameEnController.text = liveDraft.nameEn;
      formChanged = true;
    }
    if (_category == prevDraft.category && _category != liveDraft.category) {
      _category = liveDraft.category;
      formChanged = true;
    }

    _baseline = liveOrg;
    if (!mounted) return;

    if (_step != _EditStep.review ||
        _reviewChanges == null ||
        _saving ||
        _checkingLive ||
        _unconfirmed) {
      if (formChanged) {
        setState(() {});
      }
      return;
    }

    final updatedChanges = _recomputeReviewChanges(liveOrg, _reviewChanges!);
    if (updatedChanges.target.nameAr == null &&
        updatedChanges.target.nameEn == null) {
      final primaryField = _primaryNameField(messages);
      setState(() {
        _step = _EditStep.form;
        _reviewChanges = null;
        _reviewBaseline = null;
        _fieldErrors = {primaryField: const BothOrgNamesEmptyError()};
        _statusBanner = null;
        _statusIsAlert = false;
      });
      _focusFirstInvalid([primaryField], primaryField);
      return;
    }
    setState(() {
      _reviewBaseline = liveOrg;
      _reviewChanges = updatedChanges;
      if (updatedChanges.isEmpty) {
        _statusBanner = messages.editOrgAlreadyUpToDate;
        _statusIsAlert = false;
      }
    });
  }

  OrganizationEditChanges _recomputeReviewChanges(
    Organization liveOrg,
    OrganizationEditChanges pendingChanges,
  ) => OrganizationEditChanges.between(
    liveOrg,
    pendingChanges.applyOnto(liveOrg),
  );

  void _onFieldChanged(OrganizationField field) {
    setState(() {
      _unconfirmed = false;
      _statusBanner = null;
      _statusIsAlert = false;
      if (_serverFieldErrors.containsKey(field)) {
        _serverFieldErrors = Map.of(_serverFieldErrors)..remove(field);
      }
      if (_fieldErrors.isNotEmpty) {
        final next = Map.of(_fieldErrors)..remove(field);
        if (field == OrganizationField.nameAr ||
            field == OrganizationField.nameEn) {
          final other = field == OrganizationField.nameAr
              ? OrganizationField.nameEn
              : OrganizationField.nameAr;
          if (next[other] is BothOrgNamesEmptyError) {
            next.remove(other);
          }
        }
        _fieldErrors = next;
      }
    });
  }

  String? _errorTextFor(OrganizationField field, AppLocalizations messages) {
    final server = _serverFieldErrors[field];
    if (server != null) return server;
    final error = _fieldErrors[field];
    if (error == null) return null;
    return organizationFieldErrorText(messages, error);
  }

  Future<void> _pickCategory() async {
    if (_saving || _checkingLive) return;
    final chosen = await showOrganizationCategoryPicker(
      context,
      initial: _category,
    );
    if (!mounted || chosen == null || chosen == _category) return;
    setState(() {
      _category = chosen;
    });
    _onFieldChanged(OrganizationField.category);
  }

  void _focusFirstInvalid(
    Iterable<OrganizationField> fields,
    OrganizationField primaryField,
  ) {
    final invalid = fields.toSet();
    final secondaryField = primaryField == OrganizationField.nameAr
        ? OrganizationField.nameEn
        : OrganizationField.nameAr;
    final order = [primaryField, secondaryField, OrganizationField.category];
    for (final field in order) {
      if (!invalid.contains(field)) continue;
      final node = switch (field) {
        OrganizationField.nameAr => _nameArFocus,
        OrganizationField.nameEn => _nameEnFocus,
        OrganizationField.category => _categoryFocus,
      };
      node.requestFocus();
      return;
    }
  }

  void _openReview(AppLocalizations messages, Organization liveOrg) {
    if (_saving || _checkingLive) return;
    if (!ref.read(offlineGuardProvider).canMutate) return;
    if (!_hasRawChanges(liveOrg)) return;

    final primaryField = _primaryNameField(messages);
    final result = validateOrganizationDraft(
      _currentDraft(),
      primaryNameField: primaryField,
    );
    if (!result.isValid) {
      setState(() {
        _fieldErrors = result.errors;
        _serverFieldErrors = const {};
        _statusBanner = null;
        _statusIsAlert = false;
      });
      _focusFirstInvalid(result.errors.keys, primaryField);
      return;
    }

    final changes = OrganizationEditChanges.between(liveOrg, result.values!);
    if (changes.isEmpty) {
      setState(() {
        _fieldErrors = const {};
        _serverFieldErrors = const {};
        _statusBanner = messages.editOrgNoChangesNote;
        _statusIsAlert = false;
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _baseline = liveOrg;
      _reviewBaseline = liveOrg;
      _reviewChanges = changes;
      _fieldErrors = const {};
      _serverFieldErrors = const {};
      _unconfirmed = false;
      _statusBanner = null;
      _statusIsAlert = false;
      _step = _EditStep.review;
    });
  }

  void _leaveReview() {
    if (_saving || _checkingLive) return;
    setState(() {
      _step = _EditStep.form;
      _reviewBaseline = null;
      _unconfirmed = false;
      _statusBanner = null;
      _statusIsAlert = false;
    });
  }

  Future<void> _save(AppLocalizations messages) async {
    if (_saving || _checkingLive || _unconfirmed) return;
    if (!ref.read(offlineGuardProvider).canMutate) return;
    final changes = _reviewChanges;
    if (changes == null || changes.isEmpty) return;

    final repo = ref.read(organizationRepositoryProvider);
    if (repo == null) return;

    setState(() {
      _saving = true;
      _statusBanner = null;
      _statusIsAlert = false;
    });

    try {
      await repo.updateOrganization(
        orgId: widget.orgId,
        nameAr: changes.nameAr,
        nameEn: changes.nameEn,
        category: changes.category,
      );
      if (!mounted) return;
      ref.read(organizationUpdatedNoticeProvider.notifier).markUpdated();
      setState(() => _saving = false);
      widget.onSaved();
    } on Object catch (error) {
      if (!mounted) return;
      if (isUnconfirmed(error)) {
        setState(() {
          _saving = false;
          _unconfirmed = true;
          _statusBanner = null;
          _statusIsAlert = false;
        });
        return;
      }
      _handleSaveFailure(error, messages);
    }
  }

  void _handleSaveFailure(Object error, AppLocalizations messages) {
    if (error is ApiFailure && error.errorCode == 'invalid_input') {
      if (error.params['field'] case final String rawField) {
        final field = organizationFieldFromWireName(rawField);
        if (field != null) {
          final message = organizationServerFieldErrorMessage(
            messages,
            field,
            error,
            nameAr: _nameArController.text,
            nameEn: _nameEnController.text,
          );
          setState(() {
            _saving = false;
            _unconfirmed = false;
            _step = _EditStep.form;
            _serverFieldErrors = {field: message};
            _statusBanner = null;
            _statusIsAlert = false;
          });
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              _focusFirstInvalid([field], _primaryNameField(messages));
            }
          });
          return;
        }
      }
    }
    setState(() {
      _saving = false;
      _unconfirmed = false;
      _statusBanner = failureCopy(messages, error);
      _statusIsAlert = true;
    });
  }

  Future<void> _checkLiveOrganization(AppLocalizations messages) async {
    if (_checkingLive || _saving) return;
    if (!ref.read(offlineGuardProvider).canMutate) return;

    setState(() {
      _checkingLive = true;
      _statusBanner = null;
      _statusIsAlert = false;
    });

    try {
      final repo = ref.read(organizationRepositoryProvider);
      if (repo == null) {
        throw const ApiFailure(errorCode: 'unauthenticated');
      }
      final fresh =
          (await repo
                  .watchOrganizationAndQueues(widget.orgId)
                  .where((snapshot) => !snapshot.isFromCache)
                  .first
                  .timeout(_organizationCheckTimeout))
              .data;
      if (!mounted) return;
      final liveOrg = fresh.organization;
      final pendingChanges = _reviewChanges;
      if (pendingChanges != null &&
          pendingChanges.matchesOrganization(liveOrg)) {
        ref.read(organizationUpdatedNoticeProvider.notifier).markUpdated();
        setState(() {
          _checkingLive = false;
          _unconfirmed = false;
        });
        widget.onSaved();
        return;
      }

      // Not saved yet: sync untouched fields and let the Admin decide to save.
      _syncLiveOrganization(liveOrg, messages);
      setState(() {
        _checkingLive = false;
        _unconfirmed = false;
        if (pendingChanges != null) {
          _reviewBaseline = liveOrg;
          _reviewChanges = _recomputeReviewChanges(liveOrg, pendingChanges);
        }
        _statusBanner = messages.editOrgCheckNotSaved;
        _statusIsAlert = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _checkingLive = false;
        _statusBanner = messages.editOrgCheckFailed;
        _statusIsAlert = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final format = PaperPassFormat(messages.localeName);
    final guard = ref.watch(offlineGuardProvider);
    final isOffline = guard.isOffline;
    final canMutate = guard.canMutate;
    final isBusy = _saving || _checkingLive;
    final orgAsync = ref.watch(organizationAndQueuesProvider(widget.orgId));

    ref.listen<AsyncValue<OrganizationAndQueues>>(
      organizationAndQueuesProvider(widget.orgId),
      (_, next) {
        if (next case AsyncData(:final value)) {
          _syncLiveOrganization(value.organization, messages);
        }
      },
    );

    final primaryFirstArabic =
        DawrLanguage.fromTag(messages.localeName) == DawrLanguage.arabic;

    return PopScope(
      canPop: !isBusy && _step == _EditStep.form,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || isBusy) return;
        if (_step == _EditStep.review) {
          _leaveReview();
        }
      },
      child: Scaffold(
        key: const Key('edit_organization_screen'),
        appBar: AppBar(
          notificationPredicate: (_) => false,
          leading: BackButton(
            key: const Key('edit_org_back'),
            onPressed: isBusy
                ? null
                : _step == _EditStep.review
                ? _leaveReview
                : widget.onBack,
          ),
          title: Text(
            _step == _EditStep.review
                ? messages.editOrgReviewTitle
                : messages.editOrgTitle,
          ),
        ),
        body: SafeArea(
          child: orgAsync.when(
            loading: () => TicketSkeleton(label: messages.adminOverviewLoading),
            error: (error, _) => Padding(
              padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
              child: TicketRetry(
                key: const Key('edit_org_error'),
                message: failureCopy(messages, error),
                retry: () =>
                    ref.invalidate(organizationAndQueuesProvider(widget.orgId)),
              ),
            ),
            data: (data) {
              final liveOrg = data.organization;
              _initializeFromOrganization(liveOrg);
              final baseline = _baseline ?? liveOrg;

              if (_step == _EditStep.review && _reviewChanges != null) {
                return _ReviewChangesView(
                  baseline: _reviewBaseline ?? baseline,
                  changes: _reviewChanges!,
                  isOffline: isOffline,
                  canMutate: canMutate,
                  saving: _saving,
                  checkingLive: _checkingLive,
                  unconfirmed: _unconfirmed,
                  statusBanner: _statusBanner,
                  statusIsAlert: _statusIsAlert,
                  onSave: () => _save(messages),
                  onCheckLive: () => _checkLiveOrganization(messages),
                  onBackToEdit: _leaveReview,
                );
              }

              final hasChanges = _hasRawChanges(baseline);
              final arField = _buildNameField(
                keyName: 'edit_org_name_ar',
                field: OrganizationField.nameAr,
                controller: _nameArController,
                focusNode: _nameArFocus,
                label: messages.createOrgNameArLabel,
                textDirection: TextDirection.rtl,
                messages: messages,
                format: format,
              );
              final enField = _buildNameField(
                keyName: 'edit_org_name_en',
                field: OrganizationField.nameEn,
                controller: _nameEnController,
                focusNode: _nameEnFocus,
                label: messages.createOrgNameEnLabel,
                textDirection: TextDirection.ltr,
                messages: messages,
                format: format,
              );

              return SingleChildScrollView(
                key: const Key('edit_org_form_scroll'),
                padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
                child: Column(
                  key: const Key('edit_org_form'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: PaperPassMetrics.md,
                  children: [
                    Center(
                      child: DawrLogo(
                        size: 40,
                        semanticLabel: messages.logoLabel,
                      ),
                    ),
                    Text(
                      messages.createOrgHelp,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (isOffline)
                      InfoNote(
                        key: const Key('edit_org_offline_note'),
                        icon: Icons.cloud_off_outlined,
                        text: messages.editOrgOfflineNote,
                      ),
                    if (primaryFirstArabic) ...[
                      arField,
                      enField,
                    ] else ...[
                      enField,
                      arField,
                    ],
                    OrganizationCategoryField(
                      key: const Key('edit_org_category'),
                      focusNode: _categoryFocus,
                      focused: _categoryFocused,
                      onFocusChange: (focused) =>
                          setState(() => _categoryFocused = focused),
                      label: messages.createOrgCategoryLabel,
                      placeholder: messages.createOrgCategoryPlaceholder,
                      selectedLabel: _category == null
                          ? null
                          : organizationCategoryLabel(messages, _category!),
                      error: _errorTextFor(
                        OrganizationField.category,
                        messages,
                      ),
                      enabled: !isBusy,
                      onTap: _pickCategory,
                    ),
                    if (!hasChanges && !isOffline && _statusBanner == null)
                      InfoNote(
                        key: const Key('edit_org_no_changes_note'),
                        icon: Icons.info_outline_rounded,
                        text: messages.editOrgNoChangesNote,
                      ),
                    if (_statusBanner != null)
                      InlineStatus(
                        key: const Key('edit_org_status_banner'),
                        text: _statusBanner!,
                        isAlert: _statusIsAlert,
                        isAnnounced: !isOffline,
                      ),
                    const SizedBox(height: PaperPassMetrics.xs),
                    DawrPrimaryButton(
                      key: const Key('edit_org_review'),
                      label: messages.editOrgReviewAction,
                      onPressed:
                          hasChanges && canMutate && !isOffline && !isBusy
                          ? () => _openReview(messages, liveOrg)
                          : null,
                    ),
                    if (widget.onDeleteOrganization
                        case final onDeleteOrganization?) ...[
                      const SizedBox(height: PaperPassMetrics.md),
                      Divider(height: 1, color: scheme.outlineVariant),
                      const SizedBox(height: PaperPassMetrics.sm),
                      DawrDestructiveButton(
                        key: const Key('edit_org_delete_venue'),
                        label: messages.deleteOrgEntryAction,
                        onPressed: isBusy ? null : onDeleteOrganization,
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildNameField({
    required String keyName,
    required OrganizationField field,
    required TextEditingController controller,
    required FocusNode focusNode,
    required String label,
    required TextDirection textDirection,
    required AppLocalizations messages,
    required PaperPassFormat format,
  }) {
    final used = controller.text.trim().length;
    final countText = messages.createOrgCharCount(
      format.count(used),
      format.count(OrganizationRuleLimits.maxNameLength),
    );
    return OrganizationCountedNameField(
      key: Key(keyName),
      controller: controller,
      focusNode: focusNode,
      label: label,
      countText: countText,
      error: _errorTextFor(field, messages),
      enabled: !_saving && !_checkingLive,
      textDirection: textDirection,
      onChanged: (_) => _onFieldChanged(field),
    );
  }
}

class _ReviewChangesView extends StatelessWidget {
  const _ReviewChangesView({
    required this.baseline,
    required this.changes,
    required this.isOffline,
    required this.canMutate,
    required this.saving,
    required this.checkingLive,
    required this.unconfirmed,
    required this.statusBanner,
    required this.statusIsAlert,
    required this.onSave,
    required this.onCheckLive,
    required this.onBackToEdit,
  });

  final Organization baseline;
  final OrganizationEditChanges changes;
  final bool isOffline;
  final bool canMutate;
  final bool saving;
  final bool checkingLive;
  final bool unconfirmed;
  final String? statusBanner;
  final bool statusIsAlert;
  final VoidCallback onSave;
  final VoidCallback onCheckLive;
  final VoidCallback onBackToEdit;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;

    String formatOptionalName(String? value) =>
        value == null ? messages.editOrgNoValue : '\u2068$value\u2069';

    String fieldLabel(OrganizationField field) => switch (field) {
      OrganizationField.nameAr => messages.createOrgNameArLabel,
      OrganizationField.nameEn => messages.createOrgNameEnLabel,
      OrganizationField.category => messages.createOrgCategoryLabel,
    };

    String beforeValue(OrganizationField field) => switch (field) {
      OrganizationField.nameAr => formatOptionalName(baseline.nameAr),
      OrganizationField.nameEn => formatOptionalName(baseline.nameEn),
      OrganizationField.category => organizationCategoryLabel(
        messages,
        baseline.category,
      ),
    };

    String afterValue(OrganizationField field) => switch (field) {
      OrganizationField.nameAr => formatOptionalName(changes.target.nameAr),
      OrganizationField.nameEn => formatOptionalName(changes.target.nameEn),
      OrganizationField.category => organizationCategoryLabel(
        messages,
        changes.target.category,
      ),
    };

    return SingleChildScrollView(
      key: const Key('edit_org_review_view'),
      padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: PaperPassMetrics.md,
        children: [
          if (isOffline)
            InfoNote(
              key: const Key('edit_org_review_offline_note'),
              icon: Icons.cloud_off_outlined,
              text: messages.editOrgOfflineNote,
            ),
          if (unconfirmed)
            DecoratedBox(
              key: const Key('edit_org_uncertain'),
              decoration: BoxDecoration(
                color: colors.warning,
                borderRadius: BorderRadius.circular(
                  PaperPassMetrics.largeRadius,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(PaperPassMetrics.md),
                child: Semantics(
                  role: SemanticsRole.alert,
                  container: true,
                  explicitChildNodes: true,
                  child: Semantics(
                    liveRegion:
                        !isOffline && !checkingLive && statusBanner == null,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: PaperPassMetrics.xs,
                      children: [
                        Text(
                          messages.editOrgUncertainTitle,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: colors.onWarning,
                          ),
                        ),
                        Text(
                          messages.editOrgUncertainBody,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onWarning,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (statusBanner != null)
            InlineStatus(
              key: const Key('edit_org_review_status'),
              text: statusBanner!,
              isAlert: statusIsAlert,
              isAnnounced: !isOffline,
            ),
          for (final field in changes.changedFields)
            _ChangeCard(
              key: Key('edit_org_change_${field.name}'),
              label: fieldLabel(field),
              before: beforeValue(field),
              after: afterValue(field),
            ),
          if (changes.isEmpty && statusBanner == null)
            InfoNote(
              key: const Key('edit_org_review_empty'),
              icon: Icons.check_circle_outline_rounded,
              text: messages.editOrgAlreadyUpToDate,
            ),
          if (checkingLive)
            InlineStatus(
              key: const Key('edit_org_checking_status'),
              text: messages.editOrgCheckingLive,
              isAlert: false,
              isAnnounced: !isOffline,
            ),
          if (unconfirmed)
            DawrPrimaryButton(
              key: const Key('edit_org_check_live'),
              label: messages.editOrgCheckLiveAction,
              onPressed: canMutate && !isOffline && !checkingLive
                  ? onCheckLive
                  : null,
            )
          else
            DawrPrimaryButton(
              key: const Key('edit_org_save'),
              label: saving
                  ? messages.editOrgSavingStatus
                  : messages.editOrgSaveAction,
              onPressed: canMutate && !isOffline && !saving && !changes.isEmpty
                  ? onSave
                  : null,
            ),
          DawrSecondaryButton(
            key: const Key('edit_org_back_to_edit'),
            label: messages.editOrgBackToEditAction,
            onPressed: saving || checkingLive ? null : onBackToEdit,
          ),
        ],
      ),
    );
  }
}

class _ChangeCard extends StatelessWidget {
  const _ChangeCard({
    required this.label,
    required this.before,
    required this.after,
    super.key,
  });

  final String label;
  final String before;
  final String after;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.extension<PaperPassColors>()!;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(PaperPassMetrics.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: PaperPassMetrics.sm,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: PaperPassMetrics.sm,
              runSpacing: PaperPassMetrics.xs,
              children: [
                Text(label, style: theme.textTheme.labelLarge),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: PaperPassMetrics.sm,
                    vertical: PaperPassMetrics.xs,
                  ),
                  decoration: BoxDecoration(
                    color: colors.success,
                    borderRadius: const BorderRadius.all(
                      Radius.circular(PaperPassMetrics.fullRadius),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: PaperPassMetrics.xs,
                    children: [
                      Icon(
                        Icons.check_circle_outline_rounded,
                        size: 14,
                        color: colors.onSuccess,
                      ),
                      Text(
                        messages.editOrgUpdatedBadge,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSuccess,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Divider(height: 1, color: scheme.outlineVariant),
            _BeforeAfterLine(
              caption: messages.editOrgBeforeLabel,
              value: before,
              valueColor: scheme.onSurfaceVariant,
            ),
            _BeforeAfterLine(
              caption: messages.editOrgAfterLabel,
              value: after,
              valueColor: scheme.onSurface,
              emphasized: true,
            ),
          ],
        ),
      ),
    );
  }
}

class _BeforeAfterLine extends StatelessWidget {
  const _BeforeAfterLine({
    required this.caption,
    required this.value,
    required this.valueColor,
    this.emphasized = false,
  });

  final String caption;
  final String value;
  final Color valueColor;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: PaperPassMetrics.xs,
      children: [
        Text(
          caption,
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        Text(
          value,
          style:
              (emphasized
                      ? theme.textTheme.bodyLarge
                      : theme.textTheme.bodyMedium)
                  ?.copyWith(color: valueColor),
        ),
      ],
    );
  }
}
