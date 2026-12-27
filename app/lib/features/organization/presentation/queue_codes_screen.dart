import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:dawr/core/core.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/features/organization/presentation/organization_providers.dart';
import 'package:dawr/features/organization/presentation/queue_qr_renderer.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Matches `serverReadWait` so an unanswered codes check never hangs forever.
const _codesCheckTimeout = Duration(seconds: 3);

/// Confirmed code returned directly by API-13 (or a fresh server check) held
/// until the independent API-25 stream catches up or advances past it.
final class _ConfirmedCodeOverride {
  const _ConfirmedCodeOverride({
    required this.fallbackCode,
    required this.qrUrl,
    required this.replacedCode,
    required this.updatedAt,
  });

  final String fallbackCode;
  final String qrUrl;
  final String? replacedCode;
  final DateTime updatedAt;

  bool supersedes(QueueConfig streamQueue) =>
      streamQueue.fallbackCode != fallbackCode &&
      (streamQueue.fallbackCode == replacedCode ||
          streamQueue.updatedAt.isBefore(updatedAt));
}

/// Admin screen showing a Queue's live scannable QR code and Fallback Queue
/// Code, with copy, system save dialog export, and confirmed replacement.
///
/// While a replacement result is unconfirmed, both the QR and code stay hidden
/// and saving is disabled until a fresh server read confirms the live code.
/// Temporary share files created through [fileExportAdapterProvider] are
/// deleted when this screen closes.
class QueueCodesScreen extends ConsumerStatefulWidget {
  const QueueCodesScreen({
    required this.orgId,
    required this.queueId,
    required this.onBack,
    required this.unavailableFallback,
    this.onOpenPoster,
    this.renderQrPng,
    super.key,
  });

  final String orgId;
  final String queueId;
  final VoidCallback onBack;
  final Widget unavailableFallback;
  final VoidCallback? onOpenPoster;

  /// Optional override for PNG rendering (defaults to [renderQueueQrPngBytes]).
  final Future<Uint8List> Function(String qrUrl)? renderQrPng;

  @override
  ConsumerState<QueueCodesScreen> createState() => _QueueCodesScreenState();
}

class _QueueCodesScreenState extends ConsumerState<QueueCodesScreen> {
  FileExportAdapter? _exportAdapter;

