import 'package:dawr/core/domain/app_identity.dart';
import 'package:dawr/core/domain/dawr_language.dart';

/// The hosted privacy policy, opened at the section for [languageTag].
Uri privacyPolicyUri(String languageTag) {
  final section = switch (DawrLanguage.fromTag(languageTag)) {
    DawrLanguage.arabic => 'ar',
    DawrLanguage.english => 'en',
  };
  return Uri.parse('${AppIdentity.hostingOrigin}/privacy#$section');
}
