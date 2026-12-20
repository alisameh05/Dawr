/// Language selection for the pure Dart localization APIs.
enum DawrLanguage {
  arabic,
  english;

  static final _arabicTag = RegExp(r'^ar(?:[-_]|$)', caseSensitive: false);

  static DawrLanguage fromTag(String tag) =>
      _arabicTag.hasMatch(tag) ? DawrLanguage.arabic : DawrLanguage.english;
}
