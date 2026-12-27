import 'dart:ui' show SemanticsRole;

import 'package:dawr/core/core.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/presentation/request_id_provider.dart';
import 'package:dawr/features/organization/domain/staff_invite_validation.dart';
import 'package:dawr/features/organization/presentation/organization_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Admin detail screen for creating a single-use Staff invite (R-04, TR-08,
/// API-07, SC-01).
///
/// The result view always shows the invite code first, then assigned Queues,
/// expiry date, and the email outcome, with Copy and Share through
/// [fileExportAdapterProvider]. After an unconfirmed result, "Try again"
/// reuses the same `requestId` so only one Staff place is consumed.
class InviteStaffScreen extends ConsumerStatefulWidget {
  const InviteStaffScreen({
    required this.orgId,
    required this.onBack,
    required this.onCreateQueue,
    required this.onDone,
    super.key,
  });

  final String orgId;
  final VoidCallback onBack;
  final VoidCallback onCreateQueue;
  final VoidCallback onDone;

  @override
  ConsumerState<InviteStaffScreen> createState() => _InviteStaffScreenState();
}

class _InviteStaffScreenState extends ConsumerState<InviteStaffScreen> {
  final _emailController = TextEditingController();
  final _emailFocus = FocusNode();
  final Set<String> _selectedQueueIds = {};

  bool _sendByEmail = false;
  Map<StaffInviteField, StaffInviteFieldError> _fieldErrors = const {};
  Map<StaffInviteField, String> _serverFieldErrors = const {};
  bool _submitting = false;
  bool _unconfirmed = false;
  String? _pendingRequestId;
  ValidatedStaffInvite? _pendingPayload;
  Map<String, String> _pendingQueueNames = const {};
  String? _statusText;
  bool _statusIsAlert = false;

  // Result state.
  CreateStaffInviteResult? _result;
  String? _resultVenueName;
  String? _resultQueueNames;
  bool _sharing = false;
  String? _shareStatusText;
  bool _shareStatusIsAlert = false;

  @override
  void didUpdateWidget(InviteStaffScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orgId != widget.orgId) {
      _emailController.clear();
      _selectedQueueIds.clear();
      _sendByEmail = false;
      _fieldErrors = const {};
      _serverFieldErrors = const {};
      _submitting = false;
      _unconfirmed = false;
      _pendingRequestId = null;
      _pendingPayload = null;
      _pendingQueueNames = const {};
      _statusText = null;
      _statusIsAlert = false;
      _result = null;
      _resultVenueName = null;
      _resultQueueNames = null;
      _sharing = false;
      _shareStatusText = null;
      _shareStatusIsAlert = false;
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _emailFocus.dispose();
    super.dispose();
  }

  void _resetRequest({StaffInviteField? clearField}) {
    _pendingRequestId = null;
    _pendingPayload = null;
    _pendingQueueNames = const {};
    _unconfirmed = false;
    _statusText = null;
    _statusIsAlert = false;
    if (clearField != null) {
      if (_fieldErrors.containsKey(clearField)) {
        _fieldErrors = Map.of(_fieldErrors)..remove(clearField);
      }
      if (_serverFieldErrors.containsKey(clearField)) {
        _serverFieldErrors = Map.of(_serverFieldErrors)..remove(clearField);
      }
    }
  }

  void _toggleQueue(String queueId) {
    if (_submitting) return;
    setState(() {
      if (!_selectedQueueIds.remove(queueId)) {
        _selectedQueueIds.add(queueId);
      }
      _resetRequest(clearField: StaffInviteField.assignedQueueIds);
    });
  }

  void _setSendByEmail(bool value) {
    if (_submitting || _sendByEmail == value) return;
    setState(() {
      _sendByEmail = value;
      _resetRequest(clearField: StaffInviteField.email);
    });
  }

  void _onEmailChanged(String _) {
    setState(() {
      _resetRequest(clearField: StaffInviteField.email);
    });
  }

