import 'dart:io';
import 'dart:ui';

import 'package:dawr/core/core.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const raw = 'INTERNAL: server exception with diagnostic data';
  const samples = <String, ({Object value, String en, String ar})>{
    'retryAfterSeconds': (value: 240, en: '240', ar: '٢٤٠'),
    'existingTicketId': (
      value: 'TK-014',
      en: '\u2066TK-014\u2069',
      ar: '\u2066TK-014\u2069',
    ),
    'field': (
      value: 'nameAr',
      en: '\u2066nameAr\u2069',
      ar: '\u2066nameAr\u2069',
    ),
  };

  test('every API Errors table row presents bilingual copy and its params', () {
    final api = File('../docs/API.md').readAsStringSync();
    final section = RegExp(
      r'^## Errors\r?\n([\s\S]*?)(?=^## )',
      multiLine: true,
    ).firstMatch(api)!.group(1)!;
    final rows = RegExp(
      r'^\| `([a-z][a-z0-9_]*)`[^\r\n]*',
      multiLine: true,
    ).allMatches(section).toList();
    expect(rows.length, greaterThanOrEqualTo(38));

    for (final row in rows) {
      final code = row.group(1)!;
      final params = {
        for (final match in RegExp(r'params\.(\w+)').allMatches(row.group(0)!))
          match.group(1)!,
      };
      for (final language in ['en', 'ar']) {
        final messages = lookupAppLocalizations(Locale(language));
        final presenter = errorPresenterFor(messages);
        final base = presenter.present(ApiFailure(errorCode: code));
        final message = presenter.present(
          ApiFailure(
            errorCode: code,
            params: {
              'message': raw,
              for (final param in params) param: samples[param]!.value,
            },
          ),
        );
        for (final copy in [base, message]) {
          expect(copy.trim(), isNotEmpty, reason: '$code / $language');
          expect(
            copy,
            isNot(messages.errorGeneric),
            reason: '$code / $language',
          );
          expect(copy, isNot(contains(code)));
          expect(copy, isNot(contains(raw)));
          expect(RegExp(r'[\u0600-\u06ff]').hasMatch(copy), language == 'ar');
        }
        for (final param in params) {
          // The cooldown reads as a timer (R-08), not as a count of seconds.
          final sample =
              code == 'rejoin_cooldown_active' && param == 'retryAfterSeconds'
              ? (value: 240, en: '\u206604:00\u2069', ar: '\u206604:00\u2069')
              : samples[param]!;
          expect(
            message,
            contains(language == 'ar' ? sample.ar : sample.en),
            reason: '$code / $param / $language',
          );
        }
      }
    }
  });

  test('retry countdowns use localized plural units and formatted digits', () {
    final en = errorPresenterFor(lookupAppLocalizations(const Locale('en')));
    final ar = errorPresenterFor(lookupAppLocalizations(const Locale('ar')));
    String present(ErrorPresenter presenter, String code, int seconds) =>
        presenter.present(
          ApiFailure(errorCode: code, params: {'retryAfterSeconds': seconds}),
        );

    for (final code in ['rate_limited', 'rejoin_cooldown_active']) {
      for (final presenter in [en, ar]) {
        expect(
          present(presenter, code, 0),
          presenter.present(ApiFailure(errorCode: code)),
        );
      }
    }
    expect(present(en, 'rate_limited', 1), contains('1 second.'));
    expect(present(en, 'rate_limited', 5), contains('5 seconds.'));
    expect(present(ar, 'rate_limited', 1), contains('ثانية واحدة.'));
    expect(present(ar, 'rate_limited', 2), contains('ثانيتين.'));
    expect(present(ar, 'rate_limited', 5), contains('٥ ثوانٍ.'));
    expect(present(ar, 'rate_limited', 240), contains('٢٤٠ ثانية.'));
  });

  test('R-08 the rejoin cooldown counts down in MM:SS', () {
    final en = errorPresenterFor(lookupAppLocalizations(const Locale('en')));
    final ar = errorPresenterFor(lookupAppLocalizations(const Locale('ar')));
    for (final (seconds, timer) in [
      (1, '00:01'),
      (59, '00:59'),
      (240, '04:00'),
      (299, '04:59'),
    ]) {
      final failure = ApiFailure(
        errorCode: 'rejoin_cooldown_active',
        params: {'retryAfterSeconds': seconds},
      );
      expect(
        en.present(failure),
        'You recently left this queue. You can rejoin in \u2066$timer\u2069.',
      );
      expect(
        ar.present(failure),
        'غادرت هذا الطابور مؤخرًا. يمكنك الانضمام مرة أخرى بعد '
        '\u2066$timer\u2069.',
      );
    }
  });

  test('R-08 blocked joins read as the PRD words them', () {
    final en = errorPresenterFor(lookupAppLocalizations(const Locale('en')));
    for (final (code, copy) in [
      (
        'queue_code_invalid',
        'This queue code is invalid or no longer active. Please check the '
            'code at the service desk.',
      ),
      (
        'queue_paused',
        'This queue is temporarily paused and not accepting new tickets.',
      ),
      ('queue_closed', 'This queue is currently closed.'),
      (
        'queue_capacity_reached',
        'This queue has reached its capacity limit for this session.',
      ),
      (
        'active_ticket_limit_reached',
        'You can hold up to 3 active tickets at a time. Leave another queue '
            'to join this one.',
      ),
    ]) {
      expect(en.present(ApiFailure(errorCode: code)), copy);
    }
  });

  test(
    'unknown codes use generic copy and malformed params fall back safely',
    () {
      for (final language in ['en', 'ar']) {
        final messages = lookupAppLocalizations(Locale(language));
        final presenter = errorPresenterFor(messages);
        expect(
          presenter.present(
            const ApiFailure(errorCode: raw, params: {'message': raw}),
          ),
          messages.errorGeneric,
        );
        for (final (code, key) in [
          ('rate_limited', 'retryAfterSeconds'),
          ('rejoin_cooldown_active', 'retryAfterSeconds'),
          ('already_in_queue', 'existingTicketId'),
          ('invalid_input', 'field'),
        ]) {
          expect(
            presenter.present(ApiFailure(errorCode: code, params: {key: raw})),
            presenter.present(ApiFailure(errorCode: code)),
          );
        }
        for (final code in ['rate_limited', 'rejoin_cooldown_active']) {
          expect(
            presenter.present(
              ApiFailure(errorCode: code, params: {'retryAfterSeconds': -1}),
            ),
            presenter.present(ApiFailure(errorCode: code)),
          );
        }
      }
    },
  );
}
