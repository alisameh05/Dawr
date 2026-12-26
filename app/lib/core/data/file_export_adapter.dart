import 'dart:io';
import 'dart:typed_data';

import 'package:dawr/core/domain/device_services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';

/// Platform save/share adapter backed by `file_picker` (Android SAF, no
/// storage permission) and `share_plus`.
final class PlatformFileExportAdapter implements FileExportAdapter {
  PlatformFileExportAdapter({
    this.saveWithPlatform,
    this.shareWithPlatform,
    this.createTempDirectory,
  });

  /// Optional test hook overriding `FilePicker.saveFile`.
  final Future<Uri?> Function({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
  })?
  saveWithPlatform;

  /// Optional test hook overriding `SharePlus.instance.share`.
  final Future<ShareResult> Function(ShareParams params)? shareWithPlatform;

  /// Optional test hook overriding temporary directory creation.
  final Future<Directory> Function()? createTempDirectory;

  final List<Directory> _tempDirs = [];

  @override
  Future<FileSaveOutcome> saveFile({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    String? dialogTitle,
  }) async {
    final safeName = _sanitizeFileName(fileName);
    if (safeName == null || bytes.isEmpty) {
      return FileSaveOutcome.failed;
    }
    try {
      final saver = saveWithPlatform ?? _saveWithFilePicker;
      final savedUri = await saver(
        fileName: safeName,
        bytes: bytes,
        mimeType: mimeType,
        dialogTitle: dialogTitle,
      );
      return savedUri == null
          ? FileSaveOutcome.canceled
          : FileSaveOutcome.saved;
    } catch (_) {
      return FileSaveOutcome.failed;
    }
  }

  @override
  Future<ShareOutcome> share({
    String? text,
    String? subject,
    String? title,
    Uint8List? bytes,
    String? fileName,
    String? mimeType,
  }) async {
    final hasText = text != null && text.isNotEmpty;
    final hasBytes = bytes != null && bytes.isNotEmpty;
    if (!hasText && !hasBytes) {
      return ShareOutcome.failed;
    }

    Directory? createdDir;
    try {
      List<XFile>? files;
      List<String>? fileNameOverrides;
      if (hasBytes) {
        final safeName = fileName == null ? null : _sanitizeFileName(fileName);
        if (safeName == null) return ShareOutcome.failed;
        createdDir = await (createTempDirectory ?? _defaultTempDir)();
        final tempFile = File(
          '${createdDir.path}${Platform.pathSeparator}$safeName',
        );
        await tempFile.writeAsBytes(bytes, flush: true);
        _tempDirs.add(createdDir);
        files = [XFile(tempFile.path, mimeType: mimeType, name: safeName)];
        fileNameOverrides = [safeName];
      }

      final params = ShareParams(
        text: hasText ? text : null,
        subject: subject,
        title: title,
        files: files,
        fileNameOverrides: fileNameOverrides,
      );
      final result = await (shareWithPlatform ?? _shareWithPlugin)(params);
      return switch (result.status) {
        ShareResultStatus.success => ShareOutcome.shared,
        ShareResultStatus.dismissed => ShareOutcome.dismissed,
        ShareResultStatus.unavailable => ShareOutcome.unknown,
      };
    } catch (_) {
      if (createdDir != null) {
        _tempDirs.remove(createdDir);
        await _deleteDirQuietly(createdDir);
      }
      return ShareOutcome.failed;
    }
  }

  @override
  Future<void> deleteTemporaryFiles() async {
    final dirs = List<Directory>.of(_tempDirs);
    _tempDirs.clear();
    for (final dir in dirs) {
      await _deleteDirQuietly(dir);
    }
  }

  static Future<Uri?> _saveWithFilePicker({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
  }) => FilePicker.saveFile(
    fileName: fileName,
    bytes: bytes,
    mimeType: mimeType,
    dialogTitle: dialogTitle,
  );

  static Future<ShareResult> _shareWithPlugin(ShareParams params) =>
      SharePlus.instance.share(params);

  static Future<Directory> _defaultTempDir() =>
      Directory.systemTemp.createTemp('dawr_share_');

  static Future<void> _deleteDirQuietly(Directory dir) async {
    try {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {
      // Best-effort cleanup of temporary share files.
    }
  }

  static String? _sanitizeFileName(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty ||
        trimmed == '.' ||
        trimmed == '..' ||
        trimmed.contains('/') ||
        trimmed.contains('\\') ||
        RegExp(r'[\u0000-\u001f\u007f]').hasMatch(trimmed)) {
      return null;
    }
    return trimmed;
  }
}
