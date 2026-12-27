import 'dart:async';
import 'dart:typed_data';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/features/organization/presentation/organization_providers.dart';
import 'package:dawr/features/organization/presentation/queue_poster_renderer.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Signature of the inputs rendered on the bilingual poster so any live code
/// or name change invalidates cached export bytes and temporary share files.
typedef _PosterSignature = ({
  String? orgNameAr,
  String? orgNameEn,
  String? queueNameAr,
  String? queueNameEn,
  String qrUrl,
  String fallbackCode,
});

/// Admin and assigned-Staff screen for previewing, saving, and sharing a
/// Queue's bilingual A4 door poster (R-07, AD-15).
///
/// The poster sheet itself is always rendered light, Arabic-first, and at a
/// fixed 620 × 877 logical size captured at 4× (2480 × 3508 px) so exported
/// PNGs and A4 PDFs are identical regardless of app language, appearance, or
/// text size. Direct printing is intentionally omitted.
class QueuePosterScreen extends ConsumerStatefulWidget {
  const QueuePosterScreen({
    required this.orgId,
    required this.queueId,
    required this.onBack,
    required this.unavailableFallback,
    this.isStaff = false,
    this.assignedQueueIds,
    this.onOpenCodes,
    this.capturePng,
    this.buildPdf,
    super.key,
  });

  final String orgId;
  final String queueId;
  final VoidCallback onBack;
  final Widget unavailableFallback;
  final bool isStaff;

  /// When provided for Staff, restricts access strictly to these Queue IDs.
  final List<String>? assignedQueueIds;

  /// Optional Admin-only callback back to the Queue codes screen. Always null
  /// for Staff so they never reach raw QR save or Replace codes.
  final VoidCallback? onOpenCodes;

  /// Optional test hook overriding `RepaintBoundary` capture.
  final Future<Uint8List> Function(RenderRepaintBoundary boundary)? capturePng;

  /// Optional test hook overriding PDF wrapping.
  final Future<Uint8List> Function(Uint8List pngBytes)? buildPdf;

  @override
  ConsumerState<QueuePosterScreen> createState() => _QueuePosterScreenState();
}

class _QueuePosterScreenState extends ConsumerState<QueuePosterScreen> {
  final _posterBoundaryKey = GlobalKey();
  FileExportAdapter? _exportAdapter;

  QueuePosterFormat _format = QueuePosterFormat.pdf;
  bool _working = false;
  bool _generateFailed = false;
  String? _statusText;
  bool _statusIsAlert = false;
  bool _statusAnnounced = true;

