import 'package:dawr/features/settings/domain/privacy_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the hosted privacy policy opens in the asked language', () {
    for (final (tag, url) in [
      ('en', 'https://dawr-prod.web.app/privacy#en'),
      ('ar', 'https://dawr-prod.web.app/privacy#ar'),
      ('ar-EG', 'https://dawr-prod.web.app/privacy#ar'),
      ('fr', 'https://dawr-prod.web.app/privacy#en'),
    ]) {
      expect(privacyPolicyUri(tag), Uri.parse(url), reason: tag);
    }
  });
}
