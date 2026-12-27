import 'dart:ui' show SemanticsRole;

import 'package:dawr/core/core.dart';
import 'package:dawr/core/domain/dawr_language.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/presentation/request_id_provider.dart';
import 'package:dawr/features/organization/domain/queue_validation.dart';
import 'package:dawr/features/organization/presentation/organization_providers.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum _EditorStep { form, review }

/// Matches `serverReadWait` so an unanswered rules check never leaves the
/// review screen stuck.
const _rulesCheckTimeout = Duration(seconds: 3);

/// Admin screen for creating a new Queue (`queueId == null`) or editing an
/// existing Queue's rules (`queueId != null`).
///
/// Both paths end in a review step: creation states that the Queue starts
/// Closed; editing lists only changed fields and adds the live-impact note
/// when the Queue is not Closed. Unconfirmed creations retry with the same
/// `requestId`; unconfirmed edits offer a live rules check first.
class QueueEditorScreen extends ConsumerStatefulWidget {
  const QueueEditorScreen({
    required this.orgId,
    this.queueId,
    required this.onBack,
    required this.onSaved,
    this.onFirstQueueCreated,
    this.onOpenArchive,
    required this.onLimitRace,
    required this.unavailableFallback,
    this.countedTicketsBuilder,
    super.key,
  });

  final String orgId;
  final String? queueId;
  final VoidCallback onBack;
  final VoidCallback onSaved;

  /// Called instead of [onSaved] when creating the Organization's first active
  /// Queue so the Admin lands directly on its QR and join code screen (R-06).
  final void Function(String queueId)? onFirstQueueCreated;

  /// Opens the archive confirmation screen for the Queue being edited.
  final void Function(String queueId)? onOpenArchive;
  final VoidCallback onLimitRace;
  final Widget unavailableFallback;

  /// Supplies the live API-24 `countedSessionTickets` count for edit mode
  /// without introducing an `organization -> queue_ops` dependency (AD-11).
  final Widget Function(
    BuildContext context,
    String queueId,
    Widget Function(BuildContext context, int? countedSessionTickets) builder,
  )?
  countedTicketsBuilder;

  bool get isCreate => queueId == null;

  @override
  ConsumerState<QueueEditorScreen> createState() => _QueueEditorScreenState();
}

class _QueueEditorScreenState extends ConsumerState<QueueEditorScreen> {
  final _nameEnController = TextEditingController();
  final _nameArController = TextEditingController();
  final _prefixController = TextEditingController();
  final _serviceController = TextEditingController();
  final _alertController = TextEditingController();
  final _graceController = TextEditingController();
  final _capacityController = TextEditingController();

  final _focusNodes = {
    for (final field in QueueField.values) field: FocusNode(),
  };

  bool _initialized = false;
  bool _capacityUnlimited = true;
  bool _unlimitedFocused = false;
  _EditorStep _step = _EditorStep.form;
  bool _saving = false;
  bool _checkingSaved = false;
  bool _unconfirmed = false;
  String? _statusBanner;
  bool _statusIsAlert = false;
  String? _pendingRequestId;
  bool? _creatingFirstQueue;
  Map<QueueField, String> _fieldErrors = const {};
  ValidatedQueueRules? _reviewRules;
  QueueEditChanges? _reviewChanges;
  QueueConfig? _editBaseline;

