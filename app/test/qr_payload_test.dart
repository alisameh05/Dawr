import 'package:dawr/core/domain/app_identity.dart';
import 'package:dawr/core/domain/qr_payload.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseDeskQrUrl', () {
    test('accepts HTTPS URL on configured hosting origin with valid code', () {
      const url = '${AppIdentity.hostingOrigin}/q/K7M4P9';
      expect(parseDeskQrUrl(url), url);
    });

    test('accepts custom configured hosting origin', () {
      const staging = 'https://dawr-staging.web.app';
      const url = '$staging/q/H2N8R5';
      expect(parseDeskQrUrl(url, origin: staging), url);
      expect(parseDeskQrUrl(url), isNull);
    });

    test('rejects wrong host', () {
      for (final raw in [
        'https://evil.example/q/K7M4P9',
        'https://dawr-prod.web.app.evil.example/q/K7M4P9',
        'https://sub.dawr-prod.web.app/q/K7M4P9',
        'https://dawr-staging.web.app/q/K7M4P9',
      ]) {
        expect(parseDeskQrUrl(raw), isNull, reason: raw);
      }
    });

    test('rejects http, non-HTTPS schemes, credentials, and custom ports', () {
      for (final raw in [
        'http://dawr-prod.web.app/q/K7M4P9',
        'dawr://dawr-prod.web.app/q/K7M4P9',
        'javascript:alert(1)',
        'https://user@dawr-prod.web.app/q/K7M4P9',
        'https://dawr-prod.web.app:8443/q/K7M4P9',
        'https://dawr-prod.web.app:443/q/K7M4P9',
      ]) {
        expect(parseDeskQrUrl(raw), isNull, reason: raw);
      }
    });

    test('rejects extra path segments and trailing slashes', () {
      for (final raw in [
        'https://dawr-prod.web.app/q/K7M4P9/',
        'https://dawr-prod.web.app/q/K7M4P9/extra',
        'https://dawr-prod.web.app/extra/q/K7M4P9',
        'https://dawr-prod.web.app/q//K7M4P9',
        'https://dawr-prod.web.app/K7M4P9',
        'https://dawr-prod.web.app/q',
      ]) {
        expect(parseDeskQrUrl(raw), isNull, reason: raw);
      }
    });

    test('rejects query strings and fragments', () {
      for (final raw in [
        'https://dawr-prod.web.app/q/K7M4P9?a=1',
        'https://dawr-prod.web.app/q/K7M4P9?',
        'https://dawr-prod.web.app/q/K7M4P9#top',
        'https://dawr-prod.web.app/q/K7M4P9#',
      ]) {
        expect(parseDeskQrUrl(raw), isNull, reason: raw);
      }
    });

    test('rejects lowercase codes', () {
      for (final raw in [
        'https://dawr-prod.web.app/q/k7m4p9',
        'https://dawr-prod.web.app/q/K7m4P9',
      ]) {
        expect(parseDeskQrUrl(raw), isNull, reason: raw);
      }
    });

    test('rejects disallowed characters, wrong length, and encoding', () {
      for (final raw in [
        'https://dawr-prod.web.app/q/K7M0P9',
        'https://dawr-prod.web.app/q/K7MOP9',
        'https://dawr-prod.web.app/q/K7M1P9',
        'https://dawr-prod.web.app/q/K7MIP9',
        'https://dawr-prod.web.app/q/K7MLP9',
        'https://dawr-prod.web.app/q/K7M4P',
        'https://dawr-prod.web.app/q/K7M4P99',
        'https://dawr-prod.web.app/q/K7M-P9',
        'https://dawr-prod.web.app/q/%4B7M4P9',
        ' https://dawr-prod.web.app/q/K7M4P9 ',
        'K7M4P9',
        '',
        '   ',
      ]) {
        expect(parseDeskQrUrl(raw), isNull, reason: raw);
      }
    });

    test('rejects invalid configured origin', () {
      expect(
        parseDeskQrUrl(
          'http://dawr-prod.web.app/q/K7M4P9',
          origin: 'http://dawr-prod.web.app',
        ),
        isNull,
      );
    });
  });
}
