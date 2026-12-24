import 'package:dawr/core/domain/paper_pass_format.dart';

/// The user-presentable part of a command failure (API.md ErrorDetails).
final class ApiFailure implements Exception {
  const ApiFailure({required this.errorCode, this.params = const {}});

  final String errorCode;
  final Map<String, Object?> params;
}

/// Localized message catalog backing [ErrorPresenter].
///
/// Implementations live outside pure domain code (for example wrapping
/// generated `AppLocalizations`) so all user-facing copy comes from the ARB
/// catalogs while domain code stays pure Dart (AD-11).
abstract interface class ErrorMessageCatalog {
  String get generic;
  String? messageFor(String errorCode);
  String invalidInputField(String field);
  String alreadyInQueueTicket(String ticket);
  String rateLimitedSeconds(int seconds, String formattedCount);

  /// [time] is the isolated `MM:SS` left before the Customer may rejoin.
  String rejoinCooldownTime(String time);
}

/// Selects localized copy using ErrorDetails alone.
final class ErrorPresenter {
  const ErrorPresenter(this.languageTag, this.catalog);

  final String languageTag;
  final ErrorMessageCatalog catalog;

  static final _identifier = RegExp(r'^[a-zA-Z0-9_][a-zA-Z0-9_.\[\]-]*$');

  String present(ApiFailure failure) {
    final format = PaperPassFormat(languageTag);
    switch ((failure.errorCode, failure.params)) {
      case ('invalid_input', {'field': final String field})
          when _identifier.hasMatch(field):
        return catalog.invalidInputField(format.identifier(field));
      case ('already_in_queue', {'existingTicketId': final String ticket})
          when _identifier.hasMatch(ticket):
        return catalog.alreadyInQueueTicket(format.identifier(ticket));
      case ('rate_limited', {'retryAfterSeconds': final int seconds})
          when seconds > 0:
        return catalog.rateLimitedSeconds(seconds, format.count(seconds));
      case ('rejoin_cooldown_active', {'retryAfterSeconds': final int seconds})
          when seconds > 0:
        return catalog.rejoinCooldownTime(
          format.identifier(format.countdown(Duration(seconds: seconds))),
        );
      default:
        return catalog.messageFor(failure.errorCode) ?? catalog.generic;
    }
  }
}