  String? _errorTextFor(StaffInviteField field, AppLocalizations messages) {
    final server = _serverFieldErrors[field];
    if (server != null) return server;
    final error = _fieldErrors[field];
    if (error == null) return null;
    return switch (error) {
      NoQueuesSelectedError() => messages.inviteStaffErrorNoQueues,
      TooManyQueuesSelectedError() => messages.inviteStaffErrorTooManyQueues,
      InvalidEmailError() => messages.inviteStaffErrorInvalidEmail,
      EmailControlCharsError() => messages.inviteStaffErrorEmailControlChars,
      EmailTooLongError() => messages.inviteStaffErrorEmailTooLong,
    };
  }

  String _serverFieldErrorMessage(
    AppLocalizations messages,
    StaffInviteField field,
  ) {
    switch (field) {
      case StaffInviteField.assignedQueueIds:
        if (_selectedQueueIds.isEmpty) {
          return messages.inviteStaffErrorNoQueues;
        }
        if (_selectedQueueIds.length > StaffRuleLimits.maxQueuesPerStaff) {
          return messages.inviteStaffErrorTooManyQueues;
        }
        return messages.inviteStaffErrorQueueUnavailable;
      case StaffInviteField.email:
        final raw = _emailController.text;
        final trimmed = raw.trim();
        if (RegExp(r'[\u0000-\u001f\u007f]').hasMatch(raw)) {
          return messages.inviteStaffErrorEmailControlChars;
        }
        if (trimmed.length > StaffRuleLimits.maxEmailLength) {
          return messages.inviteStaffErrorEmailTooLong;
        }
        return messages.inviteStaffErrorInvalidEmail;
    }
  }

