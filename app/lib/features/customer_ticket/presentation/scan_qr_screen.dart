import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum _ScanView {
  checking,
  intro,
  opening,
  active,
  denied,
  unavailable,
  error,
  invalid,
  captured,
}

/// Scans a desk QR sign and hands valid Dawr URLs straight to the preview
/// (R-06, R-08, API-15). Nothing invalid or repeated triggers a lookup.
class ScanQrScreen extends ConsumerStatefulWidget {
  const ScanQrScreen({
    required this.onBack,
    required this.onEnterCode,
    required this.onValidScan,
    super.key,
  });

  final VoidCallback onBack;
  final VoidCallback onEnterCode;
  final ValueChanged<String> onValidScan;

  @override
  ConsumerState<ScanQrScreen> createState() => _ScanQrScreenState();
}

class _ScanQrScreenState extends ConsumerState<ScanQrScreen> {
  QrScannerAdapter? _scanner;
  StreamSubscription<QrScannerState>? _stateSub;
  StreamSubscription<String>? _payloadSub;
  Future<void>? _stopFuture;
  late final AppLifecycleListener _lifecycle;

  _ScanView _view = _ScanView.checking;
  bool _handled = false;
  bool _backgrounded = false;
  bool _requestingPermission = false;
  bool _settingsFailed = false;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onInactive: _handleBackground,
      onHide: _handleBackground,
      onPause: _handleBackground,
      onResume: _handleResume,
    );
    unawaited(_checkPermission(initial: true));
  }

  @override
  void dispose() {
    _revision++;
    _lifecycle.dispose();
    final stateSub = _stateSub;
    final payloadSub = _payloadSub;
    final scanner = _scanner;
    final pendingStop = _stopFuture;
    _stateSub = null;
    _payloadSub = null;
    _scanner = null;
    _stopFuture = null;
    if (stateSub != null) unawaited(stateSub.cancel());
    if (payloadSub != null) unawaited(payloadSub.cancel());
    if (scanner != null) {
      final stop =
          pendingStop ??
          (scanner.state == QrScannerState.stopped ? null : scanner.stop());
      if (stop == null) {
        unawaited(scanner.dispose());
      } else {
        unawaited(_stopThenDispose(stop, scanner));
      }
    }
    super.dispose();
  }

  static Future<void> _stopThenDispose(
    Future<void> stop,
    QrScannerAdapter scanner,
  ) async {
    try {
      await stop;
    } catch (_) {
      // Still release the scanner even if stopping failed.
    } finally {
      await scanner.dispose();
    }
  }

  void _handleBackground() {
    if (_backgrounded) return;
    _backgrounded = true;
    _revision++;
    unawaited(_stopScanner());
    if (mounted) {
      setState(() {
        if (_view == _ScanView.active) {
          _view = _ScanView.opening;
        }
      });
    }
  }

  void _handleResume() {
    _backgrounded = false;
    if (_requestingPermission ||
        _view == _ScanView.captured ||
        _view == _ScanView.invalid ||
        _view == _ScanView.error) {
      return;
    }
    unawaited(_checkPermission(initial: false));
  }

  Future<void> _checkPermission({required bool initial}) async {
    final revision = ++_revision;
    CameraAccess access;
    try {
      access = await ref.read(cameraPermissionProvider).readStatus();
    } catch (_) {
      access = CameraAccess.unavailable;
    }
    if (!mounted || revision != _revision || _backgrounded) return;

    switch (access) {
      case CameraAccess.granted:
        await _startScanning();
      case CameraAccess.unavailable:
        await _stopScanner();
        if (mounted && revision == _revision) {
          setState(() => _view = _ScanView.unavailable);
        }
      case CameraAccess.denied || CameraAccess.permanentlyDenied:
        await _stopScanner();
        if (!mounted || revision != _revision) return;
        setState(() {
          _view =
              initial || _view == _ScanView.checking || _view == _ScanView.intro
              ? _ScanView.intro
              : _ScanView.denied;
        });
    }
  }

  Future<void> _allowCamera() async {
    if (_requestingPermission) return;
    _revision++;
    setState(() {
      _requestingPermission = true;
      _settingsFailed = false;
    });
    CameraAccess result;
    try {
      result = await ref.read(cameraPermissionProvider).request();
    } catch (_) {
      result = CameraAccess.unavailable;
    }
    if (!mounted) return;
    _requestingPermission = false;
    _revision++;
    switch (result) {
      case CameraAccess.granted:
        if (!_backgrounded) {
          await _startScanning();
        } else {
          setState(() => _view = _ScanView.opening);
        }
      case CameraAccess.unavailable:
        setState(() => _view = _ScanView.unavailable);
      case CameraAccess.denied || CameraAccess.permanentlyDenied:
        setState(() => _view = _ScanView.denied);
    }
  }

  Future<void> _openSettings() async {
    setState(() => _settingsFailed = false);
    final opened = await ref
        .read(deviceSettingsOpenerProvider)
        .openAppSettings();
    if (mounted) setState(() => _settingsFailed = !opened);
  }

  QrScannerAdapter _ensureScanner() {
    final existing = _scanner;
    if (existing != null) return existing;
    final created = ref.read(qrScannerFactoryProvider)();
    _scanner = created;
    _stateSub = created.watchState().listen(_onScannerState);
    _payloadSub = created.watchPayloads().listen(_onPayload);
    return created;
  }

  void _onScannerState(QrScannerState state) {
    if (!mounted || _handled || _backgrounded) return;
    switch (state) {
      case QrScannerState.starting:
        if (_view != _ScanView.opening) {
          setState(() => _view = _ScanView.opening);
        }
      case QrScannerState.active:
        if (_view != _ScanView.active) {
          setState(() => _view = _ScanView.active);
        }
      case QrScannerState.permissionDenied:
        unawaited(_stopScanner());
        setState(() => _view = _ScanView.denied);
      case QrScannerState.unavailable:
        unawaited(_stopScanner());
        setState(() => _view = _ScanView.unavailable);
      case QrScannerState.error:
        unawaited(_stopScanner());
        setState(() => _view = _ScanView.error);
      case QrScannerState.stopped:
        break;
    }
  }

  void _onPayload(String raw) {
    if (!mounted || _handled || _backgrounded) return;
    if (_view != _ScanView.opening && _view != _ScanView.active) return;

    // Lock synchronously so repeated frames of the same QR never trigger more
    // than one action or lookup.
    _handled = true;
    unawaited(_stopScanner());

    final validUrl = parseDeskQrUrl(raw, origin: AppIdentity.hostingOrigin);
    if (validUrl == null) {
      setState(() => _view = _ScanView.invalid);
      return;
    }

    setState(() => _view = _ScanView.captured);
    if (ModalRoute.of(context)?.isCurrent ?? true) {
      widget.onValidScan(validUrl);
    }
  }

  Future<void> _startScanning() async {
    if (!mounted || _backgrounded) return;
    final revision = _revision;
    _handled = false;
    _settingsFailed = false;
    _stopFuture = null;
    final scanner = _ensureScanner();
    setState(() => _view = _ScanView.opening);
    // Wait one frame so the preview surface is mounted before `start()`.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || revision != _revision || _handled || _backgrounded) return;
    if (_view != _ScanView.opening && _view != _ScanView.active) return;
    await scanner.start();
  }

  Future<void> _retryScan() async {
    _handled = false;
    await _checkPermission(initial: false);
  }

  Future<void> _stopScanner() {
    final scanner = _scanner;
    if (scanner == null) return Future<void>.value();
    if (scanner.state == QrScannerState.stopped) {
      return _stopFuture ?? Future<void>.value();
    }
    final future = scanner.stop();
    _stopFuture = future;
    return future.whenComplete(() {
      if (identical(_stopFuture, future)) _stopFuture = null;
    });
  }

  void _leave(VoidCallback action) {
    _handled = true;
    unawaited(_stopScanner());
    action();
  }

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final scanner = _scanner;
    final showScanner =
        scanner != null &&
        (_view == _ScanView.opening || _view == _ScanView.active);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave(widget.onBack);
      },
      child: Scaffold(
        key: const Key('scan_qr_screen'),
        appBar: AppBar(
          leading: BackButton(onPressed: () => _leave(widget.onBack)),
          title: Text(messages.scanQrTitle),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
            child: switch (_view) {
              _ScanView.checking => const SizedBox.shrink(),
              _ScanView.intro => TicketMessageState(
                key: const ValueKey('scan_intro'),
                icon: Icons.photo_camera_outlined,
                title: messages.scanCameraIntroTitle,
                body: messages.scanCameraIntroBody,
                announce: false,
                actions: [
                  DawrPrimaryButton(
                    label: messages.scanAllowCameraAction,
                    onPressed: _requestingPermission ? null : _allowCamera,
                  ),
                  DawrSecondaryButton(
                    label: messages.enterCodeAction,
                    onPressed: () => _leave(widget.onEnterCode),
                  ),
                ],
              ),
              _ScanView.opening ||
              _ScanView.active when showScanner => _ViewfinderBody(
                scanner: scanner,
                active: _view == _ScanView.active && !_backgrounded,
                onEnterCode: () => _leave(widget.onEnterCode),
              ),
              _ScanView.opening || _ScanView.active => const SizedBox.shrink(),
              _ScanView.denied => TicketMessageState(
                key: const ValueKey('scan_denied'),
                icon: Icons.videocam_off_outlined,
                title: messages.scanCameraDeniedTitle,
                body: messages.scanCameraDeniedBody,
                announce: !_settingsFailed,
                actions: [
                  DawrPrimaryButton(
                    label: messages.enterCodeAction,
                    onPressed: () => _leave(widget.onEnterCode),
                  ),
                  DawrSecondaryButton(
                    label: messages.alertsDeviceSettingsAction,
                    onPressed: _openSettings,
                  ),
                  if (_settingsFailed)
                    InlineStatus(
                      text: messages.alertsSettingsFailed,
                      isAlert: true,
                    ),
                ],
              ),
              _ScanView.unavailable => TicketMessageState(
                key: const ValueKey('scan_unavailable'),
                icon: Icons.no_photography_outlined,
                title: messages.scanCameraUnavailableTitle,
                body: messages.scanCameraUnavailableBody,
                actions: [
                  DawrPrimaryButton(
                    label: messages.enterCodeAction,
                    onPressed: () => _leave(widget.onEnterCode),
                  ),
                ],
              ),
              _ScanView.error => TicketMessageState(
                key: const ValueKey('scan_error'),
                icon: Icons.error_outline,
                title: messages.scanCameraErrorTitle,
                body: messages.scanCameraErrorBody,
                actions: [
                  DawrPrimaryButton(
                    label: messages.scanRetryAction,
                    onPressed: () => unawaited(_retryScan()),
                  ),
                  DawrSecondaryButton(
                    label: messages.enterCodeAction,
                    onPressed: () => _leave(widget.onEnterCode),
                  ),
                ],
              ),
              _ScanView.invalid => TicketMessageState(
                key: const ValueKey('scan_invalid'),
                icon: Icons.qr_code_2,
                title: messages.scanInvalidTitle,
                body: messages.errorQueueCodeInvalid,
                actions: [
                  DawrPrimaryButton(
                    label: messages.scanRetryAction,
                    onPressed: () => unawaited(_retryScan()),
                  ),
                  DawrSecondaryButton(
                    label: messages.enterCodeAction,
                    onPressed: () => _leave(widget.onEnterCode),
                  ),
                ],
              ),
              _ScanView.captured => const SizedBox.shrink(),
            },
          ),
        ),
      ),
    );
  }
}