  _PosterSignature? _lastSignature;
  _PosterSignature? _cachedSignature;
  Uint8List? _cachedPng;
  Uint8List? _cachedPdf;
  int _exportGeneration = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _exportAdapter = ref.read(fileExportAdapterProvider);
  }

  @override
  void didUpdateWidget(QueuePosterScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orgId != widget.orgId ||
        oldWidget.queueId != widget.queueId) {
      _resetForQueue();
    }
  }

  void _resetForQueue() {
    _exportGeneration++;
    _working = false;
    _generateFailed = false;
    _statusText = null;
    _statusIsAlert = false;
    _statusAnnounced = true;
    _lastSignature = null;
    _clearCacheAndTempFiles();
  }

  void _clearCacheAndTempFiles() {
    _cachedSignature = null;
    _cachedPng = null;
    _cachedPdf = null;
    unawaited(_exportAdapter?.deleteTemporaryFiles());
  }

  @override
  void dispose() {
    _cachedPng = null;
    _cachedPdf = null;
    unawaited(_exportAdapter?.deleteTemporaryFiles());
    super.dispose();
  }

  bool _isQueueAuthorized(QueueConfig queue) {
    if (queue.archived) return false;
    final assigned = widget.assignedQueueIds;
    if (assigned != null && !assigned.contains(queue.queueId)) {
      return false;
    }
    return true;
  }

  bool _hasValidCodePair(QueueConfig queue) {
    final code = queue.fallbackCode;
    final qrUrl = queue.qrUrl.trim();
    if (!isQueueCode(code) || qrUrl.isEmpty) return false;
    return QrValidator.validate(
      data: qrUrl,
      version: QrVersions.auto,
      errorCorrectionLevel: QrErrorCorrectLevel.M,
    ).isValid;
  }

  _PosterSignature _signatureFor(Organization org, QueueConfig queue) => (
    orgNameAr: org.nameAr,
    orgNameEn: org.nameEn,
    queueNameAr: queue.nameAr,
    queueNameEn: queue.nameEn,
    qrUrl: queue.qrUrl,
    fallbackCode: queue.fallbackCode,
  );

  void _setStatus(String text, {bool isAlert = false, bool announced = true}) {
    setState(() {
      _statusText = text;
      _statusIsAlert = isAlert;
      _statusAnnounced = announced;
    });
  }

  void _handleSignatureChange(
    _PosterSignature next,
    AppLocalizations messages,
    PaperPassFormat format,
  ) {
    final previous = _lastSignature;
    _lastSignature = next;
    if (previous == null || previous == next) return;

    _exportGeneration++;
    _working = false;
    _clearCacheAndTempFiles();
    _generateFailed = false;
    _statusIsAlert = false;
    _statusAnnounced = true;
    _statusText = previous.fallbackCode != next.fallbackCode
        ? messages.posterCodeChangedStatus(format.identifier(next.fallbackCode))
        : messages.posterDetailsChangedStatus;
  }

  QueueConfig _effectiveQueue(QueueConfig streamQueue) =>
      applyConfirmedCodeOverride(
        streamQueue,
        ref.read(confirmedCodeOverridesProvider)[widget.queueId],
      );

  Future<Uint8List?> _ensureExportBytes({
    required _PosterSignature signature,
    required QueuePosterFormat exportFormat,
    required int generation,
  }) async {
    if (_cachedSignature != signature) {
      _cachedSignature = signature;
      _cachedPng = null;
      _cachedPdf = null;
    }
    var png = _cachedPng;
    if (png == null) {
      final renderObject = _posterBoundaryKey.currentContext
          ?.findRenderObject();
      if (renderObject is! RenderRepaintBoundary) {
        throw StateError('Poster boundary is not ready');
      }
      png = await (widget.capturePng ?? capturePosterPngBytes)(renderObject);
      if (!mounted ||
          generation != _exportGeneration ||
          _lastSignature != signature) {
        return null;
      }
      _cachedPng = png;
    }

    if (exportFormat == QueuePosterFormat.png) {
      return png;
    }

    var pdf = _cachedPdf;
    if (pdf == null) {
      pdf = await (widget.buildPdf ?? wrapPosterPngInA4PdfInBackground)(png);
      if (!mounted ||
          generation != _exportGeneration ||
          _lastSignature != signature) {
        return null;
      }
      _cachedPdf = pdf;
    }
    return pdf;
  }

  Future<void> _savePoster(
    Organization org,
    QueueConfig queue,
    AppLocalizations messages,
  ) async {
    if (_working ||
        !_hasValidCodePair(queue) ||
        !ref.read(offlineGuardProvider).canMutate) {
      return;
    }
    final format = _format;
    final signature = _signatureFor(org, queue);
    final generation = ++_exportGeneration;
    setState(() {
      _working = true;
      _generateFailed = false;
      _statusText = null;
    });

    final Uint8List? bytes;
    try {
      bytes = await _ensureExportBytes(
        signature: signature,
        exportFormat: format,
        generation: generation,
      );
    } on Object {
      if (!mounted || generation != _exportGeneration) return;
      setState(() {
        _working = false;
        _generateFailed = true;
        _statusText = messages.posterGenerateFailedStatus;
        _statusIsAlert = true;
        _statusAnnounced = true;
      });
      return;
    }

    if (!mounted || generation != _exportGeneration || bytes == null) {
      if (mounted && generation == _exportGeneration) {
        setState(() => _working = false);
      }
      return;
    }

    if (!ref.read(offlineGuardProvider).canMutate) {
      setState(() {
        _working = false;
        _statusText = messages.posterOfflineNote;
        _statusIsAlert = false;
        _statusAnnounced = true;
      });
      return;
    }

    final mimeType = format == QueuePosterFormat.pdf
        ? 'application/pdf'
        : 'image/png';
    final fileName = queuePosterFileName(queue.prefix, format);

    final outcome = await ref
        .read(fileExportAdapterProvider)
        .saveFile(
          bytes: bytes,
          fileName: fileName,
          mimeType: mimeType,
          dialogTitle: messages.posterSaveDialogTitle,
        );
    if (!mounted) return;
    if (generation != _exportGeneration) {
      if (outcome == FileSaveOutcome.saved) {
        _setStatus(messages.posterSavedOutdatedStatus, isAlert: true);
      }
      return;
    }
    setState(() => _working = false);
    switch (outcome) {
      case FileSaveOutcome.saved:
        _setStatus(
          format == QueuePosterFormat.pdf
              ? messages.posterSavedPdfStatus
              : messages.posterSavedPngStatus,
        );
      case FileSaveOutcome.canceled:
        _setStatus(messages.posterSaveCanceledStatus);
      case FileSaveOutcome.failed:
        _setStatus(messages.posterSaveFailedStatus, isAlert: true);
    }
  }

  Future<void> _sharePoster(
    Organization org,
    QueueConfig queue,
    AppLocalizations messages,
  ) async {
    if (_working ||
        !_hasValidCodePair(queue) ||
        !ref.read(offlineGuardProvider).canMutate) {
      return;
    }
    final format = _format;
    final signature = _signatureFor(org, queue);
    final generation = ++_exportGeneration;
    setState(() {
      _working = true;
      _generateFailed = false;
      _statusText = null;
    });

    final Uint8List? bytes;
    try {
      bytes = await _ensureExportBytes(
        signature: signature,
        exportFormat: format,
        generation: generation,
      );
    } on Object {
      if (!mounted || generation != _exportGeneration) return;
      setState(() {
        _working = false;
        _generateFailed = true;
        _statusText = messages.posterGenerateFailedStatus;
        _statusIsAlert = true;
        _statusAnnounced = true;
      });
      return;
    }

    if (!mounted || generation != _exportGeneration || bytes == null) {
      if (mounted && generation == _exportGeneration) {
        setState(() => _working = false);
      }
      return;
    }

    if (!ref.read(offlineGuardProvider).canMutate) {
      setState(() {
        _working = false;
        _statusText = messages.posterOfflineNote;
        _statusIsAlert = false;
        _statusAnnounced = true;
      });
      return;
    }

    final mimeType = format == QueuePosterFormat.pdf
        ? 'application/pdf'
        : 'image/png';
    final fileName = queuePosterFileName(queue.prefix, format);

    final outcome = await ref
        .read(fileExportAdapterProvider)
        .share(
          bytes: bytes,
          fileName: fileName,
          mimeType: mimeType,
          title: messages.posterTitle,
        );
    if (!mounted) return;
    if (generation != _exportGeneration) {
      switch (outcome) {
        case ShareOutcome.shared:
          _setStatus(messages.posterSharedOutdatedStatus, isAlert: true);
        case ShareOutcome.unknown:
          _setStatus(messages.posterShareUnknownOutdatedStatus, isAlert: true);
        case ShareOutcome.dismissed:
        case ShareOutcome.failed:
          break;
      }
      return;
    }
    setState(() => _working = false);
    switch (outcome) {
      case ShareOutcome.shared:
        _setStatus(messages.posterSharedStatus);
      case ShareOutcome.dismissed:
        _setStatus(messages.posterShareCanceledStatus);
      case ShareOutcome.unknown:
        // Report only what is known when the platform cannot confirm delivery.
        _setStatus(messages.posterShareUnknownStatus);
      case ShareOutcome.failed:
        _setStatus(messages.posterShareFailedStatus, isAlert: true);
    }
  }

  Future<void> _retryGenerate(
    Organization org,
    QueueConfig queue,
    AppLocalizations messages,
  ) async {
    if (_working ||
        !_hasValidCodePair(queue) ||
        !ref.read(offlineGuardProvider).canMutate) {
      return;
    }
    final signature = _signatureFor(org, queue);
    final generation = ++_exportGeneration;
    setState(() {
      _working = true;
      _generateFailed = false;
      _statusText = null;
    });
    try {
      final bytes = await _ensureExportBytes(
        signature: signature,
        exportFormat: _format,
        generation: generation,
      );
      if (!mounted || generation != _exportGeneration || bytes == null) {
        if (mounted && generation == _exportGeneration) {
          setState(() => _working = false);
        }
        return;
      }
      setState(() => _working = false);
    } on Object {
      if (!mounted || generation != _exportGeneration) return;
      setState(() {
        _working = false;
        _generateFailed = true;
        _statusText = messages.posterGenerateFailedStatus;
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
    final colors = theme.extension<PaperPassColors>()!;
    final format = PaperPassFormat(messages.localeName);
    final guard = ref.watch(offlineGuardProvider);
    final orgAsync = ref.watch(organizationAndQueuesProvider(widget.orgId));
    ref.watch(
      confirmedCodeOverridesProvider.select((map) => map[widget.queueId]),
    );

    // Track live code and name updates so cached files are dropped immediately
    // and the proof rebuilds automatically when anything changes on another
    // device. Also drop any shared confirmed-code override once the live
    // stream catches up or advances past it.
    ref.listen<AsyncValue<OrganizationAndQueues>>(
      organizationAndQueuesProvider(widget.orgId),
      (_, next) {
        if (next case AsyncData(:final value)) {
          final streamQueue = value.queues
              .where(
                (q) => q.queueId == widget.queueId && _isQueueAuthorized(q),
              )
              .firstOrNull;
          final override = ref.read(
            confirmedCodeOverridesProvider,
          )[widget.queueId];
          if (override != null &&
              (streamQueue == null || !override.supersedes(streamQueue))) {
            ref
                .read(confirmedCodeOverridesProvider.notifier)
                .clear(widget.queueId);
          }
          if (streamQueue == null) {
            if (_lastSignature != null) {
              _resetForQueue();
              if (mounted) setState(() {});
            }
            return;
          }
          final liveQueue = _effectiveQueue(streamQueue);
          if (!_hasValidCodePair(liveQueue)) {
            _lastSignature = null;
            _clearCacheAndTempFiles();
            return;
          }
          final sig = _signatureFor(value.organization, liveQueue);
          if (_lastSignature != null && _lastSignature != sig && mounted) {
            setState(() => _handleSignatureChange(sig, messages, format));
          } else {
            _lastSignature = sig;
          }
        }
      },
    );

    return Scaffold(
      key: const Key('poster_screen'),
      body: SafeArea(
        child: orgAsync.when(
          loading: () => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _PosterHeader(
                title: messages.posterTitle,
                contextLine: null,
                roleBadge: widget.isStaff
                    ? messages.staffRoleBadge
                    : messages.adminRoleBadge,
                onBack: widget.onBack,
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
                  child: TicketSkeleton(
                    key: const Key('poster_loading'),
                    label: messages.posterLoading,
                  ),
                ),
              ),
            ],
          ),
          error: (error, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _PosterHeader(
                title: messages.posterTitle,
                contextLine: null,
                roleBadge: widget.isStaff
                    ? messages.staffRoleBadge
                    : messages.adminRoleBadge,
                onBack: widget.onBack,
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
                  child: TicketRetry(
                    key: const Key('poster_error'),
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
                .where(
                  (q) => q.queueId == widget.queueId && _isQueueAuthorized(q),
                )
                .firstOrNull;
            if (streamQueue == null) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _PosterHeader(
                    title: messages.posterTitle,
                    contextLine: null,
                    roleBadge: widget.isStaff
                        ? messages.staffRoleBadge
                        : messages.adminRoleBadge,
                    onBack: widget.onBack,
                  ),
                  Expanded(child: widget.unavailableFallback),
                ],
              );
            }

            final queue = _effectiveQueue(streamQueue);
            final org = data.organization;
            final venueLabel = BilingualName(
              arabic: org.nameAr,
              english: org.nameEn,
            ).resolveLocalized(messages);
            final queueLabel = BilingualName(
              arabic: queue.nameAr,
              english: queue.nameEn,
            ).resolveLocalized(messages);
            final hasValidCode = _hasValidCodePair(queue);
            if (hasValidCode && _lastSignature == null) {
              _lastSignature = _signatureFor(org, queue);
            }

            if (!hasValidCode) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _PosterHeader(
                    title: messages.posterTitle,
                    contextLine: '$queueLabel · $venueLabel',
                    roleBadge: widget.isStaff
                        ? messages.staffRoleBadge
                        : messages.adminRoleBadge,
                    onBack: widget.onBack,
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      key: const Key('poster_empty'),
                      padding: const EdgeInsets.all(
                        PaperPassMetrics.pageMargin,
                      ),
                      child: TicketMessageState(
                        icon: Icons.qr_code_2_rounded,
                        title: messages.posterEmptyTitle,
                        body: messages.posterEmptyBody,
                        actions: [
                          if (!widget.isStaff && widget.onOpenCodes != null)
                            DawrPrimaryButton(
                              key: const Key('poster_return_to_codes'),
                              label: messages.posterReturnToCodesAction,
                              onPressed: widget.onOpenCodes,
                            ),
                        ],
                        announce: false,
                      ),
                    ),
                  ),
                ],
              );
            }

            final canExport = guard.canMutate && !_working;
            final posterNames = [
              ...resolvePosterNameLines(
                nameAr: org.nameAr,
                nameEn: org.nameEn,
              ).map((e) => e.text),
              ...resolvePosterNameLines(
                nameAr: queue.nameAr,
                nameEn: queue.nameEn,
              ).map((e) => e.text),
            ].join(', ');
            final letters = queueCodeCharacters(queue.fallbackCode).join(', ');

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _PosterHeader(
                  title: messages.posterTitle,
                  contextLine: '$queueLabel · $venueLabel',
                  roleBadge: widget.isStaff
                      ? messages.staffRoleBadge
                      : messages.adminRoleBadge,
                  onBack: widget.onBack,
                ),
                Expanded(
                  child: SingleChildScrollView(
                    key: const Key('poster_body'),
                    padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: PaperPassMetrics.md,
                          children: [
                            if (guard.isOffline)
                              InfoNote(
                                key: const Key('poster_offline_note'),
                                icon: Icons.cloud_off_outlined,
                                text: messages.posterOfflineNote,
                                warning: true,
                              )
                            else if (!guard.canMutate)
                              InfoNote(
                                key: const Key('poster_unconfirmed_note'),
                                icon: guard.readFailed
                                    ? Icons.error_outline_rounded
                                    : Icons.sync_rounded,
                                text: guard.readFailed
                                    ? messages.posterCheckFailedNote
                                    : messages.posterCheckingLiveNote,
                                warning: guard.readFailed,
                              )
                            else
                              Wrap(
                                spacing: PaperPassMetrics.sm,
                                runSpacing: PaperPassMetrics.xs,
                                children: [
                                  Material(
                                    color: colors.success,
                                    borderRadius: const BorderRadius.all(
                                      Radius.circular(
                                        PaperPassMetrics.fullRadius,
                                      ),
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
                                              messages.posterLiveCheckedBadge,
                                              style: theme.textTheme.labelSmall
                                                  ?.copyWith(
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
                            if (widget.isStaff)
                              InfoNote(
                                key: const Key('poster_staff_note'),
                                icon: Icons.info_outline_rounded,
                                text: messages.posterStaffNote,
                              ),
                            if (_statusText != null)
                              InlineStatus(
                                key: const Key('poster_status'),
                                text: _statusText!,
                                isAlert: _statusIsAlert,
                                isAnnounced: _statusAnnounced,
                              ),
                            if (_working)
                              InlineStatus(
                                text: messages.posterGeneratingStatus,
                                isAlert: false,
                                isAnnounced: false,
                              ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              spacing: PaperPassMetrics.sm,
                              children: [
                                Text(
                                  messages.posterProofLabel,
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                Semantics(
                                  key: const Key('poster_proof_semantics'),
                                  image: true,
                                  label: messages.posterPreviewSemanticLabel(
                                    posterNames,
                                    letters,
                                  ),
                                  excludeSemantics: true,
                                  child: DecoratedBox(
                                    key: const Key('poster_proof_card'),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(
                                        PaperPassMetrics.mediumPlusRadius,
                                      ),
                                      border: Border.all(
                                        color: scheme.outlineVariant,
                                      ),
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(
                                        PaperPassMetrics.mediumPlusRadius,
                                      ),
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 320,
                                        ),
                                        child: FittedBox(
                                          fit: BoxFit.contain,
                                          child: RepaintBoundary(
                                            key: _posterBoundaryKey,
                                            child: QueuePosterSheet(
                                              orgNameAr: org.nameAr,
                                              orgNameEn: org.nameEn,
                                              queueNameAr: queue.nameAr,
                                              queueNameEn: queue.nameEn,
                                              qrUrl: queue.qrUrl,
                                              fallbackCode: queue.fallbackCode,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            _PosterFormatSelector(
                              selected: _format,
                              enabled: !_working,
                              onChanged: (next) {
                                if (_format != next) {
                                  setState(() => _format = next);
                                }
                              },
                            ),
                            if (_generateFailed)
                              DawrSecondaryButton(
                                key: const Key('poster_retry_generate'),
                                label: messages.posterRetryGenerateAction,
                                onPressed: canExport
                                    ? () => _retryGenerate(org, queue, messages)
                                    : null,
                              ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: PaperPassMetrics.sm,
                              children: [
                                DawrPrimaryButton(
                                  key: const Key('poster_save'),
                                  label: messages.posterSaveAction,
                                  onPressed: canExport
                                      ? () => _savePoster(org, queue, messages)
                                      : null,
                                ),
                                DawrSecondaryButton(
                                  key: const Key('poster_share'),
                                  label: messages.posterShareAction,
                                  onPressed: canExport
                                      ? () => _sharePoster(org, queue, messages)
                                      : null,
                                ),
                              ],
                            ),
                            Text(
                              messages.posterPrivacyNote,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _PosterHeader extends StatelessWidget {
  const _PosterHeader({
    required this.title,
    required this.contextLine,
    required this.roleBadge,
    required this.onBack,
  });

  final String title;
  final String? contextLine;
  final String roleBadge;
  final VoidCallback onBack;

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
          BackButton(key: const Key('poster_back'), onPressed: onBack),
          DawrLogo(size: 32, semanticLabel: messages.logoLabel),
          const SizedBox(width: PaperPassMetrics.sm),
          Expanded(
            child: Padding(
              padding: const EdgeInsetsDirectional.only(
                end: PaperPassMetrics.sm,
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
                  if (contextLine != null)
                    Text(
                      contextLine!,
                      key: const Key('poster_context_name'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(
              end: PaperPassMetrics.pageMargin,
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: PaperPassMetrics.sm,
                vertical: PaperPassMetrics.xs,
              ),
              decoration: BoxDecoration(
                color: scheme.surfaceContainer,
                borderRadius: const BorderRadius.all(
                  Radius.circular(PaperPassMetrics.fullRadius),
                ),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Text(roleBadge, style: theme.textTheme.labelSmall),
            ),
          ),
        ],
      ),
    );
  }
}

class _PosterFormatSelector extends StatelessWidget {
  const _PosterFormatSelector({
    required this.selected,
    required this.enabled,
    required this.onChanged,
  });

  final QueuePosterFormat selected;
  final bool enabled;
  final ValueChanged<QueuePosterFormat> onChanged;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Semantics(
      container: true,
      label: messages.posterFormatLabel,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(PaperPassMetrics.largeRadius),
          border: Border.all(color: scheme.outline),
        ),
        child: Padding(
          padding: const EdgeInsets.all(PaperPassMetrics.xs),
          child: Row(
            spacing: PaperPassMetrics.xs,
            children: [
              Expanded(
                child: _FormatOption(
                  key: const Key('poster_format_png'),
                  label: messages.posterFormatPng,
                  selected: selected == QueuePosterFormat.png,
                  enabled: enabled,
                  onTap: () => onChanged(QueuePosterFormat.png),
                ),
              ),
              Expanded(
                child: _FormatOption(
                  key: const Key('poster_format_pdf'),
                  label: messages.posterFormatPdf,
                  selected: selected == QueuePosterFormat.pdf,
                  enabled: enabled,
                  onTap: () => onChanged(QueuePosterFormat.pdf),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FormatOption extends StatelessWidget {
  const _FormatOption({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: true,
      inMutuallyExclusiveGroup: true,
      selected: selected,
      enabled: enabled,
      child: Material(
        color: selected ? scheme.surface : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            PaperPassMetrics.mediumPlusRadius,
          ),
          side: selected ? BorderSide(color: scheme.outline) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: PaperPassMetrics.minimumTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: PaperPassMetrics.sm,
                vertical: PaperPassMetrics.xs,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: PaperPassMetrics.xs,
                children: [
                  if (selected)
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w600,
                        color: selected
                            ? scheme.onSurface
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
