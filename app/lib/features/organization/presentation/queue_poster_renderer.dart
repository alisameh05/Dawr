import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dawr/core/core.dart';
import 'package:dawr/features/organization/presentation/queue_qr_renderer.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Logical A4 portrait dimensions used for the poster widget tree.
/// Captured at [posterPixelRatio] = 4.0 this yields exactly 2480 × 3508 px
/// (300 dpi A4, R-07 / AD-15).
const double posterLogicalWidth = 620.0;
const double posterLogicalHeight = 877.0;
const double posterPixelRatio = 4.0;

/// Minimum pixel dimensions mandated by R-07 / AD-15.
const int posterMinWidthPx = 2480;
const int posterMinHeightPx = 3508;

/// Supported poster export formats. Direct printing is intentionally omitted;
/// Android prints any saved or shared PDF.
enum QueuePosterFormat { png, pdf }

/// One resolved name line rendered on the bilingual poster.
typedef PosterNameLine = ({
  String text,
  TextDirection direction,
  bool isArabic,
});

/// Resolves Arabic-first name lines while avoiding duplicates when only one
/// language is configured or both values match after trimming.
List<PosterNameLine> resolvePosterNameLines({String? nameAr, String? nameEn}) {
  final ar = nameAr?.trim() ?? '';
  final en = nameEn?.trim() ?? '';
  return [
    if (ar.isNotEmpty) (text: ar, direction: TextDirection.rtl, isArabic: true),
    if (en.isNotEmpty && en != ar)
      (text: en, direction: TextDirection.ltr, isArabic: false),
  ];
}

/// Builds a safe, descriptive filename for the exported bilingual poster
/// without embedding the secret Fallback Queue Code or invalid path chars.
String queuePosterFileName(String prefix, QueuePosterFormat format) {
  final safePrefix = prefix.trim().toUpperCase().replaceAll(
    RegExp(r'[^A-Z0-9_-]'),
    '',
  );
  final stem = safePrefix.isEmpty ? 'queue' : safePrefix;
  final ext = switch (format) {
    QueuePosterFormat.png => 'png',
    QueuePosterFormat.pdf => 'pdf',
  };
  return 'dawr-$stem-poster.$ext';
}

/// Captures a [RenderRepaintBoundary] into PNG bytes at [pixelRatio].
Future<Uint8List> capturePosterPngBytes(
  RenderRepaintBoundary boundary, {
  double pixelRatio = posterPixelRatio,
}) async {
  final image = await boundary.toImage(pixelRatio: pixelRatio);
  try {
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) {
      throw StateError('Poster PNG encoding failed');
    }
    final bytes = byteData.buffer.asUint8List();
    if (bytes.isEmpty) {
      throw StateError('Poster PNG output is empty');
    }
    return bytes;
  } finally {
    image.dispose();
  }
}

/// Wraps a rasterized poster PNG into a single-page A4 PDF using `pdf`
/// (AD-15). Keeps the full page clean with zero margins so the poster scales
/// proportionally onto A4.
Future<Uint8List> wrapPosterPngInA4Pdf(Uint8List pngBytes) async {
  if (pngBytes.isEmpty) {
    throw ArgumentError.value(
      pngBytes,
      'pngBytes',
      'PNG bytes cannot be empty',
    );
  }
  final document = pw.Document();
  final image = pw.MemoryImage(pngBytes);
  document.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: pw.EdgeInsets.zero,
      build: (_) => pw.Center(
        child: pw.Image(
          image,
          width: PdfPageFormat.a4.width,
          height: PdfPageFormat.a4.height,
          fit: pw.BoxFit.contain,
        ),
      ),
    ),
  );
  return document.save();
}

/// Runs [wrapPosterPngInA4Pdf] on a background isolate so decoding and
/// recompressing the 2480 × 3508 poster PNG never blocks the UI thread.
Future<Uint8List> wrapPosterPngInA4PdfInBackground(Uint8List pngBytes) =>
    Isolate.run(() => wrapPosterPngInA4Pdf(pngBytes));

/// Selects the largest font size between [minFontSize] and [maxFontSize] that
/// fits [text] within [maxLines] at [maxWidth]. Never truncates the string.
double selectPosterFontSize({
  required String text,
  required TextStyle baseStyle,
  required double maxWidth,
  required double maxFontSize,
  required double minFontSize,
  required int maxLines,
  required TextDirection textDirection,
}) {
  if (maxWidth <= 0) return minFontSize;
  for (var size = maxFontSize; size > minFontSize; size -= 1.0) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: baseStyle.copyWith(fontSize: size),
      ),
      textDirection: textDirection,
      textScaler: TextScaler.noScaling,
      maxLines: maxLines,
    )..layout(maxWidth: maxWidth);
    final fits = !painter.didExceedMaxLines;
    painter.dispose();
    if (fits) return size;
  }
  return minFontSize;
}

