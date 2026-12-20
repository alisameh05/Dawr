import 'package:dawr/core/domain/dawr_language.dart';

/// Display names entered by venues for Organizations and Queues.
final class BilingualName {
  const BilingualName({this.arabic, this.english});

  final String? arabic;
  final String? english;

  String resolve(String languageTag, {required String unnamed}) {
    final ar = _nonBlank(arabic);
    final en = _nonBlank(english);
    return switch (DawrLanguage.fromTag(languageTag)) {
      DawrLanguage.arabic => ar ?? en ?? unnamed,
      DawrLanguage.english => en ?? ar ?? unnamed,
    };
  }

  String? _nonBlank(String? name) {
    if (name == null) return null;
    final trimmed = name.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}