  bool _saving = false;
  bool _replacing = false;
  bool _checkingCurrent = false;
  bool _unconfirmedReplacement = false;
  bool _confirmSheetOpen = false;
  bool _showReplacedReminder = false;
  String? _codeBeforeReplacement;
  _ConfirmedCodeOverride? _confirmedCode;
  String? _statusText;
  bool _statusIsAlert = false;
  bool _statusAnnounced = true;
  bool _consumedCreatedNotice = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _exportAdapter = ref.read(fileExportAdapterProvider);
  }

  @override
  void didUpdateWidget(QueueCodesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orgId != widget.orgId ||
        oldWidget.queueId != widget.queueId) {
      _saving = false;
      _replacing = false;
      _checkingCurrent = false;
      _unconfirmedReplacement = false;
      _confirmSheetOpen = false;
      _showReplacedReminder = false;
      _codeBeforeReplacement = null;
      _confirmedCode = null;
      _statusText = null;
      _statusIsAlert = false;
      _statusAnnounced = true;
      _consumedCreatedNotice = false;
    }
  }

  @override
  void dispose() {
    unawaited(_exportAdapter?.deleteTemporaryFiles());
    super.dispose();
  }

  QueueConfig _effectiveQueue(QueueConfig streamQueue) {
    final override = _confirmedCode;
    if (override == null || !override.supersedes(streamQueue)) {
      return streamQueue;
    }
    return QueueConfig(
      queueId: streamQueue.queueId,
      orgId: streamQueue.orgId,
      nameAr: streamQueue.nameAr,
      nameEn: streamQueue.nameEn,
      prefix: streamQueue.prefix,
      fallbackCode: override.fallbackCode,
      qrUrl: override.qrUrl,
      status: streamQueue.status,
      archived: streamQueue.archived,
      defaultServiceMinutes: streamQueue.defaultServiceMinutes,
      alertThreshold: streamQueue.alertThreshold,
      graceTimerMinutes: streamQueue.graceTimerMinutes,
      capacityCap: streamQueue.capacityCap,
      effectiveAvgServiceMinutes: streamQueue.effectiveAvgServiceMinutes,
      currentSessionId: streamQueue.currentSessionId,
      createdAt: streamQueue.createdAt,
      updatedAt: override.updatedAt,
    );
  }

  void _setStatus(String text, {bool isAlert = false, bool announced = true}) {
    setState(() {
      _statusText = text;
      _statusIsAlert = isAlert;
      _statusAnnounced = announced;
    });
  }

  void _clearCreatedNoticeIfNeeded() {
    if (!_consumedCreatedNotice) {
      _consumedCreatedNotice = true;
      final noticeQueueId = ref.read(queueCodesCreatedNoticeProvider);
      if (noticeQueueId == widget.queueId) {
        ref.read(queueCodesCreatedNoticeProvider.notifier).clear();
      }
    }
  }

  void _handleBack() {
    _clearCreatedNoticeIfNeeded();
    widget.onBack();
  }

  Future<void> _copyCode(String fallbackCode, AppLocalizations messages) async {
    _clearCreatedNoticeIfNeeded();
    // Copy the plain six-character code without spaces or bidi isolate marks.
    await Clipboard.setData(ClipboardData(text: fallbackCode));
    if (!mounted) return;
    _setStatus(messages.queueCodesCopiedStatus);
  }

  Future<void> _saveQrImage(
    QueueConfig queue,
    AppLocalizations messages,
  ) async {
    if (_saving || _replacing || _checkingCurrent || _unconfirmedReplacement) {
      return;
    }
    _clearCreatedNoticeIfNeeded();
    setState(() {
      _saving = true;
      _statusText = null;
    });
    try {
      final png = await (widget.renderQrPng ?? renderQueueQrPngBytes)(
        queue.qrUrl,
      );
      if (!mounted) return;
      final outcome = await ref
          .read(fileExportAdapterProvider)
          .saveFile(
            bytes: png,
            fileName: queueQrFileName(queue.prefix),
            mimeType: 'image/png',
            dialogTitle: messages.queueCodesSaveDialogTitle,
          );
      if (!mounted) return;
      setState(() => _saving = false);
      switch (outcome) {
        case FileSaveOutcome.saved:
          _setStatus(messages.queueCodesSavedStatus);
        case FileSaveOutcome.canceled:
          _setStatus(messages.queueCodesSaveCanceledStatus);
        case FileSaveOutcome.failed:
          _setStatus(messages.queueCodesSaveFailedStatus, isAlert: true);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      _setStatus(messages.queueCodesSaveFailedStatus, isAlert: true);
    }
  }

  Future<void> _openReplaceSheet(
    BuildContext context,
    QueueConfig queue,
    String queueName,
  ) async {
    if (_confirmSheetOpen ||
        _replacing ||
        _saving ||
        _checkingCurrent ||
        _unconfirmedReplacement ||
        !ref.read(offlineGuardProvider).canMutate) {
      return;
    }
    _clearCreatedNoticeIfNeeded();
    final capturedCode = queue.fallbackCode;
    setState(() => _confirmSheetOpen = true);
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) =>
          _ReplaceConfirmSheet(queueName: queueName, currentCode: capturedCode),
    );
    if (mounted) {
      setState(() => _confirmSheetOpen = false);
    } else {
      _confirmSheetOpen = false;
    }
    if (confirmed == true && mounted) {
      final liveQueue = switch (ref.read(
        organizationAndQueuesProvider(widget.orgId),
      )) {
        AsyncData(:final value) =>
          value.queues
              .where((q) => q.queueId == widget.queueId && !q.archived)
              .firstOrNull,
        _ => null,
      };
      if (liveQueue == null ||
          _effectiveQueue(liveQueue).fallbackCode != capturedCode) {
        return;
      }
      final messages = AppLocalizations.of(this.context)!;
      final format = PaperPassFormat(messages.localeName);
      await _replaceCodes(capturedCode, messages, format);
    }
  }

  Future<void> _replaceCodes(
    String oldCode,
    AppLocalizations messages,
    PaperPassFormat format,
  ) async {
    if (_replacing || !ref.read(offlineGuardProvider).canMutate) return;
    final repo = ref.read(organizationRepositoryProvider);
    if (repo == null) return;

    setState(() {
      _replacing = true;
      _statusText = null;
      _showReplacedReminder = false;
      _codeBeforeReplacement = oldCode;
    });
    try {
      final result = await repo.regenerateQueueCode(
        orgId: widget.orgId,
        queueId: widget.queueId,
      );
      if (!mounted) return;
      setState(() {
        _replacing = false;
        _unconfirmedReplacement = false;
        _showReplacedReminder = true;
        _confirmedCode = _ConfirmedCodeOverride(
          fallbackCode: result.fallbackCode,
          qrUrl: result.qrUrl,
          replacedCode: oldCode,
          updatedAt: result.updatedAt,
        );
        _statusText = messages.queueCodesReplacedStatus(
          format.identifier(oldCode),
        );
        _statusIsAlert = false;
        _statusAnnounced = true;
      });
    } on Object catch (error) {
      if (!mounted) return;
      if (isUnconfirmed(error)) {
        setState(() {
          _replacing = false;
          _unconfirmedReplacement = true;
          _showReplacedReminder = false;
          _statusText = null;
        });
        return;
      }
      setState(() {
        _replacing = false;
        _statusText = failureCopy(messages, error);
        _statusIsAlert = true;
        _statusAnnounced = true;
      });
    }
  }

  Future<void> _checkCurrentCodes(
    AppLocalizations messages,
    PaperPassFormat format,
  ) async {
    if (_checkingCurrent || !ref.read(offlineGuardProvider).canMutate) return;
    final repo = ref.read(organizationRepositoryProvider);
    if (repo == null) return;

    setState(() {
      _checkingCurrent = true;
      _statusText = null;
    });
    try {
      final fresh =
          (await repo
                  .watchOrganizationAndQueues(widget.orgId)
                  .where((snapshot) => !snapshot.isFromCache)
                  .first
                  .timeout(_codesCheckTimeout))
              .data;
      if (!mounted) return;
      final liveQueue = fresh.queues
          .where((q) => q.queueId == widget.queueId && !q.archived)
          .firstOrNull;
      if (liveQueue == null) {
        setState(() {
          _checkingCurrent = false;
          _unconfirmedReplacement = false;
        });
        return;
      }
      final before = _codeBeforeReplacement;
      final changed = before != null && liveQueue.fallbackCode != before;
      setState(() {
        _checkingCurrent = false;
        _unconfirmedReplacement = false;
        _showReplacedReminder = changed;
        _confirmedCode = _ConfirmedCodeOverride(
          fallbackCode: liveQueue.fallbackCode,
          qrUrl: liveQueue.qrUrl,
          replacedCode: changed ? before : null,
          updatedAt: liveQueue.updatedAt,
        );
        _statusText = changed
            ? messages.queueCodesReplacedStatus(format.identifier(before))
            : messages.queueCodesCheckUnchangedStatus(
                format.identifier(liveQueue.fallbackCode),
              );
        _statusIsAlert = false;
        _statusAnnounced = true;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _checkingCurrent = false;
        _statusText = messages.queueCodesCheckFailedStatus;
        _statusIsAlert = true;
        _statusAnnounced = true;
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
    final orgAsync = ref.watch(organizationAndQueuesProvider(widget.orgId));
    final createdNoticeQueueId = ref.watch(queueCodesCreatedNoticeProvider);
    final showCreatedNotice =
        !_consumedCreatedNotice && createdNoticeQueueId == widget.queueId;

    // Close an open replace confirmation sheet if the Queue disappears, is
    // archived, or its code changes on another device. Also drop any local
    // API-13 override once the live stream catches up or advances past it.
    ref.listen<AsyncValue<OrganizationAndQueues>>(
      organizationAndQueuesProvider(widget.orgId),
      (previous, next) {
        final prevQueue = switch (previous) {
          AsyncData(:final value) =>
            value.queues
                .where((q) => q.queueId == widget.queueId && !q.archived)
                .firstOrNull,
          _ => null,
        };
        final nextQueue = switch (next) {
          AsyncData(:final value) =>
            value.queues
                .where((q) => q.queueId == widget.queueId && !q.archived)
                .firstOrNull,
          _ => null,
        };
        final prevEffective = prevQueue == null
            ? null
            : _effectiveQueue(prevQueue);
        final override = _confirmedCode;
        if (override != null &&
            (nextQueue == null || !override.supersedes(nextQueue))) {
          _confirmedCode = null;
        }
        if (!_confirmSheetOpen) return;
        final nextEffective = nextQueue == null
            ? null
            : _effectiveQueue(nextQueue);
        if (nextEffective == null ||
            (prevEffective != null &&
                prevEffective.fallbackCode != nextEffective.fallbackCode)) {
          final navigator = Navigator.maybeOf(context);
          if (mounted && navigator != null && navigator.mounted) {
            navigator.popUntil(
              (route) => route.isFirst || route.settings is Page,
            );
          }
        }
      },
    );

    final isBusy =
        _saving || _replacing || _checkingCurrent || _confirmSheetOpen;

    return PopScope(
      canPop: !(_replacing || _checkingCurrent),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && mounted) {
          _clearCreatedNoticeIfNeeded();
        }
      },
      child: Scaffold(
        key: const Key('queue_codes_screen'),
        body: SafeArea(
          child: orgAsync.when(
            loading: () => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _CodesHeader(
                  title: messages.queueCodesTitle,
                  venueName: null,
                  queueName: null,
                  status: null,
                  onBack: _handleBack,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
                    child: TicketSkeleton(label: messages.queueCodesLoading),
                  ),
                ),
              ],
            ),
            error: (error, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _CodesHeader(
                  title: messages.queueCodesTitle,
                  venueName: null,
                  queueName: null,
                  status: null,
                  onBack: _handleBack,
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
                    child: TicketRetry(
                      key: const Key('queue_codes_error'),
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
              final streamQueue = data.queues
                  .where((q) => q.queueId == widget.queueId && !q.archived)
                  .firstOrNull;
              if (streamQueue == null) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _CodesHeader(
                      title: messages.queueCodesTitle,
                      venueName: null,
                      queueName: null,
                      status: null,
                      onBack: _handleBack,
                    ),
                    Expanded(child: widget.unavailableFallback),
                  ],
                );
              }
              final queue = _effectiveQueue(streamQueue);

              final venueName = BilingualName(
                arabic: data.organization.nameAr,
                english: data.organization.nameEn,
              ).resolveLocalized(messages);
              final queueName = BilingualName(
                arabic: queue.nameAr,
                english: queue.nameEn,
              ).resolveLocalized(messages);

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _CodesHeader(
                    title: messages.queueCodesTitle,
                    venueName: venueName,
                    queueName: queueName,
                    status: _unconfirmedReplacement ? null : queue.status,
                    onBack: (_replacing || _checkingCurrent)
                        ? null
                        : _handleBack,
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      key: const Key('queue_codes_body'),
                      padding: const EdgeInsets.all(
                        PaperPassMetrics.pageMargin,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: PaperPassMetrics.md,
                        children: [
                          if (guard.isOffline)
                            InfoNote(
                              key: const Key('queue_codes_offline_note'),
                              icon: Icons.cloud_off_outlined,
                              text: _unconfirmedReplacement
                                  ? messages.queueCodesOfflineUnconfirmedNote
                                  : messages.queueCodesOfflineNote,
                              warning: true,
                            ),
                          if (showCreatedNotice && _statusText == null)
                            InlineStatus(
                              key: const Key('queue_codes_created_notice'),
                              text: messages.queueCodesCreatedNotice,
                              isAlert: false,
                            ),
                          if (_unconfirmedReplacement)
                            _UncertainReplacementCard(
                              statusText: _statusText,
                              statusIsAlert: _statusIsAlert,
                              checking: _checkingCurrent,
                              canCheck: guard.canMutate && !_checkingCurrent,
                              onCheck: () =>
                                  _checkCurrentCodes(messages, format),
                            )
                          else ...[
                            if (_statusText != null)
                              InlineStatus(
                                key: const Key('queue_codes_status'),
                                text: _statusText!,
                                isAlert: _statusIsAlert,
                                isAnnounced: _statusAnnounced,
                              ),
                            if (_showReplacedReminder)
                              InfoNote(
                                key: const Key('queue_codes_replaced_reminder'),
                                icon: Icons.warning_amber_rounded,
                                warning: true,
                                text: messages.queueCodesReplacedReminder,
                              ),
                            if (_saving)
                              InlineStatus(
                                text: messages.queueCodesSavingQrStatus,
                                isAlert: false,
                                isAnnounced: false,
                              ),
                            if (_replacing)
                              InlineStatus(
                                text: messages.queueCodesReplacingStatus,
                                isAlert: false,
                                isAnnounced: false,
                              ),
                            _ActiveCodesCard(
                              queue: queue,
                              queueName: queueName,
                              copyEnabled: !isBusy,
                              onCopy: () =>
                                  _copyCode(queue.fallbackCode, messages),
                            ),
                            DawrPrimaryButton(
                              key: const Key('queue_codes_save_qr'),
                              label: messages.queueCodesSaveQrAction,
                              onPressed: !isBusy
                                  ? () => _saveQrImage(queue, messages)
                                  : null,
                            ),
                            if (widget.onOpenPoster != null)
                              DawrSecondaryButton(
                                key: const Key('queue_codes_open_poster'),
                                label: messages.queueCodesOpenPosterAction,
                                onPressed: !isBusy
                                    ? () {
                                        _clearCreatedNoticeIfNeeded();
                                        widget.onOpenPoster!();
                                      }
                                    : null,
                              ),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainer,
                                borderRadius: BorderRadius.circular(
                                  PaperPassMetrics.largeRadius,
                                ),
                                border: Border.all(
                                  color: scheme.outlineVariant,
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(
                                  PaperPassMetrics.md,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  spacing: PaperPassMetrics.sm,
                                  children: [
                                    Semantics(
                                      header: true,
                                      child: Text(
                                        messages.queueCodesReplaceHeading,
                                        style: theme.textTheme.titleMedium,
                                      ),
                                    ),
                                    Text(
                                      messages.queueCodesReplaceBody,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: scheme.onSurfaceVariant,
                                          ),
                                    ),
                                    DawrDestructiveButton(
                                      key: const Key('queue_codes_replace'),
                                      label: messages.queueCodesReplaceAction,
                                      onPressed: guard.canMutate && !isBusy
                                          ? () => _openReplaceSheet(
                                              context,
                                              queue,
                                              queueName,
                                            )
                                          : null,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            InfoNote(
                              icon: Icons.admin_panel_settings_outlined,
                              text: messages.queueCodesRoleNote,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _CodesHeader extends StatelessWidget {
  const _CodesHeader({
    required this.title,
    required this.venueName,
    required this.queueName,
    required this.status,
    required this.onBack,
  });

  final String title;
  final String? venueName;
  final String? queueName;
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
          BackButton(key: const Key('queue_codes_back'), onPressed: onBack),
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
                  if (venueName != null || queueName != null)
                    Text(
                      [?venueName, ?queueName].join(' · '),
                      key: const Key('queue_codes_context_name'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  if (status != null) ...[
                    const SizedBox(height: PaperPassMetrics.xs),
                    QueueStatusRibbon(status!, announce: false),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActiveCodesCard extends StatelessWidget {
  const _ActiveCodesCard({
    required this.queue,
    required this.queueName,
    required this.copyEnabled,
    required this.onCopy,
  });

  final QueueConfig queue;
  final String queueName;
  final bool copyEnabled;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.extension<PaperPassColors>()!;
    final pairs = formatQueueCodePairs(queue.fallbackCode);
    final letters = queueCodeCharacters(queue.fallbackCode);

    return DecoratedBox(
      key: const Key('queue_codes_active_card'),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(PaperPassMetrics.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: PaperPassMetrics.md,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: PaperPassMetrics.sm,
              runSpacing: PaperPassMetrics.xs,
              children: [
                Material(
                  color: colors.success,
                  borderRadius: const BorderRadius.all(
                    Radius.circular(PaperPassMetrics.fullRadius),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: PaperPassMetrics.sm,
                      vertical: PaperPassMetrics.xs,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: PaperPassMetrics.xs,
                      children: [
                        Icon(
                          Icons.check_circle_outline_rounded,
                          size: 16,
                          color: colors.onSuccess,
                        ),
                        Flexible(
                          child: Text(
                            messages.queueCodesActiveBadge,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSuccess,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: QueueQrView(
                  key: const Key('queue_codes_qr'),
                  qrUrl: queue.qrUrl,
                  semanticLabel: messages.queueCodesQrSemanticLabel(queueName),
                  size: 220,
                ),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              spacing: PaperPassMetrics.xs,
              children: [
                Text(
                  messages.queueCodesFallbackLabel,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Semantics(
                  key: const Key('queue_codes_semantics'),
                  label: messages.queueCodesReadAloudSemantic(
                    letters.join(', '),
                  ),
                  excludeSemantics: true,
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      pairs,
                      key: const Key('queue_codes_value'),
                      textAlign: TextAlign.center,
                      style: PaperPassTypography.identifier.copyWith(
                        fontSize: 32,
                        height: 1.2,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.5,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ),
                ExcludeSemantics(
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: PaperPassMetrics.xs,
                    children: [
                      Text(
                        messages.queueCodesReadAloudPrefix,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(
                          letters.join(' · '),
                          style: PaperPassTypography.identifier.copyWith(
                            fontSize: 14,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  messages.queueCodesNeverUseHint,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            DawrSecondaryButton(
              key: const Key('queue_codes_copy'),
              label: messages.queueCodesCopyAction,
              onPressed: copyEnabled ? onCopy : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _UncertainReplacementCard extends StatelessWidget {
  const _UncertainReplacementCard({
    required this.statusText,
    required this.statusIsAlert,
    required this.checking,
    required this.canCheck,
    required this.onCheck,
  });

  final String? statusText;
  final bool statusIsAlert;
  final bool checking;
  final bool canCheck;
  final VoidCallback onCheck;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.extension<PaperPassColors>()!;

    return Column(
      key: const Key('queue_codes_uncertain'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.warning,
            borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
          ),
          child: Padding(
            padding: const EdgeInsets.all(PaperPassMetrics.md),
            child: Semantics(
              role: SemanticsRole.alert,
              container: true,
              explicitChildNodes: true,
              child: Semantics(
                // When a follow-up check error is shown below, let that error
                // be the single live announcement instead of repeating this.
                liveRegion: statusText == null,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: PaperPassMetrics.sm,
                  children: [
                    Icon(Icons.warning_amber_rounded, color: colors.onWarning),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: PaperPassMetrics.xs,
                        children: [
                          Text(
                            messages.queueCodesUncertainTitle,
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: colors.onWarning,
                            ),
                          ),
                          Text(
                            messages.queueCodesUncertainBody,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onWarning,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (statusText != null)
          InlineStatus(
            key: const Key('queue_codes_check_status'),
            text: statusText!,
            isAlert: statusIsAlert,
          ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.all(PaperPassMetrics.lg),
            child: Column(
              spacing: PaperPassMetrics.sm,
              children: [
                Icon(
                  Icons.visibility_off_outlined,
                  size: 36,
                  color: scheme.onSurfaceVariant,
                ),
                Text(
                  messages.queueCodesHiddenPlaceholder,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (checking)
          InlineStatus(
            text: messages.queueCodesCheckingCurrentStatus,
            isAlert: false,
            isAnnounced: false,
          ),
        DawrPrimaryButton(
          key: const Key('queue_codes_check_current'),
          label: messages.queueCodesCheckCurrentAction,
          onPressed: canCheck ? onCheck : null,
        ),
        DawrSecondaryButton(
          key: const Key('queue_codes_save_qr'),
          label: messages.queueCodesSaveQrAction,
          onPressed: null,
        ),
        InfoNote(
          icon: Icons.lock_outline_rounded,
          text: messages.queueCodesSaveDisabledUnconfirmed,
        ),
        Text(
          messages.queueCodesNeverAutoRepeat,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _ReplaceConfirmSheet extends ConsumerWidget {
  const _ReplaceConfirmSheet({
    required this.queueName,
    required this.currentCode,
  });

  final String queueName;
  final String currentCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final format = PaperPassFormat(messages.localeName);
    final guard = ref.watch(offlineGuardProvider);

    return SafeArea(
      child: SingleChildScrollView(
        key: const Key('queue_codes_replace_sheet'),
        padding: const EdgeInsets.fromLTRB(
          PaperPassMetrics.pageMargin,
          PaperPassMetrics.xs,
          PaperPassMetrics.pageMargin,
          PaperPassMetrics.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: PaperPassMetrics.md,
          children: [
            Semantics(
              header: true,
              child: Text(
                messages.queueCodesReplaceConfirmTitle(queueName),
                style: theme.textTheme.headlineSmall,
              ),
            ),
            if (guard.isOffline)
              InfoNote(
                key: const Key('queue_codes_replace_sheet_offline'),
                icon: Icons.cloud_off_outlined,
                text: messages.queueCodesOfflineNote,
                warning: true,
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
                    _SheetFact(
                      icon: Icons.block_rounded,
                      text: messages.queueCodesReplaceStopWorking(
                        format.identifier(currentCode),
                      ),
                    ),
                    _SheetFact(
                      icon: Icons.confirmation_number_outlined,
                      text: messages.queueCodesReplaceKeepTickets,
                    ),
                    _SheetFact(
                      icon: Icons.print_outlined,
                      text: messages.queueCodesReplacePrintReminder,
                    ),
                  ],
                ),
              ),
            ),
            DawrDestructiveButton(
              key: const Key('queue_codes_replace_confirm'),
              label: messages.queueCodesReplaceConfirmAction,
              onPressed: guard.canMutate
                  ? () => Navigator.of(context).pop(true)
                  : null,
            ),
            DawrSecondaryButton(
              key: const Key('queue_codes_replace_cancel'),
              label: messages.queueCodesReplaceCancelAction,
              onPressed: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetFact extends StatelessWidget {
  const _SheetFact({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: PaperPassMetrics.sm,
      children: [
        Icon(icon, size: 20, color: scheme.onSurface),
        Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
      ],
    );
  }
}