  Future<void> _submit({
    required Organization organization,
    required List<QueueConfig> activeQueues,
    required AppLocalizations messages,
  }) async {
    if (_submitting || !ref.read(offlineGuardProvider).canMutate) return;

    // On a manual retry after an unconfirmed reply, replay the exact saved
    // payload and requestId even if a Queue was archived or the team filled
    // meanwhile, so the server returns the original invite safely.
    final ValidatedStaffInvite values;
    final String requestId;
    if (_unconfirmed && _pendingRequestId != null && _pendingPayload != null) {
      values = _pendingPayload!;
      requestId = _pendingRequestId!;
    } else {
      final availableQueueIds = [for (final q in activeQueues) q.queueId];
      final validation = validateStaffInviteDraft(
        StaffInviteDraft(
          assignedQueueIds: _selectedQueueIds,
          sendByEmail: _sendByEmail,
          email: _emailController.text,
        ),
        availableQueueIds: availableQueueIds,
      );
      if (!validation.isValid) {
        setState(() {
          _pendingRequestId = null;
          _pendingPayload = null;
          _pendingQueueNames = const {};
          _unconfirmed = false;
          _statusText = null;
          _statusIsAlert = false;
          _serverFieldErrors = const {};
          _fieldErrors = validation.errors;
        });
        if (validation.errors.containsKey(StaffInviteField.email)) {
          _emailFocus.requestFocus();
        }
        return;
      }
      values = validation.values!;
      _pendingPayload = values;
      _pendingQueueNames = {
        for (final queue in activeQueues)
          if (values.assignedQueueIds.contains(queue.queueId))
            queue.queueId: BilingualName(
              arabic: queue.nameAr,
              english: queue.nameEn,
            ).resolveLocalized(messages),
      };
      requestId = _pendingRequestId ??= ref
          .read(requestIdGeneratorProvider)
          .next();
    }

    final repo = ref.read(organizationRepositoryProvider);
    if (repo == null) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _submitting = true;
      _statusText = null;
      _statusIsAlert = false;
      _fieldErrors = const {};
      _serverFieldErrors = const {};
    });

    try {
      final result = await repo.createStaffInvite(
        requestId: requestId,
        orgId: widget.orgId,
        assignedQueueIds: values.assignedQueueIds,
        email: values.email,
      );
      if (!mounted) return;
      final resolvedNames = <String>[
        for (final id in result.invite.assignedQueueIds)
          if (activeQueues
                  .where((q) => q.queueId == id && !q.archived)
                  .firstOrNull
              case final queue?)
            BilingualName(
              arabic: queue.nameAr,
              english: queue.nameEn,
            ).resolveLocalized(messages)
          else
            ?_pendingQueueNames[id],
      ].join(messages.localeName == 'ar' ? '، ' : ', ');
      setState(() {
        _submitting = false;
        _unconfirmed = false;
        _result = result;
        _resultVenueName = BilingualName(
          arabic: organization.nameAr,
          english: organization.nameEn,
        ).resolveLocalized(messages);
        _resultQueueNames = resolvedNames;
        _shareStatusText = null;
        _shareStatusIsAlert = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      final isReplay =
          _unconfirmed && _pendingRequestId != null && _pendingPayload != null;
      final keepsPending =
          isUnconfirmed(error) ||
          (error is ApiFailure &&
              (error.errorCode == 'conflict_retry' ||
                  (isReplay && error.errorCode == 'unauthenticated')));
      if (keepsPending) {
        setState(() {
          _submitting = false;
          _unconfirmed = true;
          _statusText = null;
          _statusIsAlert = false;
        });
        return;
      }
      if (error is ApiFailure && error.errorCode == 'invalid_input') {
        if (error.params['field'] case final String rawField) {
          final field = staffInviteFieldFromWireName(rawField);
          if (field != null) {
            setState(() {
              _submitting = false;
              _unconfirmed = false;
              _pendingRequestId = null;
              _pendingPayload = null;
              _pendingQueueNames = const {};
              _serverFieldErrors = {
                field: _serverFieldErrorMessage(messages, field),
              };
            });
            if (field == StaffInviteField.email) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _emailFocus.requestFocus();
              });
            }
            return;
          }
        }
      }
      setState(() {
        _submitting = false;
        _unconfirmed = false;
        _pendingRequestId = null;
        _pendingPayload = null;
        _pendingQueueNames = const {};
        _statusText = failureCopy(messages, error);
        _statusIsAlert = true;
      });
    }
  }

  Future<void> _copyCode(String code, AppLocalizations messages) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    setState(() {
      _shareStatusText = messages.inviteStaffCopiedStatus;
      _shareStatusIsAlert = false;
    });
  }

  Future<void> _shareInvite({
    required StaffInvite invite,
    required String venueName,
    required String queueNames,
    required AppLocalizations messages,
  }) async {
    if (_sharing) return;
    final format = PaperPassFormat(messages.localeName);
    final expiryDate = format.monthDayYear(
      CairoTime.toWallClock(invite.expiresAt),
    );
    // Keep outgoing share text plain (no U+2066/U+2069 bidi isolate marks) so
    // copying the code from the message always passes Join with invite.
    final message = queueNames.isEmpty
        ? messages.inviteStaffShareMessageNoQueues(
            venueName,
            invite.inviteCode,
            expiryDate,
          )
        : messages.inviteStaffShareMessage(
            venueName,
            queueNames,
            invite.inviteCode,
            expiryDate,
          );
    setState(() {
      _sharing = true;
      _shareStatusText = null;
      _shareStatusIsAlert = false;
    });
    final outcome = await ref
        .read(fileExportAdapterProvider)
        .share(subject: messages.inviteStaffShareSubject, text: message);
    if (!mounted) return;
    setState(() {
      _sharing = false;
      switch (outcome) {
        case ShareOutcome.shared:
          _shareStatusText = messages.inviteStaffSharedStatus;
          _shareStatusIsAlert = false;
        case ShareOutcome.dismissed:
          _shareStatusText = messages.inviteStaffShareDismissedStatus;
          _shareStatusIsAlert = false;
        case ShareOutcome.unknown:
          // Never claim success or failure when the platform cannot report it.
          _shareStatusText = null;
          _shareStatusIsAlert = false;
        case ShareOutcome.failed:
          _shareStatusText = messages.inviteStaffShareFailedStatus;
          _shareStatusIsAlert = true;
      }
    });
  }

  void _refresh() {
    ref.invalidate(organizationAndQueuesProvider(widget.orgId));
    ref.invalidate(organizationTeamProvider(widget.orgId));
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final guard = ref.watch(offlineGuardProvider);
    final orgAsync = ref.watch(organizationAndQueuesProvider(widget.orgId));
    final teamAsync = ref.watch(organizationTeamProvider(widget.orgId));

    final result = _result;
    final venueName =
        _resultVenueName ??
        switch (orgAsync) {
          AsyncData(:final value) => BilingualName(
            arabic: value.organization.nameAr,
            english: value.organization.nameEn,
          ).resolveLocalized(messages),
          _ => null,
        };

    return PopScope(
      canPop: !_submitting,
      child: Scaffold(
        key: const Key('invite_staff_screen'),
        body: SafeArea(
          child: SingleChildScrollView(
            key: const Key('invite_staff_body'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _InviteHeader(
                  title: result != null
                      ? messages.inviteStaffResultTitle
                      : messages.inviteStaffTitle,
                  venueName: venueName,
                  onBack: _submitting
                      ? null
                      : result != null
                      ? widget.onDone
                      : widget.onBack,
                ),
                Padding(
                  padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
                  child: result != null
                      ? _InviteResultView(
                          result: result,
                          venueName: _resultVenueName ?? venueName ?? '',
                          queueNames: _resultQueueNames ?? '',
                          sharing: _sharing,
                          shareStatusText: _shareStatusText,
                          shareStatusIsAlert: _shareStatusIsAlert,
                          onCopy: () =>
                              _copyCode(result.invite.inviteCode, messages),
                          onShare: () => _shareInvite(
                            invite: result.invite,
                            venueName: _resultVenueName ?? venueName ?? '',
                            queueNames: _resultQueueNames ?? '',
                            messages: messages,
                          ),
                          onDone: widget.onDone,
                        )
                      : _buildFormOrGate(
                          context: context,
                          messages: messages,
                          guard: guard,
                          orgAsync: orgAsync,
                          teamAsync: teamAsync,
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFormOrGate({
    required BuildContext context,
    required AppLocalizations messages,
    required OfflineState guard,
    required AsyncValue<OrganizationAndQueues> orgAsync,
    required AsyncValue<OrganizationTeam> teamAsync,
  }) {
    if (orgAsync.hasError) {
      return TicketRetry(
        key: const Key('invite_staff_error'),
        message: failureCopy(messages, orgAsync.error!),
        retry: _refresh,
      );
    }
    if (teamAsync.hasError) {
      return TicketRetry(
        key: const Key('invite_staff_error'),
        message: failureCopy(messages, teamAsync.error!),
        retry: _refresh,
      );
    }
    final orgData = orgAsync.value;
    final team = teamAsync.value;
    if (orgData == null || team == null) {
      return TicketSkeleton(label: messages.inviteStaffLoading);
    }

    final activeQueues = orgData.queues.where((q) => !q.archived).toList();
    if (activeQueues.isEmpty && !_unconfirmed && !_submitting) {
      return DecoratedBox(
        key: const Key('invite_no_queue_state'),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(PaperPassMetrics.lg),
          child: TicketMessageState(
            icon: Icons.queue_outlined,
            title: messages.inviteStaffNoQueueTitle,
            body: messages.inviteStaffNoQueueBody,
            announce: false,
            actions: [
              DawrPrimaryButton(
                key: const Key('invite_no_queue_create'),
                label: messages.inviteStaffCreateQueueAction,
                onPressed: guard.canMutate ? widget.onCreateQueue : null,
              ),
            ],
          ),
        ),
      );
    }

    final used = usedStaffPlaces(
      staffCount: team.staffMembers.length,
      pendingInviteCount: team.pendingInvites.length,
    );
    if (used >= StaffRuleLimits.maxStaff && !_unconfirmed && !_submitting) {
      return DecoratedBox(
        key: const Key('invite_limit_state'),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(PaperPassMetrics.lg),
          child: TicketMessageState(
            icon: Icons.group_off_outlined,
            title: messages.inviteStaffLimitTitle,
            body: messages.inviteStaffLimitBody,
            announce: false,
            actions: [
              DawrPrimaryButton(
                key: const Key('invite_limit_back_to_team'),
                label: messages.inviteStaffBackToTeamAction,
                onPressed: widget.onBack,
              ),
            ],
          ),
        ),
      );
    }

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final queueError = _errorTextFor(
      StaffInviteField.assignedQueueIds,
      messages,
    );
    final emailError = _errorTextFor(StaffInviteField.email, messages);

    return Column(
      key: const Key('invite_staff_form'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        if (guard.isOffline)
          InfoNote(
            key: const Key('invite_staff_offline_note'),
            icon: Icons.cloud_off_outlined,
            text: messages.inviteStaffOfflineNote,
            warning: true,
          ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: PaperPassMetrics.sm,
          children: [
            Semantics(
              header: true,
              child: Text(
                messages.inviteStaffQueuesHeading,
                style: theme.textTheme.titleMedium,
              ),
            ),
            Text(
              messages.inviteStaffQueuesHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            for (final queue in activeQueues)
              _QueueCheckboxTile(
                key: ValueKey('invite_queue_${queue.queueId}'),
                queue: queue,
                selected: _selectedQueueIds.contains(queue.queueId),
                enabled: !_submitting,
                onChanged: () => _toggleQueue(queue.queueId),
              ),
            if (queueError != null)
              Semantics(
                role: SemanticsRole.alert,
                container: true,
                explicitChildNodes: true,
                child: Semantics(
                  // When email also has an error, focus moves to the email
                  // field and only that field announces its error.
                  liveRegion: emailError == null,
                  child: Text(
                    queueError,
                    key: const Key('invite_queue_error'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.error,
                    ),
                  ),
                ),
              ),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: PaperPassMetrics.sm,
          children: [
            Semantics(
              header: true,
              child: Text(
                messages.inviteStaffDeliveryHeading,
                style: theme.textTheme.titleMedium,
              ),
            ),
            RadioGroup<bool>(
              groupValue: _sendByEmail,
              onChanged: (value) {
                if (value != null) _setSendByEmail(value);
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: PaperPassMetrics.sm,
                children: [
                  DawrRadioTile<bool>(
                    key: const Key('invite_delivery_code_only'),
                    value: false,
                    chosen: !_sendByEmail,
                    label: messages.inviteStaffDeliveryCodeOnly,
                    body: messages.inviteStaffDeliveryCodeOnlyHint,
                    enabled: !_submitting,
                  ),
                  DawrRadioTile<bool>(
                    key: const Key('invite_delivery_email'),
                    value: true,
                    chosen: _sendByEmail,
                    label: messages.inviteStaffDeliveryEmail,
                    body: messages.inviteStaffDeliveryEmailHint,
                    enabled: !_submitting,
                  ),
                ],
              ),
            ),
            if (_sendByEmail) ...[
              const SizedBox(height: PaperPassMetrics.xs),
              DawrTextField(
                key: const Key('invite_email_field'),
                controller: _emailController,
                focusNode: _emailFocus,
                label: messages.inviteStaffEmailLabel,
                hint: messages.inviteStaffEmailHint,
                error: emailError,
                enabled: !_submitting,
                keyboardType: TextInputType.emailAddress,
                textDirection: TextDirection.ltr,
                textInputAction: TextInputAction.done,
                onChanged: _onEmailChanged,
              ),
            ],
          ],
        ),
        if (_unconfirmed)
          InlineStatus(
            key: const Key('invite_staff_unconfirmed_status'),
            text: messages.inviteStaffUnconfirmedStatus,
            isAlert: true,
            isAnnounced: !guard.isOffline,
          )
        else if (_statusText != null)
          InlineStatus(
            key: const Key('invite_staff_status'),
            text: _statusText!,
            isAlert: _statusIsAlert,
            isAnnounced: !guard.isOffline,
          ),
        const SizedBox(height: PaperPassMetrics.xs),
        DawrPrimaryButton(
          key: const Key('invite_staff_submit'),
          label: _submitting
              ? messages.inviteStaffCreatingStatus
              : _unconfirmed
              ? messages.inviteStaffTryAgainAction
              : messages.inviteStaffSubmitAction,
          onPressed: (!_submitting && guard.canMutate)
              ? () => _submit(
                  organization: orgData.organization,
                  activeQueues: activeQueues,
                  messages: messages,
                )
              : null,
        ),
      ],
    );
  }
}

class _InviteHeader extends StatelessWidget {
  const _InviteHeader({
    required this.title,
    required this.venueName,
    required this.onBack,
  });

  final String title;
  final String? venueName;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: PaperPassMetrics.xs,
        vertical: PaperPassMetrics.xs,
      ),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          BackButton(key: const Key('invite_staff_back'), onPressed: onBack),
          DawrLogo(size: 32, semanticLabel: messages.logoLabel),
          const SizedBox(width: PaperPassMetrics.sm),
          Expanded(
            child: Padding(
              padding: const EdgeInsetsDirectional.only(
                end: PaperPassMetrics.pageMargin,
                top: PaperPassMetrics.xs,
                bottom: PaperPassMetrics.xs,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    header: true,
                    child: Text(title, style: theme.textTheme.titleMedium),
                  ),
                  if (venueName != null)
                    Text(
                      venueName!,
                      key: const Key('invite_staff_context'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _QueueCheckboxTile extends StatefulWidget {
  const _QueueCheckboxTile({
    required this.queue,
    required this.selected,
    required this.enabled,
    required this.onChanged,
    super.key,
  });

  final QueueConfig queue;
  final bool selected;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  State<_QueueCheckboxTile> createState() => _QueueCheckboxTileState();
}

class _QueueCheckboxTileState extends State<_QueueCheckboxTile> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = BilingualName(
      arabic: widget.queue.nameAr,
      english: widget.queue.nameEn,
    ).resolveLocalized(messages);

    final tile = Material(
      color: widget.selected ? scheme.surfaceContainer : scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
        side: BorderSide(
          color: widget.selected ? scheme.primary : scheme.outline,
          width: widget.selected ? 2 : 1,
        ),
      ),
      child: CheckboxListTile(
        value: widget.selected,
        onChanged: widget.enabled ? (_) => widget.onChanged() : null,
        onFocusChange: (focused) => setState(() => _focused = focused),
        controlAffinity: ListTileControlAffinity.leading,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: PaperPassMetrics.sm,
          vertical: PaperPassMetrics.xs,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
        ),
        title: Text(name, style: theme.textTheme.labelLarge),
        secondary: Directionality(
          textDirection: TextDirection.ltr,
          child: Text(
            widget.queue.prefix,
            style: PaperPassTypography.identifier.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
    return PaperPassTheme.focusRing(scheme.surface, tile, focused: _focused);
  }
}

class _InviteResultView extends StatelessWidget {
  const _InviteResultView({
    required this.result,
    required this.venueName,
    required this.queueNames,
    required this.sharing,
    required this.shareStatusText,
    required this.shareStatusIsAlert,
    required this.onCopy,
    required this.onShare,
    required this.onDone,
  });

  final CreateStaffInviteResult result;
  final String venueName;
  final String queueNames;
  final bool sharing;
  final String? shareStatusText;
  final bool shareStatusIsAlert;
  final VoidCallback onCopy;
  final VoidCallback onShare;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.extension<PaperPassColors>()!;
    final format = PaperPassFormat(messages.localeName);
    final invite = result.invite;
    final letters = inviteCodeCharacters(invite.inviteCode);
    final hasEmail = invite.email != null;
    final emailFailed = hasEmail && !result.emailSent;

    final outcomeMessage = !hasEmail
        ? messages.inviteStaffResultCodeReady
        : result.emailSent
        ? messages.inviteStaffResultEmailSent
        : messages.inviteStaffResultEmailFailed;

    return Column(
      key: const Key('invite_result_view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        // The invite code ALWAYS comes first, before any message about email.
        DecoratedBox(
          key: const Key('invite_result_code_card'),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.all(PaperPassMetrics.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              spacing: PaperPassMetrics.sm,
              children: [
                Text(
                  messages.inviteStaffResultCodeLabel,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Semantics(
                  key: const Key('invite_result_code_semantics'),
                  label: messages.inviteStaffResultCodeSemantics(
                    letters.join(messages.localeName == 'ar' ? '، ' : ', '),
                  ),
                  excludeSemantics: true,
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      invite.inviteCode,
                      key: const Key('invite_result_code_value'),
                      textAlign: TextAlign.center,
                      style: PaperPassTypography.identifier.copyWith(
                        fontSize: 32,
                        height: 36 / 32,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.5,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ),
                const Divider(),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: PaperPassMetrics.xs,
                    children: [
                      Text(
                        messages.inviteStaffResultQueuesValue(
                          queueNames.isEmpty
                              ? messages.teamNoAssignedQueues
                              : queueNames,
                        ),
                        key: const Key('invite_result_queues'),
                        style: theme.textTheme.bodyMedium,
                      ),
                      Text(
                        messages.inviteStaffResultExpiresLabel(
                          format.monthDayYear(
                            CairoTime.toWallClock(invite.expiresAt),
                          ),
                        ),
                        key: const Key('invite_result_expiry'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        // Email outcome appears after the code card. Keep liveRegion scope
        // identical for all three outcomes (announces outcomeMessage once).
        if (emailFailed)
          Column(
            key: const Key('invite_result_outcome'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: PaperPassMetrics.xs,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.warning,
                  borderRadius: BorderRadius.circular(
                    PaperPassMetrics.largeRadius,
                  ),
                  border: Border.all(
                    color: colors.onWarning.withValues(alpha: 0.3),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(PaperPassMetrics.md),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: PaperPassMetrics.sm,
                    children: [
                      Icon(Icons.mail_outline_rounded, color: colors.onWarning),
                      Expanded(
                        child: Semantics(
                          role: SemanticsRole.status,
                          container: true,
                          explicitChildNodes: true,
                          child: Semantics(
                            liveRegion: shareStatusText == null,
                            child: Text(
                              outcomeMessage,
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: colors.onWarning,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: PaperPassMetrics.md,
                ),
                child: Text(
                  format.identifier(invite.email!),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          )
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: PaperPassMetrics.xs,
            children: [
              InlineStatus(
                key: const Key('invite_result_outcome'),
                text: outcomeMessage,
                isAlert: false,
                isAnnounced: shareStatusText == null,
              ),
              if (hasEmail)
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: PaperPassMetrics.md,
                  ),
                  child: Text(
                    format.identifier(invite.email!),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
        if (shareStatusText != null)
          InlineStatus(
            key: const Key('invite_result_share_status'),
            text: shareStatusText!,
            isAlert: shareStatusIsAlert,
          ),
        DawrPrimaryButton(
          key: const Key('invite_result_copy'),
          label: messages.inviteStaffCopyCodeAction,
          onPressed: onCopy,
        ),
        DawrSecondaryButton(
          key: const Key('invite_result_share'),
          label: messages.inviteStaffShareAction,
          onPressed: sharing ? null : onShare,
        ),
        InfoNote(
          icon: Icons.lock_outline_rounded,
          text: messages.inviteStaffResultPrivacyNote,
        ),
        DawrSecondaryButton(
          key: const Key('invite_result_done'),
          label: messages.inviteStaffDoneAction,
          onPressed: onDone,
        ),
      ],
    );
  }
}