class _ViewfinderBody extends StatelessWidget {
  const _ViewfinderBody({
    required this.scanner,
    required this.active,
    required this.onEnterCode,
  });

  final QrScannerAdapter scanner;
  final bool active;
  final VoidCallback onEnterCode;

  @override
  Widget build(BuildContext context) {
    final messages = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.extension<PaperPassColors>()!;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PaperPassMetrics.md,
      children: [
        Container(
          constraints: const BoxConstraints(minHeight: 320),
          decoration: BoxDecoration(
            color: colors.pass,
            borderRadius: BorderRadius.circular(PaperPassMetrics.passRadius),
            border: Border.all(color: colors.passDivider),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              // Always mounted while starting or active so mobile_scanner
              // stays attached across opening <-> active transitions.
              Positioned.fill(child: scanner.buildPreview(context)),
              if (active)
                SizedBox(
                  height: 320,
                  width: double.infinity,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      PositionedDirectional(
                        top: PaperPassMetrics.md,
                        start: PaperPassMetrics.md,
                        end: PaperPassMetrics.md,
                        child: Align(
                          alignment: AlignmentDirectional.topStart,
                          child: Semantics(
                            liveRegion: true,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: PaperPassMetrics.sm + 4,
                                vertical: PaperPassMetrics.xs + 2,
                              ),
                              decoration: BoxDecoration(
                                color: colors.passDivider,
                                borderRadius: BorderRadius.circular(
                                  PaperPassMetrics.fullRadius,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: PaperPassMetrics.xs,
                                children: [
                                  Icon(
                                    Icons.videocam,
                                    size: 16,
                                    color: theme.colorScheme.primary,
                                  ),
                                  Flexible(
                                    child: Text(
                                      messages.scanCameraActive,
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(color: colors.onPass),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      Center(
                        child: SizedBox(
                          key: const Key('scan_frame'),
                          width: 210,
                          height: 190,
                          child: _ScanFrame(
                            color: theme.colorScheme.primary,
                            animate: active && !reduceMotion,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 320),
                  child: ColoredBox(
                    color: colors.pass,
                    child: Padding(
                      padding: const EdgeInsets.all(PaperPassMetrics.lg),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          spacing: PaperPassMetrics.md,
                          children: [
                            if (reduceMotion)
                              Icon(
                                Icons.hourglass_top_rounded,
                                size: 36,
                                color: theme.colorScheme.primary,
                              )
                            else
                              CircularProgressIndicator(
                                color: theme.colorScheme.primary,
                              ),
                            Semantics(
                              header: true,
                              liveRegion: true,
                              child: Text(
                                messages.scanCameraOpeningTitle,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: colors.onPass,
                                ),
                              ),
                            ),
                            Text(
                              messages.scanCameraOpeningBody,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colors.passMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (active)
          Text(
            messages.scanCameraGuide,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        DawrSecondaryButton(
          label: messages.enterCodeAction,
          onPressed: onEnterCode,
        ),
      ],
    );
  }
}

class _ScanFrame extends StatefulWidget {
  const _ScanFrame({required this.color, required this.animate});

  final Color color;
  final bool animate;

  @override
  State<_ScanFrame> createState() => _ScanFrameState();
}

class _ScanFrameState extends State<_ScanFrame>
    with SingleTickerProviderStateMixin {
  static const _sweepDuration = Duration(milliseconds: 2200);
  AnimationController? _controller;

  @override
  void initState() {
    super.initState();
    _syncController();
  }

  @override
  void didUpdateWidget(covariant _ScanFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) {
      _syncController();
    }
  }

  void _syncController() {
    if (widget.animate) {
      final controller = _controller ??= AnimationController(
        vsync: this,
        duration: _sweepDuration,
      );
      if (!controller.isAnimating) {
        unawaited(controller.repeat(reverse: true));
      }
    } else {
      _controller?.stop();
      _controller?.dispose();
      _controller = null;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Widget _corner({required bool top, required bool left}) => Positioned(
    top: top ? 0 : null,
    bottom: top ? null : 0,
    left: left ? 0 : null,
    right: left ? null : 0,
    child: ExcludeSemantics(
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          border: Border(
            top: top
                ? BorderSide(color: widget.color, width: 4)
                : BorderSide.none,
            bottom: top
                ? BorderSide.none
                : BorderSide(color: widget.color, width: 4),
            left: left
                ? BorderSide(color: widget.color, width: 4)
                : BorderSide.none,
            right: left
                ? BorderSide.none
                : BorderSide(color: widget.color, width: 4),
          ),
          borderRadius: BorderRadius.only(
            topLeft: top && left
                ? const Radius.circular(PaperPassMetrics.mediumRadius)
                : Radius.zero,
            topRight: top && !left
                ? const Radius.circular(PaperPassMetrics.mediumRadius)
                : Radius.zero,
            bottomLeft: !top && left
                ? const Radius.circular(PaperPassMetrics.mediumRadius)
                : Radius.zero,
            bottomRight: !top && !left
                ? const Radius.circular(PaperPassMetrics.mediumRadius)
                : Radius.zero,
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Stack(
      children: [
        _corner(top: true, left: true),
        _corner(top: true, left: false),
        _corner(top: false, left: true),
        _corner(top: false, left: false),
        if (controller != null)
          AnimatedBuilder(
            animation: controller,
            builder: (_, child) => Positioned(
              key: const Key('scan_sweep_line'),
              top: 16 + controller.value * 154,
              left: 16,
              right: 16,
              child: child!,
            ),
            child: ExcludeSemantics(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: widget.color,
                  borderRadius: BorderRadius.circular(
                    PaperPassMetrics.fullRadius,
                  ),
                ),
                child: const SizedBox(height: 4),
              ),
            ),
          )
        else
          Positioned(
            key: const Key('scan_sweep_line'),
            top: 93,
            left: 16,
            right: 16,
            child: ExcludeSemantics(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: widget.color,
                  borderRadius: BorderRadius.circular(
                    PaperPassMetrics.fullRadius,
                  ),
                ),
                child: const SizedBox(height: 4),
              ),
            ),
          ),
      ],
    );
  }
}