  @override
  void didUpdateWidget(QueueEditorScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orgId != widget.orgId ||
        oldWidget.queueId != widget.queueId) {
      _initialized = false;
      _step = _EditorStep.form;
      _saving = false;
      _checkingSaved = false;
      _unconfirmed = false;
      _pendingRequestId = null;
      _creatingFirstQueue = null;
      _fieldErrors = const {};
      _statusBanner = null;
      _statusIsAlert = false;
      _reviewRules = null;
      _reviewChanges = null;
      _editBaseline = null;
    }
  }

  @override
  void dispose() {
    _nameEnController.dispose();
    _nameArController.dispose();
    _prefixController.dispose();
    _serviceController.dispose();
    _alertController.dispose();
    _graceController.dispose();
    _capacityController.dispose();
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _initializeFromData(OrganizationAndQueues data) {
    if (_initialized) return;
    _initialized = true;
    final activeQueues = data.queues.where((queue) => !queue.archived);
    if (widget.isCreate) {
      final draft = QueueDraft.forCreate(
        suggestedPrefix: suggestQueuePrefix(activeQueues),
      );
      _applyDraft(draft);
    } else {
      final target = data.queues
          .where((queue) => queue.queueId == widget.queueId && !queue.archived)
          .firstOrNull;
      if (target != null) {
        _editBaseline = target;
        _applyDraft(QueueDraft.fromQueue(target));
      }
    }
  }

  void _applyDraft(QueueDraft draft) {
    _nameEnController.text = draft.nameEn;
    _nameArController.text = draft.nameAr;
    _prefixController.text = draft.prefix;
    _serviceController.text = draft.defaultServiceMinutes;
    _alertController.text = draft.alertThreshold;
    _graceController.text = draft.graceTimerMinutes;
    _capacityController.text = draft.capacityCap;
    _capacityUnlimited = draft.capacityUnlimited;
  }

  QueueDraft _currentDraft() => QueueDraft(
    nameAr: _nameArController.text,
    nameEn: _nameEnController.text,
    prefix: _prefixController.text,
    defaultServiceMinutes: _serviceController.text,
    alertThreshold: _alertController.text,
    graceTimerMinutes: _graceController.text,
    capacityCap: _capacityController.text,
    capacityUnlimited: _capacityUnlimited,
  );

  void _onInputChanged(QueueField field) {
    setState(() {
      _pendingRequestId = null;
      _creatingFirstQueue = null;
      _unconfirmed = false;
      _statusBanner = null;
      if (_fieldErrors.isNotEmpty) {
        final next = Map.of(_fieldErrors)..remove(field);
        if (field == QueueField.nameAr || field == QueueField.nameEn) {
          final other = field == QueueField.nameAr
              ? QueueField.nameEn
              : QueueField.nameAr;
          if (next[other] == _bothNamesEmptyText) {
            next.remove(other);
          }
        }
        _fieldErrors = next;
      }
    });
  }

  String? _bothNamesEmptyText;

  String _serverFieldErrorMessage(
    AppLocalizations messages,
    QueueField field,
  ) => switch (field) {
    QueueField.nameAr || QueueField.nameEn => messages.queueErrorNameLength,
    QueueField.prefix => messages.queueErrorPrefixFormat,
    QueueField.defaultServiceMinutes => messages.queueErrorServiceRange,
    QueueField.alertThreshold => messages.queueErrorAlertRange,
    QueueField.graceTimerMinutes => messages.queueErrorGraceRange,
    QueueField.capacityCap => messages.queueErrorCapacityRange,
  };

  QueueField _primaryNameField(AppLocalizations messages) =>
      DawrLanguage.fromTag(messages.localeName) == DawrLanguage.arabic
      ? QueueField.nameAr
      : QueueField.nameEn;

  String _errorMessageFor(
    AppLocalizations messages,
    PaperPassFormat format,
    QueueFieldError error,
    String rawPrefix,
  ) => switch (error) {
    BothNamesEmptyError() => messages.queueErrorBothNamesEmpty,
    NameLengthError() => messages.queueErrorNameLength,
    NameControlCharsError() => messages.queueErrorNameControlChars,
    PrefixFormatError() => messages.queueErrorPrefixFormat,
    PrefixDuplicateError(:final conflictingQueue) =>
      messages.queueErrorPrefixDuplicate(
        format.identifier(normalizeQueuePrefix(rawPrefix)),
        BilingualName(
          arabic: conflictingQueue.nameAr,
          english: conflictingQueue.nameEn,
        ).resolveLocalized(messages),
      ),
    PrefixLockedError() => messages.queueErrorPrefixLocked,
    ServiceMinutesRangeError() => messages.queueErrorServiceRange,
    AlertThresholdRangeError() => messages.queueErrorAlertRange,
    GraceTimerMinutesRangeError() => messages.queueErrorGraceRange,
    CapacityCapRangeError() => messages.queueErrorCapacityRange,
  };

  void _leaveReview() {
    setState(() {
      _step = _EditorStep.form;
      _unconfirmed = false;
      _statusBanner = null;
    });
  }

  /// Syncs untouched form fields to [liveQueue] so concurrent edits made on
  /// another device are never reverted when this Admin saves. If the Queue
  /// leaves Closed while the Admin holds an unsaved prefix change, reverts the
  /// prefix with a single alert announcement so other edits can still be saved.
  void _syncLiveQueueUpdate(QueueConfig liveQueue, AppLocalizations messages) {
    final prev = _editBaseline;
    if (!_initialized || widget.isCreate || prev == null) return;

    final prevDraft = QueueDraft.fromQueue(prev);
    final liveDraft = QueueDraft.fromQueue(liveQueue);

    var prefixReverted = false;
    var capChanged = false;

    if (_nameEnController.text == prevDraft.nameEn &&
        _nameEnController.text != liveDraft.nameEn) {
      _nameEnController.text = liveDraft.nameEn;
    }
    if (_nameArController.text == prevDraft.nameAr &&
        _nameArController.text != liveDraft.nameAr) {
      _nameArController.text = liveDraft.nameAr;
    }
    if (_serviceController.text == prevDraft.defaultServiceMinutes &&
        _serviceController.text != liveDraft.defaultServiceMinutes) {
      _serviceController.text = liveDraft.defaultServiceMinutes;
    }
    if (_alertController.text == prevDraft.alertThreshold &&
        _alertController.text != liveDraft.alertThreshold) {
      _alertController.text = liveDraft.alertThreshold;
    }
    if (_graceController.text == prevDraft.graceTimerMinutes &&
        _graceController.text != liveDraft.graceTimerMinutes) {
      _graceController.text = liveDraft.graceTimerMinutes;
    }
    if (_capacityUnlimited == prevDraft.capacityUnlimited &&
        _capacityController.text == prevDraft.capacityCap &&
        (_capacityUnlimited != liveDraft.capacityUnlimited ||
            _capacityController.text != liveDraft.capacityCap)) {
      _capacityUnlimited = liveDraft.capacityUnlimited;
      _capacityController.text = liveDraft.capacityCap;
      capChanged = true;
    }

    final livePrefixNorm = normalizeQueuePrefix(liveQueue.prefix);
    final typedPrefixNorm = normalizeQueuePrefix(_prefixController.text);
    if (liveQueue.status != QueueStatus.closed &&
        typedPrefixNorm != livePrefixNorm) {
      _prefixController.text = liveQueue.prefix;
      prefixReverted = true;
    } else if (_prefixController.text == prevDraft.prefix &&
        _prefixController.text != liveDraft.prefix) {
      _prefixController.text = liveDraft.prefix;
    }

    _editBaseline = liveQueue;

    if (!mounted) return;
    if (prefixReverted) {
      // Remove focus from the now-locked prefix field so only the banner
      // announces once (avoiding a second live region from DawrTextField).
      _focusNodes[QueueField.prefix]?.unfocus();
      setState(() {
        _step = _EditorStep.form;
        _unconfirmed = false;
        _fieldErrors = {
          ..._fieldErrors,
          QueueField.prefix: messages.queueErrorPrefixLocked,
        };
        _statusBanner = messages.queuePrefixLockedNowNote;
        _statusIsAlert = true;
      });
      return;
    }

    if (capChanged || (_step == _EditorStep.review && _reviewChanges != null)) {
      setState(() {
        if (_step == _EditorStep.review &&
            _reviewChanges != null &&
            !_saving &&
            !_checkingSaved &&
            !_unconfirmed) {
          final merged = _reviewChanges!.applyOnto(liveQueue);
          _reviewRules = merged;
          _reviewChanges = QueueEditChanges.between(liveQueue, merged);
        }
      });
    }
  }

  void _openReview(
    AppLocalizations messages,
    PaperPassFormat format,
    List<QueueConfig> activeQueues,
    QueueConfig? liveQueue,
  ) {
    if (!ref.read(offlineGuardProvider).canMutate) return;
    final baseline = _editBaseline ?? liveQueue;
    if (liveQueue != null &&
        liveQueue.status != QueueStatus.closed &&
        normalizeQueuePrefix(_prefixController.text) !=
            normalizeQueuePrefix(liveQueue.prefix)) {
      _prefixController.text = liveQueue.prefix;
      setState(() {
        _fieldErrors = {
          ..._fieldErrors,
          QueueField.prefix: messages.queueErrorPrefixLocked,
        };
        _statusBanner = messages.queuePrefixLockedNowNote;
        _statusIsAlert = true;
      });
      return;
    }

    final draft = _currentDraft();
    final result = validateQueueDraft(
      draft,
      activeQueues: activeQueues,
      editing: liveQueue ?? baseline,
      primaryNameField: _primaryNameField(messages),
    );
    if (!result.isValid) {
      final localized = {
        for (final entry in result.errors.entries)
          entry.key: _errorMessageFor(
            messages,
            format,
            entry.value,
            draft.prefix,
          ),
      };
      setState(() {
        _fieldErrors = localized;
        _statusBanner = null;
      });
      final firstField = QueueField.values
          .where(localized.containsKey)
          .firstOrNull;
      if (firstField != null) {
        _focusNodes[firstField]?.requestFocus();
      }
      return;
    }

    final rules = result.values!;
    if (baseline != null && liveQueue != null) {
      final userChanges = QueueEditChanges.between(baseline, rules);
      if (userChanges.isEmpty) {
        setState(() {
          _statusBanner = messages.queueEditorNoChangesHint;
          _statusIsAlert = false;
        });
        return;
      }
      final mergedRules = userChanges.applyOnto(liveQueue);
      final changes = QueueEditChanges.between(liveQueue, mergedRules);
      if (changes.isEmpty) {
        setState(() {
          _statusBanner = messages.queueEditorNoChangesHint;
          _statusIsAlert = false;
        });
        return;
      }
      setState(() {
        _fieldErrors = const {};
        _statusBanner = null;
        _unconfirmed = false;
        _reviewRules = mergedRules;
        _reviewChanges = changes;
        _step = _EditorStep.review;
      });
      return;
    }

    setState(() {
      _fieldErrors = const {};
      _statusBanner = null;
      _unconfirmed = false;
      _reviewRules = rules;
      _reviewChanges = null;
      _step = _EditorStep.review;
    });
  }

  Future<void> _submitCreate(
    AppLocalizations messages,
    PaperPassFormat format,
    List<QueueConfig> activeQueues,
  ) async {
    if (_saving) return;
    if (!ref.read(offlineGuardProvider).canMutate) return;
    final repo = ref.read(organizationRepositoryProvider);
    final rules = _reviewRules;
    if (repo == null || rules == null) return;

    if (_pendingRequestId == null) {
      _pendingRequestId = ref.read(requestIdGeneratorProvider).next();
      _creatingFirstQueue = activeQueues.isEmpty;
    }
    final requestId = _pendingRequestId!;
    final wasFirstQueue = _creatingFirstQueue ?? activeQueues.isEmpty;
    setState(() {
      _saving = true;
      _statusBanner = null;
      _statusIsAlert = false;
    });

    try {
      final created = await repo.createQueue(
        requestId: requestId,
        orgId: widget.orgId,
        nameAr: rules.nameAr,
        nameEn: rules.nameEn,
        prefix: rules.prefix,
        defaultServiceMinutes: rules.defaultServiceMinutes,
        alertThreshold: rules.alertThreshold,
        graceTimerMinutes: rules.graceTimerMinutes,
        capacityCap: rules.capacityCap,
      );
      if (!mounted) return;
      if (wasFirstQueue && widget.onFirstQueueCreated != null) {
        ref.read(queueCodesCreatedNoticeProvider.notifier).set(created.queueId);
        widget.onFirstQueueCreated!(created.queueId);
        return;
      }
      final name = BilingualName(
        arabic: created.nameAr,
        english: created.nameEn,
      ).resolveLocalized(messages);
      ref
          .read(queueDirectoryNoticeProvider.notifier)
          .set(QueueDirectoryCreated(name));
      widget.onSaved();
    } on Object catch (error) {
      if (!mounted) return;
      if (isUnconfirmed(error)) {
        setState(() {
          _saving = false;
          _unconfirmed = true;
          _statusBanner = null;
        });
        return;
      }
      _handleCreateFailure(error, messages, format, activeQueues, rules.prefix);
    }
  }

  void _handleCreateFailure(
    Object error,
    AppLocalizations messages,
    PaperPassFormat format,
    List<QueueConfig> activeQueues,
    String prefix,
  ) {
    if (error is ApiFailure) {
      if (error.errorCode == 'queue_cap_reached') {
        ref
            .read(queueDirectoryNoticeProvider.notifier)
            .set(const QueueDirectoryLimitRace());
        ref.invalidate(organizationAndQueuesProvider(widget.orgId));
        setState(() => _saving = false);
        widget.onLimitRace();
        return;
      }
      if (error.errorCode == 'prefix_already_used') {
        final conflict = findPrefixConflict(activeQueues, prefix);
        final message = conflict != null
            ? messages.queueErrorPrefixDuplicate(
                format.identifier(prefix),
                BilingualName(
                  arabic: conflict.nameAr,
                  english: conflict.nameEn,
                ).resolveLocalized(messages),
              )
            : failureCopy(messages, error);
        _returnToFormWithFieldError(QueueField.prefix, message);
        return;
      }
      if (error.errorCode == 'invalid_input') {
        final field = queueFieldFromWireName(error.params['field'] as String?);
        if (field != null) {
          _returnToFormWithFieldError(
            field,
            _serverFieldErrorMessage(messages, field),
          );
          return;
        }
      }
    }
    setState(() {
      _saving = false;
      _pendingRequestId = null;
      _creatingFirstQueue = null;
      _statusBanner = failureCopy(messages, error);
      _statusIsAlert = true;
    });
  }

  Future<void> _submitEdit(
    AppLocalizations messages,
    PaperPassFormat format,
    List<QueueConfig> activeQueues,
    QueueConfig current,
  ) async {
    if (_saving) return;
    if (!ref.read(offlineGuardProvider).canMutate) return;
    final repo = ref.read(organizationRepositoryProvider);
    final changes = _reviewChanges;
    if (repo == null || changes == null) return;

    setState(() {
      _saving = true;
      _statusBanner = null;
      _statusIsAlert = false;
    });

    try {
      final updated = await repo.updateQueueConfig(
        orgId: widget.orgId,
        queueId: current.queueId,
        nameAr: changes.nameAr,
        nameEn: changes.nameEn,
        prefix: changes.prefix,
        defaultServiceMinutes: changes.defaultServiceMinutes,
        alertThreshold: changes.alertThreshold,
        graceTimerMinutes: changes.graceTimerMinutes,
        capacityCap: changes.capacityCap,
      );
      if (!mounted) return;
      final name = BilingualName(
        arabic: updated.nameAr,
        english: updated.nameEn,
      ).resolveLocalized(messages);
      ref
          .read(queueDirectoryNoticeProvider.notifier)
          .set(QueueDirectorySaved(name));
      widget.onSaved();
    } on Object catch (error) {
      if (!mounted) return;
      if (isUnconfirmed(error)) {
        setState(() {
          _saving = false;
          _unconfirmed = true;
          _statusBanner = null;
        });
        return;
      }
      _handleEditFailure(error, messages, format, activeQueues, current);
    }
  }

  void _handleEditFailure(
    Object error,
    AppLocalizations messages,
    PaperPassFormat format,
    List<QueueConfig> activeQueues,
    QueueConfig current,
  ) {
    if (error is ApiFailure) {
      if (error.errorCode == 'prefix_locked_while_open') {
        // Revert the prefix to the live locked value so the Admin can still
        // review and save their other name/rule edits without leaving.
        // Do not focus the locked field so only the banner announces once.
        _prefixController.text = current.prefix;
        setState(() {
          _saving = false;
          _step = _EditorStep.form;
          _fieldErrors = {
            ..._fieldErrors,
            QueueField.prefix: messages.queueErrorPrefixLocked,
          };
          _statusBanner = messages.queuePrefixLockedNowNote;
          _statusIsAlert = true;
        });
        return;
      }
      if (error.errorCode == 'prefix_already_used') {
        final targetPrefix = _reviewChanges?.prefix ?? _prefixController.text;
        final conflict = findPrefixConflict(
          activeQueues,
          targetPrefix,
          excludeQueueId: current.queueId,
        );
        final message = conflict != null
            ? messages.queueErrorPrefixDuplicate(
                format.identifier(normalizeQueuePrefix(targetPrefix)),
                BilingualName(
                  arabic: conflict.nameAr,
                  english: conflict.nameEn,
                ).resolveLocalized(messages),
              )
            : failureCopy(messages, error);
        _returnToFormWithFieldError(QueueField.prefix, message);
        return;
      }
      if (error.errorCode == 'invalid_input') {
        final field = queueFieldFromWireName(error.params['field'] as String?);
        if (field != null) {
          _returnToFormWithFieldError(
            field,
            _serverFieldErrorMessage(messages, field),
          );
          return;
        }
      }
    }
    setState(() {
      _saving = false;
      _statusBanner = failureCopy(messages, error);
      _statusIsAlert = true;
    });
  }

  void _returnToFormWithFieldError(QueueField field, String message) {
    setState(() {
      _saving = false;
      _pendingRequestId = null;
      _creatingFirstQueue = null;
      _step = _EditorStep.form;
      _fieldErrors = {..._fieldErrors, field: message};
      _statusBanner = null;
    });
    _focusNodes[field]?.requestFocus();
  }

  Future<void> _checkSavedRules(AppLocalizations messages) async {
    if (_checkingSaved) return;
    setState(() {
      _checkingSaved = true;
      _statusBanner = null;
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
                  .timeout(_rulesCheckTimeout))
              .data;
      if (!mounted) return;
      final liveQueue = fresh.queues
          .where((q) => q.queueId == widget.queueId && !q.archived)
          .firstOrNull;
      if (liveQueue == null) {
        setState(() {
          _checkingSaved = false;
          _unconfirmed = false;
        });
        return;
      }
      final pendingChanges = _reviewChanges;
      if (pendingChanges != null && pendingChanges.matchesQueue(liveQueue)) {
        final name = BilingualName(
          arabic: liveQueue.nameAr,
          english: liveQueue.nameEn,
        ).resolveLocalized(messages);
        ref
            .read(queueDirectoryNoticeProvider.notifier)
            .set(QueueDirectorySaved(name));
        setState(() {
          _checkingSaved = false;
          _unconfirmed = false;
        });
        widget.onSaved();
        return;
      }
      _syncLiveQueueUpdate(liveQueue, messages);
      setState(() {
        _checkingSaved = false;
        _unconfirmed = false;
        if (pendingChanges != null) {
          final mergedTarget = pendingChanges.applyOnto(liveQueue);
          _reviewRules = mergedTarget;
          _reviewChanges = QueueEditChanges.between(liveQueue, mergedTarget);
        } else {
          _reviewChanges = null;
        }
        _statusBanner = messages.queueCheckSavedRulesUnchanged;
        _statusIsAlert = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _checkingSaved = false;
        _statusBanner = messages.queueCheckSavedRulesFailed;
        _statusIsAlert = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    _bothNamesEmptyText = messages.queueErrorBothNamesEmpty;
    final format = PaperPassFormat(messages.localeName);
    ref.listen<AsyncValue<OrganizationAndQueues>>(
      organizationAndQueuesProvider(widget.orgId),
      (_, next) {
        if (widget.isCreate) return;
        if (next case AsyncData(:final value)) {
          final liveQueue = value.queues
              .where((q) => q.queueId == widget.queueId && !q.archived)
              .firstOrNull;
          if (liveQueue != null) {
            _syncLiveQueueUpdate(liveQueue, messages);
          }
        }
      },
    );
    final orgAsync = ref.watch(organizationAndQueuesProvider(widget.orgId));
    final guard = ref.watch(offlineGuardProvider);
    final isReadOnly = guard.isOffline || _saving || _checkingSaved;
    final isBusy = _saving || _checkingSaved;

    return PopScope(
      canPop: _step == _EditorStep.form && !isBusy,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || isBusy) return;
        if (_step == _EditorStep.review) {
          _leaveReview();
        }
      },
      child: Scaffold(
        key: Key(widget.isCreate ? 'queue_new_screen' : 'queue_edit_screen'),
        body: SafeArea(
          child: orgAsync.when(
            loading: () => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _EditorHeader(
                  title: widget.isCreate
                      ? messages.queueNewTitle
                      : messages.queueEditTitle,
                  venueName: null,
                  status: null,
                  onBack: widget.onBack,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
                    child: TicketSkeleton(label: messages.queueEditorLoading),
                  ),
                ),
              ],
            ),
            error: (error, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _EditorHeader(
                  title: widget.isCreate
                      ? messages.queueNewTitle
                      : messages.queueEditTitle,
                  venueName: null,
                  status: null,
                  onBack: widget.onBack,
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
                    child: TicketRetry(
                      key: const Key('queue_editor_error'),
                      message: failureCopy(messages, error),
                      retry: () => ref.invalidate(
                        organizationAndQueuesProvider(widget.orgId),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            data: (data) {
              _initializeFromData(data);
              final activeQueues = data.queues
                  .where((queue) => !queue.archived)
                  .toList();
              final liveQueue = widget.isCreate
                  ? null
                  : activeQueues
                        .where((queue) => queue.queueId == widget.queueId)
                        .firstOrNull;
              if (!widget.isCreate && liveQueue == null) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _EditorHeader(
                      title: messages.queueEditTitle,
                      venueName: null,
                      status: null,
                      onBack: widget.onBack,
                    ),
                    Expanded(child: widget.unavailableFallback),
                  ],
                );
              }

              final venueName = BilingualName(
                arabic: data.organization.nameAr,
                english: data.organization.nameEn,
              ).resolveLocalized(messages);

              final diffBaseline = _editBaseline ?? liveQueue;
              final prefixLocked =
                  liveQueue != null && liveQueue.status != QueueStatus.closed;
              final headerTitle = _step == _EditorStep.review
                  ? (widget.isCreate
                        ? messages.queueReviewCreateTitle
                        : messages.queueReviewEditTitle)
                  : (widget.isCreate
                        ? messages.queueNewTitle
                        : messages.queueEditTitle);

              Widget buildContent(
                BuildContext ctx,
                int? countedSessionTickets,
              ) {
                if (_step == _EditorStep.review && _reviewRules != null) {
                  return _ReviewBody(
                    isCreate: widget.isCreate,
                    rules: _reviewRules!,
                    changes: _reviewChanges,
                    baseline: liveQueue,
                    countedSessionTickets: countedSessionTickets,
                    isOffline: guard.isOffline,
                    canMutate: guard.canMutate,
                    saving: _saving,
                    checkingSaved: _checkingSaved,
                    unconfirmed: _unconfirmed,
                    statusBanner: _statusBanner,
                    statusIsAlert: _statusIsAlert,
                    onBackToEdit: _leaveReview,
                    onConfirmCreate: () =>
                        _submitCreate(messages, format, activeQueues),
                    onConfirmEdit: () =>
                        _submitEdit(messages, format, activeQueues, liveQueue!),
                    onCheckSaved: () => _checkSavedRules(messages),
                  );
                }

                final draft = _currentDraft();
                final draftRules = diffBaseline == null
                    ? null
                    : validateQueueDraft(
                        draft,
                        activeQueues: activeQueues,
                        editing: liveQueue ?? diffBaseline,
                        primaryNameField: _primaryNameField(messages),
                      ).values;
                final unchanged =
                    diffBaseline != null &&
                    draftRules != null &&
                    QueueEditChanges.between(diffBaseline, draftRules).isEmpty;

                final parsedCap = _capacityUnlimited
                    ? null
                    : parseQueueInteger(_capacityController.text);
                final capacityBelowCount =
                    countedSessionTickets != null &&
                    parsedCap != null &&
                    parsedCap >= QueueRuleLimits.minCapacityCap &&
                    parsedCap <= QueueRuleLimits.maxCapacityCap &&
                    parsedCap < countedSessionTickets;

                final primaryFirstArabic =
                    DawrLanguage.fromTag(messages.localeName) ==
                    DawrLanguage.arabic;

                final preview = previewTicketNumber(_prefixController.text);

                return SingleChildScrollView(
                  key: const Key('queue_editor_form'),
                  padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: PaperPassMetrics.md,
                    children: [
                      if (guard.isOffline)
                        InfoNote(
                          key: const Key('queue_editor_offline_banner'),
                          icon: Icons.cloud_off_outlined,
                          text: messages.queueEditorOfflineBanner,
                          warning: true,
                        ),
                      if (_statusBanner != null)
                        InlineStatus(
                          key: const Key('queue_editor_status'),
                          text: _statusBanner!,
                          isAlert: _statusIsAlert,
                        ),
                      if (widget.isCreate)
                        InfoNote(
                          icon: Icons.info_outline_rounded,
                          text: messages.queueReviewStartsClosedNote,
                        ),
                      Semantics(
                        header: true,
                        child: Text(
                          messages.queueEditorNamesHeading,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      Text(
                        messages.queueEditorNamesHint,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (primaryFirstArabic) ...[
                        _buildNameField(
                          field: QueueField.nameAr,
                          keyName: 'queue_field_name_ar',
                          controller: _nameArController,
                          label: messages.queueEditorNameArLabel,
                          isReadOnly: isReadOnly,
                          messages: messages,
                          format: format,
                          textDirection: TextDirection.rtl,
                        ),
                        _buildNameField(
                          field: QueueField.nameEn,
                          keyName: 'queue_field_name_en',
                          controller: _nameEnController,
                          label: messages.queueEditorNameEnLabel,
                          isReadOnly: isReadOnly,
                          messages: messages,
                          format: format,
                          textDirection: TextDirection.ltr,
                        ),
                      ] else ...[
                        _buildNameField(
                          field: QueueField.nameEn,
                          keyName: 'queue_field_name_en',
                          controller: _nameEnController,
                          label: messages.queueEditorNameEnLabel,
                          isReadOnly: isReadOnly,
                          messages: messages,
                          format: format,
                          textDirection: TextDirection.ltr,
                        ),
                        _buildNameField(
                          field: QueueField.nameAr,
                          keyName: 'queue_field_name_ar',
                          controller: _nameArController,
                          label: messages.queueEditorNameArLabel,
                          isReadOnly: isReadOnly,
                          messages: messages,
                          format: format,
                          textDirection: TextDirection.rtl,
                        ),
                      ],
                      const Divider(),
                      _TicketPreviewCard(
                        preview: preview,
                        venueName: venueName,
                      ),
                      DawrTextField(
                        key: const Key('queue_field_prefix'),
                        controller: _prefixController,
                        focusNode: _focusNodes[QueueField.prefix],
                        label: prefixLocked
                            ? messages.queueEditorPrefixLockedLabel
                            : messages.queueEditorPrefixLabel,
                        hint: prefixLocked
                            ? null
                            : messages.queueEditorPrefixHint,
                        error: _fieldErrors[QueueField.prefix],
                        readOnly: isReadOnly || prefixLocked,
                        textDirection: TextDirection.ltr,
                        textCapitalization: TextCapitalization.characters,
                        textInputAction: TextInputAction.next,
                        onChanged: (_) => _onInputChanged(QueueField.prefix),
                      ),
                      if (prefixLocked)
                        InfoNote(
                          key: const Key('queue_prefix_locked_note'),
                          icon: Icons.lock_outline_rounded,
                          text: messages.queueEditorPrefixLockedReason,
                        ),
                      const Divider(),
                      Semantics(
                        header: true,
                        child: Text(
                          messages.queueEditorRulesHeading,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      DawrTextField(
                        key: const Key('queue_field_service'),
                        controller: _serviceController,
                        focusNode:
                            _focusNodes[QueueField.defaultServiceMinutes],
                        label: messages.queueEditorServiceLabel,
                        hint: messages.queueEditorServiceHint,
                        error: _fieldErrors[QueueField.defaultServiceMinutes],
                        readOnly: isReadOnly,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.next,
                        onChanged: (_) =>
                            _onInputChanged(QueueField.defaultServiceMinutes),
                      ),
                      DawrTextField(
                        key: const Key('queue_field_alert'),
                        controller: _alertController,
                        focusNode: _focusNodes[QueueField.alertThreshold],
                        label: messages.queueEditorAlertLabel,
                        hint: messages.queueEditorAlertHint,
                        error: _fieldErrors[QueueField.alertThreshold],
                        readOnly: isReadOnly,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.next,
                        onChanged: (_) =>
                            _onInputChanged(QueueField.alertThreshold),
                      ),
                      DawrTextField(
                        key: const Key('queue_field_grace'),
                        controller: _graceController,
                        focusNode: _focusNodes[QueueField.graceTimerMinutes],
                        label: messages.queueEditorGraceLabel,
                        hint: messages.queueEditorGraceHint,
                        error: _fieldErrors[QueueField.graceTimerMinutes],
                        readOnly: isReadOnly,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.next,
                        onChanged: (_) =>
                            _onInputChanged(QueueField.graceTimerMinutes),
                      ),
                      const Divider(),
                      Semantics(
                        header: true,
                        child: Text(
                          messages.queueEditorCapacityHeading,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      if (countedSessionTickets != null)
                        InfoNote(
                          key: const Key('queue_capacity_session_count'),
                          icon: Icons.groups_outlined,
                          text: messages.queueEditorCapacityCountNote(
                            countedSessionTickets,
                            format.count(countedSessionTickets),
                          ),
                        ),
                      PaperPassTheme.focusRing(
                        Theme.of(context).colorScheme.surface,
                        Focus(
                          canRequestFocus: false,
                          onFocusChange: (focused) {
                            if (_unlimitedFocused != focused) {
                              setState(() => _unlimitedFocused = focused);
                            }
                          },
                          child: CheckboxListTile(
                            key: const Key('queue_capacity_unlimited'),
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(
                              messages.queueEditorCapacityUnlimitedLabel,
                              style: Theme.of(context).textTheme.labelLarge,
                            ),
                            value: _capacityUnlimited,
                            onChanged: isReadOnly
                                ? null
                                : (checked) {
                                    if (checked == null) return;
                                    setState(() {
                                      _capacityUnlimited = checked;
                                      _pendingRequestId = null;
                                      _creatingFirstQueue = null;
                                      _unconfirmed = false;
                                      if (checked) {
                                        _fieldErrors = Map.of(_fieldErrors)
                                          ..remove(QueueField.capacityCap);
                                      }
                                    });
                                  },
                          ),
                        ),
                        focused: _unlimitedFocused,
                      ),
                      if (!_capacityUnlimited)
                        DawrTextField(
                          key: const Key('queue_field_capacity'),
                          controller: _capacityController,
                          focusNode: _focusNodes[QueueField.capacityCap],
                          label: messages.queueEditorCapacityLimitLabel,
                          hint: messages.queueEditorCapacityHint,
                          error: _fieldErrors[QueueField.capacityCap],
                          readOnly: isReadOnly,
                          keyboardType: TextInputType.number,
                          textInputAction: TextInputAction.done,
                          onChanged: (_) =>
                              _onInputChanged(QueueField.capacityCap),
                        ),
                      if (capacityBelowCount)
                        InfoNote(
                          key: const Key('queue_capacity_below_warning'),
                          icon: Icons.warning_amber_rounded,
                          warning: true,
                          text: messages.queueEditorCapacityBelowWarning(
                            format.count(countedSessionTickets),
                          ),
                        ),
                      const SizedBox(height: PaperPassMetrics.sm),
                      DawrPrimaryButton(
                        key: const Key('queue_editor_review_button'),
                        label: widget.isCreate
                            ? messages.queueEditorReviewCreateAction
                            : messages.queueEditorReviewChangesAction,
                        onPressed:
                            guard.canMutate &&
                                !isBusy &&
                                !(liveQueue != null && unchanged)
                            ? () => _openReview(
                                messages,
                                format,
                                activeQueues,
                                liveQueue,
                              )
                            : null,
                      ),
                      if (liveQueue != null && unchanged && guard.canMutate)
                        Text(
                          messages.queueEditorNoChangesHint,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                        ),
                      if (liveQueue != null &&
                          widget.onOpenArchive != null) ...[
                        const Divider(),
                        _ArchiveEntryCard(
                          isClosed: liveQueue.status == QueueStatus.closed,
                          canMutate: guard.canMutate && !isBusy,
                          isOffline: guard.isOffline,
                          onOpenArchive: () {
                            if (!ref.read(offlineGuardProvider).canMutate) {
                              return;
                            }
                            if (liveQueue.status != QueueStatus.closed) return;
                            widget.onOpenArchive!(liveQueue.queueId);
                          },
                        ),
                      ],
                    ],
                  ),
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _EditorHeader(
                    title: headerTitle,
                    venueName: venueName,
                    status: liveQueue?.status,
                    onBack: isBusy
                        ? null
                        : _step == _EditorStep.review
                        ? _leaveReview
                        : widget.onBack,
                  ),
                  Expanded(
                    child:
                        !widget.isCreate &&
                            widget.countedTicketsBuilder != null &&
                            liveQueue != null
                        ? widget.countedTicketsBuilder!(
                            context,
                            liveQueue.queueId,
                            buildContent,
                          )
                        : buildContent(context, null),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildNameField({
    required QueueField field,
    required String keyName,
    required TextEditingController controller,
    required String label,
    required bool isReadOnly,
    required AppLocalizations messages,
    required PaperPassFormat format,
    required TextDirection textDirection,
  }) {
    final used = controller.text.trim().length;
    return DawrTextField(
      key: Key(keyName),
      controller: controller,
      focusNode: _focusNodes[field],
      label: label,
      hint: messages.queueEditorCharCount(
        format.count(used),
        format.count(QueueRuleLimits.maxNameLength),
      ),
      error: _fieldErrors[field],
      readOnly: isReadOnly,
      textDirection: textDirection,
      textInputAction: TextInputAction.next,
      onChanged: (_) => _onInputChanged(field),
    );
  }
}

class _EditorHeader extends StatelessWidget {
  const _EditorHeader({
    required this.title,
    required this.venueName,
    required this.status,
    required this.onBack,
  });

  final String title;
  final String? venueName;
  final QueueStatus? status;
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
          BackButton(key: const Key('queue_editor_back'), onPressed: onBack),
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
                  if (venueName != null || status != null)
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: PaperPassMetrics.sm,
                      runSpacing: PaperPassMetrics.xs,
                      children: [
                        if (venueName != null)
                          Text(
                            venueName!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        if (status != null)
                          QueueStatusRibbon(status!, announce: false),
                      ],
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

class _TicketPreviewCard extends StatelessWidget {
  const _TicketPreviewCard({required this.preview, required this.venueName});

  final String? preview;
  final String venueName;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    return DecoratedBox(
      key: const Key('queue_ticket_preview'),
      decoration: BoxDecoration(
        color: colors.pass,
        borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
        border: Border.all(color: colors.passDivider),
      ),
      child: Padding(
        padding: const EdgeInsets.all(PaperPassMetrics.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: PaperPassMetrics.xs,
          children: [
            Text(
              messages.queueEditorPreviewLabel,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.passMuted,
              ),
            ),
            Text(
              venueName,
              style: theme.textTheme.labelLarge?.copyWith(color: colors.onPass),
            ),
            TicketNumber(
              preview ?? messages.queueEditorPreviewPlaceholder,
              compact: true,
            ),
          ],
        ),
      ),
    );
  }
}

class _ReviewBody extends StatelessWidget {
  const _ReviewBody({
    required this.isCreate,
    required this.rules,
    required this.changes,
    required this.baseline,
    required this.countedSessionTickets,
    required this.isOffline,
    required this.canMutate,
    required this.saving,
    required this.checkingSaved,
    required this.unconfirmed,
    required this.statusBanner,
    required this.statusIsAlert,
    required this.onBackToEdit,
    required this.onConfirmCreate,
    required this.onConfirmEdit,
    required this.onCheckSaved,
  });

  final bool isCreate;
  final ValidatedQueueRules rules;
  final QueueEditChanges? changes;
  final QueueConfig? baseline;
  final int? countedSessionTickets;
  final bool isOffline;
  final bool canMutate;
  final bool saving;
  final bool checkingSaved;
  final bool unconfirmed;
  final String? statusBanner;
  final bool statusIsAlert;
  final VoidCallback onBackToEdit;
  final VoidCallback onConfirmCreate;
  final VoidCallback onConfirmEdit;
  final VoidCallback onCheckSaved;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final format = PaperPassFormat(messages.localeName);
    final capacityLoweredBelow =
        countedSessionTickets != null &&
        rules.capacityCap != null &&
        rules.capacityCap! < countedSessionTickets! &&
        (isCreate ||
            (changes != null &&
                changes!.changedFields.contains(QueueField.capacityCap)));

    String formatOptionalName(String? value) =>
        value == null ? messages.queueReviewNoValue : '\u2068$value\u2069';

    String formatCapacity(int? value) => value == null
        ? messages.queueEditorCapacityUnlimitedLabel
        : format.count(value);

    return SingleChildScrollView(
      key: const Key('queue_review_view'),
      padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: PaperPassMetrics.md,
        children: [
          if (isOffline)
            InfoNote(
              key: const Key('queue_review_offline_banner'),
              icon: Icons.cloud_off_outlined,
              text: messages.queueEditorOfflineBanner,
              warning: true,
            ),
          if (unconfirmed)
            DecoratedBox(
              key: Key(
                isCreate ? 'queue_create_uncertain' : 'queue_edit_uncertain',
              ),
              decoration: BoxDecoration(
                color: theme.extension<PaperPassColors>()!.warning,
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
                    liveRegion: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: PaperPassMetrics.xs,
                      children: [
                        Text(
                          isCreate
                              ? messages.queueCreateUncertainTitle
                              : messages.queueEditUncertainTitle,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: theme
                                .extension<PaperPassColors>()!
                                .onWarning,
                          ),
                        ),
                        Text(
                          isCreate
                              ? messages.queueCreateUncertainBody
                              : messages.queueEditUncertainBody,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme
                                .extension<PaperPassColors>()!
                                .onWarning,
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
              key: const Key('queue_review_status'),
              text: statusBanner!,
              isAlert: statusIsAlert,
            ),
          if (isCreate) ...[
            InfoNote(
              key: const Key('queue_review_starts_closed'),
              icon: Icons.lock_outline_rounded,
              text: messages.queueReviewStartsClosedNote,
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(
                  PaperPassMetrics.largeRadius,
                ),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Padding(
                padding: const EdgeInsets.all(PaperPassMetrics.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: PaperPassMetrics.sm,
                  children: [
                    _ReviewRow(
                      label: messages.queueEditorNameEnLabel,
                      value: formatOptionalName(rules.nameEn),
                    ),
                    _ReviewRow(
                      label: messages.queueEditorNameArLabel,
                      value: formatOptionalName(rules.nameAr),
                    ),
                    _ReviewRow(
                      label: messages.queueEditorPrefixLabel,
                      value: format.identifier(rules.prefix),
                    ),
                    _ReviewRow(
                      label: messages.queueEditorPreviewLabel,
                      value: format.identifier('${rules.prefix}-001'),
                    ),
                    _ReviewRow(
                      label: messages.queueEditorServiceLabel,
                      value: messages.queueValueMinutes(
                        format.count(rules.defaultServiceMinutes),
                      ),
                    ),
                    _ReviewRow(
                      label: messages.queueEditorAlertLabel,
                      value: messages.queueValueAhead(
                        format.count(rules.alertThreshold),
                      ),
                    ),
                    _ReviewRow(
                      label: messages.queueEditorGraceLabel,
                      value: messages.queueValueMinutes(
                        format.count(rules.graceTimerMinutes),
                      ),
                    ),
                    _ReviewRow(
                      label: messages.queueEditorCapacityHeading,
                      value: formatCapacity(rules.capacityCap),
                    ),
                  ],
                ),
              ),
            ),
          ] else if (baseline != null && changes != null) ...[
            if (baseline!.status != QueueStatus.closed)
              InfoNote(
                key: const Key('queue_review_live_impact'),
                icon: Icons.info_outline_rounded,
                text: messages.queueReviewLiveImpactNote,
              ),
            if (capacityLoweredBelow)
              InfoNote(
                key: const Key('queue_review_capacity_warning'),
                icon: Icons.warning_amber_rounded,
                warning: true,
                text: messages.queueEditorCapacityBelowWarning(
                  format.count(countedSessionTickets!),
                ),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(
                  PaperPassMetrics.largeRadius,
                ),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Padding(
                padding: const EdgeInsets.all(PaperPassMetrics.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: PaperPassMetrics.sm,
                  children: [
                    for (final field in changes!.changedFields)
                      _ReviewRow(
                        key: Key('queue_review_change_${field.name}'),
                        label: _labelForField(messages, field),
                        value: switch (field) {
                          QueueField.nameAr =>
                            messages.queueReviewSummaryChange(
                              formatOptionalName(baseline!.nameAr),
                              formatOptionalName(rules.nameAr),
                            ),
                          QueueField.nameEn =>
                            messages.queueReviewSummaryChange(
                              formatOptionalName(baseline!.nameEn),
                              formatOptionalName(rules.nameEn),
                            ),
                          QueueField.prefix =>
                            messages.queueReviewSummaryChange(
                              format.identifier(baseline!.prefix),
                              format.identifier(rules.prefix),
                            ),
                          QueueField.defaultServiceMinutes =>
                            messages.queueReviewSummaryChange(
                              messages.queueValueMinutes(
                                format.count(baseline!.defaultServiceMinutes),
                              ),
                              messages.queueValueMinutes(
                                format.count(rules.defaultServiceMinutes),
                              ),
                            ),
                          QueueField.alertThreshold =>
                            messages.queueReviewSummaryChange(
                              messages.queueValueAhead(
                                format.count(baseline!.alertThreshold),
                              ),
                              messages.queueValueAhead(
                                format.count(rules.alertThreshold),
                              ),
                            ),
                          QueueField.graceTimerMinutes =>
                            messages.queueReviewSummaryChange(
                              messages.queueValueMinutes(
                                format.count(baseline!.graceTimerMinutes),
                              ),
                              messages.queueValueMinutes(
                                format.count(rules.graceTimerMinutes),
                              ),
                            ),
                          QueueField.capacityCap =>
                            messages.queueReviewSummaryChange(
                              formatCapacity(baseline!.capacityCap),
                              formatCapacity(rules.capacityCap),
                            ),
                        },
                      ),
                  ],
                ),
              ),
            ),
          ],
          if (saving)
            InlineStatus(
              text: isCreate
                  ? messages.queueEditorSavingCreate
                  : messages.queueEditorSavingEdit,
              isAlert: false,
            ),
          if (checkingSaved)
            InlineStatus(
              text: messages.queueCheckingSavedRules,
              isAlert: false,
            ),
          if (unconfirmed && !isCreate)
            DawrPrimaryButton(
              key: const Key('queue_check_saved_rules'),
              label: messages.queueCheckSavedRulesAction,
              onPressed: canMutate && !checkingSaved ? onCheckSaved : null,
            )
          else
            DawrPrimaryButton(
              key: Key(
                unconfirmed ? 'queue_try_again' : 'queue_confirm_submit',
              ),
              label: unconfirmed
                  ? messages.queueTryAgainAction
                  : isCreate
                  ? messages.queueEditorConfirmCreateAction
                  : messages.queueEditorConfirmSaveAction,
              onPressed: canMutate && !saving
                  ? (isCreate ? onConfirmCreate : onConfirmEdit)
                  : null,
            ),
          DawrSecondaryButton(
            key: const Key('queue_review_back_to_edit'),
            label: messages.queueEditorBackToEditAction,
            onPressed: saving || checkingSaved ? null : onBackToEdit,
          ),
        ],
      ),
    );
  }

  String _labelForField(AppLocalizations messages, QueueField field) =>
      switch (field) {
        QueueField.nameAr => messages.queueEditorNameArLabel,
        QueueField.nameEn => messages.queueEditorNameEnLabel,
        QueueField.prefix => messages.queueEditorPrefixLabel,
        QueueField.defaultServiceMinutes => messages.queueEditorServiceLabel,
        QueueField.alertThreshold => messages.queueEditorAlertLabel,
        QueueField.graceTimerMinutes => messages.queueEditorGraceLabel,
        QueueField.capacityCap => messages.queueEditorCapacityHeading,
      };
}

class _ArchiveEntryCard extends StatelessWidget {
  const _ArchiveEntryCard({
    required this.isClosed,
    required this.canMutate,
    required this.isOffline,
    required this.onOpenArchive,
  });

  final bool isClosed;
  final bool canMutate;
  final bool isOffline;
  final VoidCallback onOpenArchive;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enabled = isClosed && canMutate;

    return DecoratedBox(
      key: const Key('queue_editor_archive_card'),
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
            Semantics(
              header: true,
              child: Text(
                messages.queueEditorArchiveHeading,
                style: theme.textTheme.titleMedium,
              ),
            ),
            Text(
              messages.queueEditorArchiveBody,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (!isClosed)
              InfoNote(
                key: const Key('queue_editor_archive_reason'),
                icon: Icons.lock_outline_rounded,
                text: messages.queueEditorArchiveNotClosedReason,
              )
            else if (isOffline)
              InfoNote(
                key: const Key('queue_editor_archive_reason'),
                icon: Icons.cloud_off_outlined,
                text: messages.queueEditorArchiveOfflineReason,
                warning: true,
              ),
            DawrDestructiveButton(
              key: const Key('queue_editor_archive_button'),
              label: messages.queueEditorArchiveAction,
              onPressed: enabled ? onOpenArchive : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _ReviewRow extends StatelessWidget {
  const _ReviewRow({required this.label, required this.value, super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: PaperPassMetrics.xs,
      children: [
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        Text(value, style: theme.textTheme.labelLarge),
      ],
    );
  }
}
