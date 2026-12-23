import 'package:dawr/core/domain/bilingual_name.dart';
import 'package:dawr/core/domain/error_presenter.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';

/// Bridges [ErrorPresenter] to Flutter's generated ARB catalogs.
final class ArbErrorCatalog implements ErrorMessageCatalog {
  const ArbErrorCatalog(this.messages);

  final AppLocalizations messages;

  @override
  String get generic => messages.errorGeneric;

  @override
  String? messageFor(String errorCode) => switch (errorCode) {
    'unauthenticated' => messages.errorUnauthenticated,
    'app_check_failed' => messages.errorAppCheckFailed,
    'forbidden_role' => messages.errorForbiddenRole,
    'forbidden_org_access' => messages.errorForbiddenOrgAccess,
    'invalid_input' => messages.errorInvalidInput,
    'not_found' => messages.errorNotFound,
    'conflict_retry' => messages.errorConflictRetry,
    'internal_error' => messages.errorInternalError,
    'service_unavailable' => messages.errorServiceUnavailable,
    'rate_limited' => messages.errorRateLimited,
    'role_immutable' => messages.errorRoleImmutable,
    'reauth_required' => messages.errorReauthRequired,
    'email_not_verified' => messages.errorEmailNotVerified,
    'org_must_be_deleted' => messages.errorOrgMustBeDeleted,
    'already_in_organization' => messages.errorAlreadyInOrganization,
    'queues_not_closed' => messages.errorQueuesNotClosed,
    'staff_cap_reached' => messages.errorStaffCapReached,
    'invite_invalid_or_expired' => messages.errorInviteInvalidOrExpired,
    'customer_cannot_redeem_invite' => messages.errorCustomerCannotRedeemInvite,
    'queue_cap_reached' => messages.errorQueueCapReached,
    'prefix_already_used' => messages.errorPrefixAlreadyUsed,
    'prefix_locked_while_open' => messages.errorPrefixLockedWhileOpen,
    'queue_code_invalid' => messages.errorQueueCodeInvalid,
    'queue_paused' => messages.errorQueuePaused,
    'queue_closed' => messages.errorQueueClosed,
    'queue_capacity_reached' => messages.errorQueueCapacityReached,
    'already_in_queue' => messages.errorAlreadyInQueue,
    'active_ticket_limit_reached' => messages.errorActiveTicketLimitReached,
    'rejoin_cooldown_active' => messages.errorRejoinCooldownActive,
    'ticket_already_serving' => messages.errorTicketAlreadyServing,
    'invalid_ticket_state' => messages.errorInvalidTicketState,
    'review_already_submitted' => messages.errorReviewAlreadySubmitted,
    'review_window_expired' => messages.errorReviewWindowExpired,
    'invalid_queue_transition' => messages.errorInvalidQueueTransition,
    'serving_ticket_active' => messages.errorServingTicketActive,
    'queue_empty' => messages.errorQueueEmpty,
    'active_slot_occupied' => messages.errorActiveSlotOccupied,
    'recall_session_closed' => messages.errorRecallSessionClosed,
    _ => null,
  };

  @override
  String invalidInputField(String field) =>
      messages.errorInvalidInputField(field);

  @override
  String alreadyInQueueTicket(String ticket) =>
      messages.errorAlreadyInQueueWithTicket(ticket);

  @override
  String rateLimitedSeconds(int seconds, String formattedCount) =>
      messages.errorRateLimitedSeconds(seconds, formattedCount);

  @override
  String rejoinCooldownSeconds(int seconds, String formattedCount) =>
      messages.errorRejoinCooldownSeconds(seconds, formattedCount);
}

/// Creates an [ErrorPresenter] bound to the locale of [messages].
ErrorPresenter errorPresenterFor(AppLocalizations messages) =>
    ErrorPresenter(messages.localeName, ArbErrorCatalog(messages));

/// Copy for anything a repository call may throw. Untyped errors carry nothing
/// a person can act on, so they read as the generic message.
String failureCopy(AppLocalizations messages, Object failure) =>
    failure is ApiFailure
    ? errorPresenterFor(messages).present(failure)
    : messages.errorGeneric;

/// Resolves a [BilingualName] using the locale and placeholder from [messages].
extension BilingualNameLocalization on BilingualName {
  String resolveLocalized(AppLocalizations messages) =>
      resolve(messages.localeName, unnamed: messages.unnamedPlaceholder);
}
