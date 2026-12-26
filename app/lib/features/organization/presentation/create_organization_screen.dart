import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:dawr/core/core.dart';
import 'package:dawr/core/domain/dawr_language.dart';
import 'package:dawr/core/presentation/request_id_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/domain/organization_validation.dart';
import 'package:dawr/features/organization/presentation/organization_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _membershipCheckTimeout = Duration(seconds: 3);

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

/// Service Provider screen for creating a new Organization (R-03, API-04,
/// SC-01).
///
/// Names and category are validated on the device before sending. The venue
/// goes live on submit and the live profile stream moves the Admin to Overview.
/// After an unconfirmed result, "Try again" reuses the same `requestId` so a
/// lost reply never creates a duplicate Organization.
class CreateOrganizationScreen extends ConsumerStatefulWidget {
  const CreateOrganizationScreen({required this.onBack, super.key});

  final VoidCallback onBack;

  @override
  ConsumerState<CreateOrganizationScreen> createState() =>
      _CreateOrganizationScreenState();
}

class _CreateOrganizationScreenState
    extends ConsumerState<CreateOrganizationScreen> {
  final _nameArController = TextEditingController();
  final _nameEnController = TextEditingController();
  final _nameArFocus = FocusNode();
  final _nameEnFocus = FocusNode();
  final _categoryFocus = FocusNode();

  OrganizationCategory? _category;
  Map<OrganizationField, OrganizationFieldError> _fieldErrors = const {};
  Map<OrganizationField, String> _serverFieldErrors = const {};
  bool _saving = false;
  bool _unconfirmed = false;
  bool _alreadyMember = false;
  bool _checkingMembership = false;
  String? _statusBanner;
  bool _statusIsAlert = false;
  String? _pendingRequestId;
  bool _categoryFocused = false;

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

  OrganizationDraft _currentDraft() => OrganizationDraft(
    nameAr: _nameArController.text,
    nameEn: _nameEnController.text,
    category: _category,
  );

  void _onFieldChanged(OrganizationField field) {
    setState(() {
      _pendingRequestId = null;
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
    return switch (error) {
      BothOrgNamesEmptyError() => messages.createOrgErrorBothNamesEmpty,
      OrgNameLengthError() => messages.createOrgErrorNameLength,
      OrgNameControlCharsError() => messages.createOrgErrorNameControlChars,
      OrgCategoryRequiredError() => messages.createOrgErrorCategoryRequired,
    };
  }

  String _serverFieldErrorMessage(
    AppLocalizations messages,
    OrganizationField field,
  ) => switch (field) {
    OrganizationField.nameAr ||
    OrganizationField.nameEn => messages.createOrgErrorNameLength,
    OrganizationField.category => messages.createOrgErrorCategoryRequired,
  };

  Future<void> _pickCategory(AppLocalizations messages) async {
    if (_saving) return;
    final chosen = await showModalBottomSheet<OrganizationCategory>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => _CategoryPickerSheet(initial: _category),
    );
    if (!mounted || chosen == null) return;
    if (chosen == _category) return;
    setState(() {
      _category = chosen;
    });
    _onFieldChanged(OrganizationField.category);
  }

  Future<void> _submit(AppLocalizations messages) async {
    if (_saving) return;
    if (!ref.read(offlineGuardProvider).canMutate) return;

    final primaryField = _primaryNameField(messages);
    final result = validateOrganizationDraft(
      _currentDraft(),
      primaryNameField: primaryField,
    );
    if (!result.isValid) {
      setState(() {
        _pendingRequestId = null;
        _unconfirmed = false;
        _statusBanner = null;
        _statusIsAlert = false;
        _serverFieldErrors = const {};
        _fieldErrors = result.errors;
      });
      _focusFirstInvalid(result.errors, primaryField);
      return;
    }

    final repo = ref.read(organizationRepositoryProvider);
    if (repo == null) return;

    final values = result.values!;
    final requestId = _pendingRequestId ??= ref
        .read(requestIdGeneratorProvider)
        .next();

    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _statusBanner = null;
      _statusIsAlert = false;
      _fieldErrors = const {};
      _serverFieldErrors = const {};
    });

    try {
      await repo.createOrganization(
        requestId: requestId,
        nameAr: values.nameAr,
        nameEn: values.nameEn,
        category: values.category,
      );
      // Stay locked until the live profile stream moves the Admin to Overview.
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
      _handleCreateFailure(error, messages);
    }
  }

  void _focusFirstInvalid(
    Map<OrganizationField, OrganizationFieldError> errors,
    OrganizationField primaryField,
  ) {
    final secondaryField = primaryField == OrganizationField.nameAr
        ? OrganizationField.nameEn
        : OrganizationField.nameAr;
    final order = [primaryField, secondaryField, OrganizationField.category];
    for (final field in order) {
      if (!errors.containsKey(field)) continue;
      final node = switch (field) {
        OrganizationField.nameAr => _nameArFocus,
        OrganizationField.nameEn => _nameEnFocus,
        OrganizationField.category => _categoryFocus,
      };
      node.requestFocus();
      return;
    }
  }

  void _handleCreateFailure(Object error, AppLocalizations messages) {
    if (error is ApiFailure) {
      if (error.errorCode == 'already_in_organization') {
        setState(() {
          _saving = false;
          _unconfirmed = false;
          _pendingRequestId = null;
          _alreadyMember = true;
          _statusBanner = null;
          _statusIsAlert = false;
        });
        return;
      }
      if (error.errorCode == 'invalid_input') {
        final field = organizationFieldFromWireName(
          error.params['field'] as String?,
        );
        if (field != null) {
          setState(() {
            _saving = false;
            _unconfirmed = false;
            _pendingRequestId = null;
            _serverFieldErrors = {
              field: _serverFieldErrorMessage(messages, field),
            };
          });
          _focusFirstInvalid({
            field: const OrgNameLengthError(),
          }, _primaryNameField(messages));
          return;
        }
      }
    }
    setState(() {
      _saving = false;
      _unconfirmed = false;
      _pendingRequestId = null;
      _statusBanner = failureCopy(messages, error);
      _statusIsAlert = true;
    });
  }

  Future<void> _returnToWorkspace(AppLocalizations messages) async {
    if (_checkingMembership) return;
    final liveSession = ref.read(accountSessionProvider);
    if (liveSession is SessionStaff || liveSession is SessionAdmin) {
      return;
    }
    if (ref.read(offlineGuardProvider).isOffline) return;
    final uid = liveSession.profile?.uid;
    if (uid == null) return;

    setState(() {
      _checkingMembership = true;
      _statusBanner = null;
      _statusIsAlert = false;
    });

    try {
      final profile = await _readServerProfile(uid);
      if (!mounted) return;
      if (profile != null && profile.orgId != null) {
        ref.invalidate(userProfileProvider);
        final settled = await _waitForSettledSession();
        if (!mounted) return;
        if (settled is SessionCheckFailed) {
          setState(() {
            _checkingMembership = false;
            _statusBanner = messages.createOrgCheckMembershipFailed;
            _statusIsAlert = true;
          });
        }
        return;
      }
      setState(() {
        _checkingMembership = false;
        _alreadyMember = false;
        _statusBanner = messages.createOrgNotMemberAfterCheck;
        _statusIsAlert = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _checkingMembership = false;
        _statusBanner = messages.createOrgCheckMembershipFailed;
        _statusIsAlert = true;
      });
    }
  }

  Future<SessionState> _waitForSettledSession() async {
    bool isSettled(SessionState session) =>
        session is SessionAdmin ||
        session is SessionStaff ||
        session is SessionCheckFailed;

    final current = ref.read(accountSessionProvider);
    if (isSettled(current)) return current;

    final completer = Completer<SessionState>();
    final subscription = ref.listenManual<SessionState>(
      accountSessionProvider,
      (_, next) {
        if (!completer.isCompleted && isSettled(next)) {
          completer.complete(next);
        }
      },
    );
    try {
      return await completer.future.timeout(_membershipCheckTimeout);
    } finally {
      subscription.close();
    }
  }

  Future<UserAccount?> _readServerProfile(String uid) async {
    final answer = Completer<UserAccount?>();
    final read = ref.read(authRepositoryProvider).watchUserProfile(uid);
    void fail(Object error) {
      if (!answer.isCompleted) answer.completeError(error);
    }

    final subscription = read.listen(
      (snapshot) {
        if (answer.isCompleted) return;
        if (!snapshot.isFromCache) return answer.complete(snapshot.data);
        if (snapshot.serverAttempted) {
          fail(const ApiFailure(errorCode: 'service_unavailable'));
        }
      },
      onError: fail,
      onDone: () => fail(const ApiFailure(errorCode: 'service_unavailable')),
    );
    try {
      return await answer.future.timeout(_membershipCheckTimeout);
    } finally {
      unawaited(subscription.cancel());
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final format = PaperPassFormat(messages.localeName);
    // Keep the membership sync listener alive while this screen is open.
    ref.watch(organizationRepositoryProvider);
    final guard = ref.watch(offlineGuardProvider);
    final isOffline = guard.isOffline;
    final canMutate = guard.canMutate;
    final primaryFirstArabic =
        DawrLanguage.fromTag(messages.localeName) == DawrLanguage.arabic;

    return PopScope(
      canPop: !_saving && !_checkingMembership,
      child: Scaffold(
        key: const Key('create_organization_screen'),
        appBar: AppBar(
          leading: BackButton(
            key: const Key('create_org_back'),
            onPressed: (_saving || _checkingMembership) ? null : widget.onBack,
          ),
          title: Text(messages.createOrgTitle),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
            child: _alreadyMember
                ? _AlreadyMemberView(
                    isOffline: isOffline,
                    checking: _checkingMembership,
                    statusBanner: _statusBanner,
                    statusIsAlert: _statusIsAlert,
                    onReturn: () => _returnToWorkspace(messages),
                  )
                : Column(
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
                          key: const Key('create_org_offline_note'),
                          icon: Icons.cloud_off_outlined,
                          text: messages.createOrgOfflineNote,
                        ),
                      if (primaryFirstArabic) ...[
                        _buildNameField(
                          keyName: 'create_org_name_ar',
                          field: OrganizationField.nameAr,
                          controller: _nameArController,
                          focusNode: _nameArFocus,
                          label: messages.createOrgNameArLabel,
                          textDirection: TextDirection.rtl,
                          messages: messages,
                          format: format,
                        ),
                        _buildNameField(
                          keyName: 'create_org_name_en',
                          field: OrganizationField.nameEn,
                          controller: _nameEnController,
                          focusNode: _nameEnFocus,
                          label: messages.createOrgNameEnLabel,
                          textDirection: TextDirection.ltr,
                          messages: messages,
                          format: format,
                        ),
                      ] else ...[
                        _buildNameField(
                          keyName: 'create_org_name_en',
                          field: OrganizationField.nameEn,
                          controller: _nameEnController,
                          focusNode: _nameEnFocus,
                          label: messages.createOrgNameEnLabel,
                          textDirection: TextDirection.ltr,
                          messages: messages,
                          format: format,
                        ),
                        _buildNameField(
                          keyName: 'create_org_name_ar',
                          field: OrganizationField.nameAr,
                          controller: _nameArController,
                          focusNode: _nameArFocus,
                          label: messages.createOrgNameArLabel,
                          textDirection: TextDirection.rtl,
                          messages: messages,
                          format: format,
                        ),
                      ],
                      _CategoryField(
                        key: const Key('create_org_category'),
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
                        enabled: !_saving,
                        onTap: () => _pickCategory(messages),
                      ),
                      if (_unconfirmed)
                        InlineStatus(
                          key: const Key('create_org_unconfirmed_status'),
                          text: messages.createOrgUnconfirmedStatus,
                          isAlert: true,
                          isAnnounced: !isOffline,
                        )
                      else if (_statusBanner != null)
                        InlineStatus(
                          key: const Key('create_org_status_banner'),
                          text: _statusBanner!,
                          isAlert: _statusIsAlert,
                          isAnnounced: !isOffline,
                        ),
                      const SizedBox(height: PaperPassMetrics.xs),
                      DawrPrimaryButton(
                        key: const Key('create_org_submit'),
                        label: _saving
                            ? messages.createOrgCreatingStatus
                            : _unconfirmed
                            ? messages.createOrgTryAgainAction
                            : messages.createOrgSubmitAction,
                        onPressed: (!_saving && canMutate && !isOffline)
                            ? () => _submit(messages)
                            : null,
                      ),
                    ],
                  ),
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
    return _CountedNameField(
      key: Key(keyName),
      controller: controller,
      focusNode: focusNode,
      label: label,
      countText: countText,
      error: _errorTextFor(field, messages),
      enabled: !_saving,
      textDirection: textDirection,
      onChanged: (_) => _onFieldChanged(field),
    );
  }
}

class _CountedNameField extends StatelessWidget {
  const _CountedNameField({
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

class _CategoryField extends StatelessWidget {
  const _CategoryField({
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
    final borderWidth = (error != null && focused) || focused ? 2.0 : 1.0;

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
                          vertical: PaperPassMetrics.sm + 4,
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

class _CategoryPickerSheet extends StatefulWidget {
  const _CategoryPickerSheet({required this.initial});

  final OrganizationCategory? initial;

  @override
  State<_CategoryPickerSheet> createState() => _CategoryPickerSheetState();
}

class _CategoryPickerSheetState extends State<_CategoryPickerSheet> {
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

class _AlreadyMemberView extends StatelessWidget {
  const _AlreadyMemberView({
    required this.isOffline,
    required this.checking,
    required this.statusBanner,
    required this.statusIsAlert,
    required this.onReturn,
  });

  final bool isOffline;
  final bool checking;
  final String? statusBanner;
  final bool statusIsAlert;
  final VoidCallback onReturn;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      key: const Key('create_org_already_member'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        const SizedBox(height: PaperPassMetrics.md),
        Center(
          child: IconBadge(
            Icons.domain_disabled_outlined,
            fill: scheme.surfaceContainer,
            foreground: scheme.onSurface,
          ),
        ),
        Semantics(
          header: true,
          liveRegion: !isOffline && statusBanner == null && !checking,
          child: Text(
            messages.createOrgAlreadyMemberTitle,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall,
          ),
        ),
        Text(
          messages.createOrgAlreadyMemberBody,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        if (isOffline)
          InfoNote(
            icon: Icons.cloud_off_outlined,
            text: messages.createOrgOfflineNote,
          ),
        if (statusBanner != null)
          InlineStatus(
            key: const Key('create_org_member_status'),
            text: statusBanner!,
            isAlert: statusIsAlert,
            isAnnounced: !isOffline,
          )
        else if (checking)
          InlineStatus(
            key: const Key('create_org_member_checking'),
            text: messages.createOrgCheckingMembership,
            isAlert: false,
            isAnnounced: !isOffline,
          ),
        DawrPrimaryButton(
          key: const Key('create_org_return_workspace'),
          label: checking
              ? messages.createOrgCheckingMembership
              : messages.createOrgReturnToWorkspace,
          onPressed: (!isOffline && !checking) ? onReturn : null,
        ),
      ],
    );
  }
}
