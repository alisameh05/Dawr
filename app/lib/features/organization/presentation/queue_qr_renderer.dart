import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dawr/core/core.dart';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Pure black-on-white scannable QR code with a full 4-module quiet zone in
/// both light and dark appearances (R-06, #125). Never renders a "SAMPLE" mark.
class QueueQrView extends StatelessWidget {
  const QueueQrView({
    required this.qrUrl,
    required this.semanticLabel,
    this.size = 200,
    super.key,
  });

  final String qrUrl;
  final String semanticLabel;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final validation = QrValidator.validate(
      data: qrUrl,
      version: QrVersions.auto,
      errorCorrectionLevel: QrErrorCorrectLevel.M,
    );
    final qr = validation.qrCode;
    // Standard QR quiet zone is 4 modules on every side.
    final quietZoneModules = 4;
    final totalModules = qr == null
        ? 29 + 2 * quietZoneModules
        : qr.moduleCount + 2 * quietZoneModules;
    final quietZone = (size / totalModules) * quietZoneModules;

    return Semantics(
      image: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(
            PaperPassMetrics.mediumPlusRadius,
          ),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Padding(
          padding: EdgeInsets.all(quietZone),
          child: qr == null
              ? SizedBox(
                  width: size - 2 * quietZone,
                  height: size - 2 * quietZone,
                )
              : QrImageView.withQr(
                  qr: qr,
                  size: size - 2 * quietZone,
                  padding: EdgeInsets.zero,
                  gapless: true,
                  backgroundColor: Colors.white,
                  eyeStyle: const QrEyeStyle(
                    eyeShape: QrEyeShape.square,
                    color: Colors.black,
                  ),
                  dataModuleStyle: const QrDataModuleStyle(
                    dataModuleShape: QrDataModuleShape.square,
                    color: Colors.black,
                  ),
                ),
        ),
      ),
    );
  }
}

/// Renders [qrUrl] as a pure black-on-white PNG with an exact 4-module quiet
/// zone on every side, suitable for saving via the system save dialog (R-06).
Future<Uint8List> renderQueueQrPngBytes(
  String qrUrl, {
  int imageSizePx = 1024,
}) async {
  final validation = QrValidator.validate(
    data: qrUrl,
    version: QrVersions.auto,
    errorCorrectionLevel: QrErrorCorrectLevel.M,
  );
  if (!validation.isValid || validation.qrCode == null) {
    throw StateError('Invalid QR payload');
  }
  final qr = validation.qrCode!;
  const quietZoneModules = 4;
  final totalModules = qr.moduleCount + quietZoneModules * 2;
  final side = imageSizePx.toDouble();
  final moduleSize = side / totalModules;
  final quietZone = moduleSize * quietZoneModules;
  final qrSide = moduleSize * qr.moduleCount;

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, side, side));
  canvas.drawRect(
    Rect.fromLTWH(0, 0, side, side),
    Paint()..color = const Color(0xFFFFFFFF),
  );
  canvas.translate(quietZone, quietZone);
  final painter = QrPainter.withQr(
    qr: qr,
    gapless: true,
    eyeStyle: const QrEyeStyle(
      eyeShape: QrEyeShape.square,
      color: Color(0xFF000000),
    ),
    dataModuleStyle: const QrDataModuleStyle(
      dataModuleShape: QrDataModuleShape.square,
      color: Color(0xFF000000),
    ),
  );
  painter.paint(canvas, Size(qrSide, qrSide));
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(imageSizePx, imageSizePx);
    try {
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        throw StateError('PNG encoding failed');
      }
      return byteData.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

/// Builds a safe, descriptive PNG filename for a Queue's raw QR image without
/// including any secret or invalid filesystem characters.
String queueQrFileName(String prefix) {
  final safePrefix = prefix.trim().toUpperCase().replaceAll(
    RegExp(r'[^A-Z0-9_-]'),
    '',
  );
  final stem = safePrefix.isEmpty ? 'queue' : safePrefix;
  return 'dawr-$stem-qr.png';
}
