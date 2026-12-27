/// R-04 / API-07 limits for Staff invitations and Team capacity.
abstract final class StaffRuleLimits {
  static const int maxStaff = 10;
  static const int minQueuesPerInvite = 1;
  static const int maxQueuesPerStaff = 5;
  static const int maxEmailLength = 254;
  static const int inviteLifetimeDays = 7;
}

final _emailAddress = RegExp(r'^[^\s@\r\n]+@[^\s@\r\n]+\.[^\s@\r\n]+$');
final _controlCharacter = RegExp(r'[\u0000-\u001f\u007f]');

/// Editable fields in the Invite Staff form.
enum StaffInviteField { assignedQueueIds, email }

/// Maps an API-07 `invalid_input` `params['field']` wire name to a
/// [StaffInviteField], or `null` for non-field errors.
StaffInviteField? staffInviteFieldFromWireName(String? field) =>
    switch (field) {
      'assignedQueueIds' => StaffInviteField.assignedQueueIds,
      'email' => StaffInviteField.email,
      _ => null,
    };

/// Typed validation errors mapped to localized copy in presentation.
sealed class StaffInviteFieldError {
  const StaffInviteFieldError();
}

final class NoQueuesSelectedError extends StaffInviteFieldError {
  const NoQueuesSelectedError();
}

final class TooManyQueuesSelectedError extends StaffInviteFieldError {
  const TooManyQueuesSelectedError();
}

final class InvalidEmailError extends StaffInviteFieldError {
  const InvalidEmailError();
}

final class EmailControlCharsError extends StaffInviteFieldError {
  const EmailControlCharsError();
}

final class EmailTooLongError extends StaffInviteFieldError {
  const EmailTooLongError();
}

/// Raw user input currently held in the Invite Staff form.
final class StaffInviteDraft {
  const StaffInviteDraft({
    required this.assignedQueueIds,
    required this.sendByEmail,
    required this.email,
  });

  final Set<String> assignedQueueIds;
  final bool sendByEmail;
  final String email;
}

/// Validated, normalized Staff invite payload ready for API-07.
final class ValidatedStaffInvite {
  ValidatedStaffInvite({
    required List<String> assignedQueueIds,
    required this.email,
  }) : assignedQueueIds = List.unmodifiable(assignedQueueIds);

  final List<String> assignedQueueIds;
  final String? email;
}

/// Result of validating a [StaffInviteDraft] against R-04 / API-07 rules.
final class StaffInviteValidationResult {
  const StaffInviteValidationResult({
    required this.errors,
    required this.values,
  });

  final Map<StaffInviteField, StaffInviteFieldError> errors;
  final ValidatedStaffInvite? values;

  bool get isValid => errors.isEmpty && values != null;
}

/// Active Staff members plus pending invites, excluding the Admin (R-04).
int usedStaffPlaces({
  required int staffCount,
  required int pendingInviteCount,
}) => staffCount + pendingInviteCount;

/// Remaining Staff places out of [StaffRuleLimits.maxStaff], clamped at zero.
int freeStaffPlaces({
  required int staffCount,
  required int pendingInviteCount,
}) {
  final free =
      StaffRuleLimits.maxStaff -
      usedStaffPlaces(
        staffCount: staffCount,
        pendingInviteCount: pendingInviteCount,
      );
  return free < 0 ? 0 : free;
}

/// Validates [draft] before calling API-07 `createStaffInvite`.
///
/// Only IDs present in [availableQueueIds] (non-archived Queues in the
/// Organization) are kept, preserving the order of [availableQueueIds].
StaffInviteValidationResult validateStaffInviteDraft(
  StaffInviteDraft draft, {
  required Iterable<String> availableQueueIds,
}) {
  final errors = <StaffInviteField, StaffInviteFieldError>{};

  final selectedQueues = [
    for (final queueId in availableQueueIds)
      if (draft.assignedQueueIds.contains(queueId)) queueId,
  ];
  if (selectedQueues.length < StaffRuleLimits.minQueuesPerInvite) {
    errors[StaffInviteField.assignedQueueIds] = const NoQueuesSelectedError();
  } else if (selectedQueues.length > StaffRuleLimits.maxQueuesPerStaff) {
    errors[StaffInviteField.assignedQueueIds] =
        const TooManyQueuesSelectedError();
  }

  String? email;
  if (draft.sendByEmail) {
    final raw = draft.email;
    final trimmed = raw.trim();
    if (_controlCharacter.hasMatch(raw)) {
      errors[StaffInviteField.email] = const EmailControlCharsError();
    } else if (trimmed.length > StaffRuleLimits.maxEmailLength) {
      errors[StaffInviteField.email] = const EmailTooLongError();
    } else if (trimmed.isEmpty || !_emailAddress.hasMatch(trimmed)) {
      errors[StaffInviteField.email] = const InvalidEmailError();
    } else {
      email = trimmed;
    }
  }

  if (errors.isNotEmpty) {
    return StaffInviteValidationResult(
      errors: Map.unmodifiable(errors),
      values: null,
    );
  }

  return StaffInviteValidationResult(
    errors: const {},
    values: ValidatedStaffInvite(
      assignedQueueIds: selectedQueues,
      email: email,
    ),
  );
}