/// Fixed-size, appearance-independent A4 bilingual Queue poster widget.
///
/// Forces light colors, `TextScaler.noScaling`, Arabic-first bilingual copy,
/// and explicit per-line text direction so the exported PNG and PDF are
/// identical regardless of the app's language, theme mode, or text size.
class QueuePosterSheet extends StatelessWidget {
  const QueuePosterSheet({
    required this.orgNameAr,
    required this.orgNameEn,
    required this.queueNameAr,
    required this.queueNameEn,
    required this.qrUrl,
    required this.fallbackCode,
    super.key,
  });

  final String? orgNameAr;
  final String? orgNameEn;
  final String? queueNameAr;
  final String? queueNameEn;
  final String qrUrl;
  final String fallbackCode;

  static const _arabicBrandName = 'دور';
  static const _englishBrandName = 'Dawr';
  static const _scanPrimaryAr = 'امسح للانضمام';
  static const _scanPrimaryEn = 'Scan to join';
  static const _scanAltAr = 'أو أدخل الرمز في تطبيق دور';
  static const _scanAltEn = 'Or enter this code in the Dawr app';

  @override
  Widget build(BuildContext context) {
    final orgLines = resolvePosterNameLines(
      nameAr: orgNameAr,
      nameEn: orgNameEn,
    );
    final queueLines = resolvePosterNameLines(
      nameAr: queueNameAr,
      nameEn: queueNameEn,
    );
    final formattedCode = formatQueueCodePairs(fallbackCode);
    final lightTheme = PaperPassTypography.localize(
      PaperPassTheme.light,
      const Locale('ar'),
    );
    final scheme = lightTheme.colorScheme;
    final contentWidth = posterLogicalWidth - 96.0;

    return MediaQuery(
      data: const MediaQueryData(
        size: Size(posterLogicalWidth, posterLogicalHeight),
        devicePixelRatio: 1,
        textScaler: TextScaler.noScaling,
        platformBrightness: Brightness.light,
        boldText: false,
        highContrast: false,
      ),
      child: Localizations.override(
        context: context,
        locale: const Locale('ar'),
        child: Theme(
          data: lightTheme,
          child: DefaultTextStyle(
            style: TextStyle(
              fontFamily: PaperPassTypography.latinFont,
              fontFamilyFallback: const [PaperPassTypography.arabicFont],
              fontSize: 16,
              fontWeight: FontWeight.w400,
              color: scheme.onSurface,
              decoration: TextDecoration.none,
            ),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: ExcludeSemantics(
                child: ColoredBox(
                  color: Colors.white,
                  child: SizedBox(
                    width: posterLogicalWidth,
                    height: posterLogicalHeight,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 48,
                        vertical: 40,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          // Brand header: unmirrored Logo B + bilingual wordmark.
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const DawrLogo(size: 48),
                              const SizedBox(width: 12),
                              Text(
                                _arabicBrandName,
                                textDirection: TextDirection.rtl,
                                style: TextStyle(
                                  fontFamily: PaperPassTypography.arabicFont,
                                  fontFamilyFallback: const [
                                    PaperPassTypography.latinFont,
                                  ],
                                  fontSize: 28,
                                  fontWeight: FontWeight.w700,
                                  fontVariations: const [
                                    FontVariation('wght', 700),
                                  ],
                                  height: 1.25,
                                  color: scheme.onSurface,
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                child: Text(
                                  '·',
                                  style: TextStyle(
                                    fontFamily: PaperPassTypography.latinFont,
                                    fontSize: 28,
                                    fontWeight: FontWeight.w700,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              Text(
                                _englishBrandName,
                                textDirection: TextDirection.ltr,
                                style: TextStyle(
                                  fontFamily: PaperPassTypography.latinFont,
                                  fontFamilyFallback: const [
                                    PaperPassTypography.arabicFont,
                                  ],
                                  fontSize: 26,
                                  fontWeight: FontWeight.w700,
                                  fontVariations: const [
                                    FontVariation('wght', 700),
                                  ],
                                  height: 1.25,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          Container(
                            width: 96,
                            height: 4,
                            decoration: BoxDecoration(
                              color: scheme.primary,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(height: 22),
                          // Organization names (Arabic first; single name once).
                          for (final line in orgLines) ...[
                            _PosterNameText(
                              line: line,
                              maxWidth: contentWidth,
                              maxFontSize: 22,
                              minFontSize: 13,
                              maxLines: 2,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 4),
                          ],
                          const SizedBox(height: 10),
                          // Queue names (Arabic first; single name once).
                          for (final line in queueLines) ...[
                            _PosterNameText(
                              line: line,
                              maxWidth: contentWidth,
                              maxFontSize: 34,
                              minFontSize: 16,
                              maxLines: 2,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF121212),
                            ),
                            const SizedBox(height: 4),
                          ],
                          // Scannable black-on-white QR code adapts cleanly to the
                          // remaining vertical space when names wrap across lines.
                          Expanded(
                            child: Center(
                              child: LayoutBuilder(
                                builder: (_, constraints) {
                                  final qrSize = math
                                      .min(
                                        constraints.maxWidth,
                                        constraints.maxHeight - 24,
                                      )
                                      .clamp(160.0, 340.0);
                                  return QueueQrView(
                                    key: const Key('poster_sheet_qr'),
                                    qrUrl: qrUrl,
                                    semanticLabel: '',
                                    size: qrSize,
                                  );
                                },
                              ),
                            ),
                          ),
                          // Bilingual scan instructions (Arabic first).
                          const Text(
                            _scanPrimaryAr,
                            textDirection: TextDirection.rtl,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: PaperPassTypography.arabicFont,
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                              fontVariations: [FontVariation('wght', 700)],
                              height: 1.35,
                              color: Color(0xFF121212),
                            ),
                          ),
                          const Text(
                            _scanPrimaryEn,
                            textDirection: TextDirection.ltr,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: PaperPassTypography.latinFont,
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              fontVariations: [FontVariation('wght', 700)],
                              height: 1.3,
                              color: Color(0xFF121212),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            _scanAltAr,
                            textDirection: TextDirection.rtl,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: PaperPassTypography.arabicFont,
                              fontSize: 16,
                              fontWeight: FontWeight.w400,
                              fontVariations: const [
                                FontVariation('wght', 400),
                              ],
                              height: 1.4,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            _scanAltEn,
                            textDirection: TextDirection.ltr,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: PaperPassTypography.latinFont,
                              fontSize: 15,
                              fontWeight: FontWeight.w400,
                              fontVariations: const [
                                FontVariation('wght', 400),
                              ],
                              height: 1.35,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 14),
                          // LTR Fallback Queue Code in grouped pairs.
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 28,
                              vertical: 14,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainer,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: scheme.outlineVariant,
                                width: 1.5,
                              ),
                            ),
                            child: Text(
                              formattedCode,
                              key: const Key('poster_sheet_code'),
                              textDirection: TextDirection.ltr,
                              textAlign: TextAlign.center,
                              style: PaperPassTypography.identifier.copyWith(
                                fontSize: 48,
                                height: 1.15,
                                fontWeight: FontWeight.w800,
                                fontVariations: const [
                                  FontVariation('wght', 800),
                                ],
                                letterSpacing: 3.0,
                                color: const Color(0xFF121212),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PosterNameText extends StatelessWidget {
  const _PosterNameText({
    required this.line,
    required this.maxWidth,
    required this.maxFontSize,
    required this.minFontSize,
    required this.maxLines,
    required this.fontWeight,
    required this.color,
  });

  final PosterNameLine line;
  final double maxWidth;
  final double maxFontSize;
  final double minFontSize;
  final int maxLines;
  final FontWeight fontWeight;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final baseStyle = TextStyle(
      fontFamily: line.isArabic
          ? PaperPassTypography.arabicFont
          : PaperPassTypography.latinFont,
      fontFamilyFallback: [
        line.isArabic
            ? PaperPassTypography.latinFont
            : PaperPassTypography.arabicFont,
      ],
      fontWeight: fontWeight,
      fontVariations: [FontVariation.weight(fontWeight.value.toDouble())],
      height: line.isArabic ? 1.45 : 1.3,
      letterSpacing: 0,
      color: color,
    );
    final fontSize = selectPosterFontSize(
      text: line.text,
      baseStyle: baseStyle,
      maxWidth: maxWidth,
      maxFontSize: maxFontSize,
      minFontSize: minFontSize,
      maxLines: maxLines,
      textDirection: line.direction,
    );
    return Text(
      line.text,
      textDirection: line.direction,
      textAlign: TextAlign.center,
      // Never truncate or clip long names: they shrink down to minFontSize and
      // wrap naturally across additional lines if still longer.
      softWrap: true,
      style: baseStyle.copyWith(fontSize: fontSize),
    );
  }
}
