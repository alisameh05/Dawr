import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/domain/ticket_models.dart';

/// Organization, Queue configuration and Team boundary for the signed-in
/// Service Provider (API-04 to API-14, API-25, API-26).
///
/// SPEC-3.1 runs against `FakeOrganizationRepository`; SPEC-4.1 plugs in the
/// Callable Functions and Firestore snapshots behind this interface. Failures
/// surface as `ApiFailure` carrying the API.md `errorCode`.
///
/// `requestId` arguments must be lowercase UUID v4 strings. Generate one per
/// user tap and reuse it for retries of that tap: a same-caller retry returns
/// the original result without repeating side effects.
abstract interface class OrganizationRepository {
  /// API-04 `createOrganization`: the caller becomes the Organization Admin.
  Future<Organization> createOrganization({
    required String requestId,
    String? nameAr,
    String? nameEn,
    required OrganizationCategory category,
  });

  /// API-05 `updateOrganization`.
  Future<Organization> updateOrganization({
    required String orgId,
    FieldPatch<String?> nameAr = const FieldPatch.keep(),
    FieldPatch<String?> nameEn = const FieldPatch.keep(),
    OrganizationCategory? category,
  });

  /// API-06 `deleteOrganization`: needs recent re-authentication and the
  /// literal `"DELETE"` phrase.
  Future<DeleteOrganizationResult> deleteOrganization({
    required String orgId,
    required String confirmPhrase,
  });

  /// API-07 `createStaffInvite`.
  Future<CreateStaffInviteResult> createStaffInvite({
    required String requestId,
    required String orgId,
    required List<String> assignedQueueIds,
    String? email,
  });

  /// API-08 `revokeStaffInvite`; idempotent for an already revoked invite.
  Future<void> revokeStaffInvite({
    required String orgId,
    required String inviteId,
  });

  /// API-09 `redeemStaffInvite`.
  Future<RedeemStaffInviteResult> redeemStaffInvite(String inviteCode);

  /// API-10 `manageStaffMember` with `action: "assignQueues"`.
  Future<StaffMember> assignStaffQueues({
    required String orgId,
    required String staffUid,
    required List<String> assignedQueueIds,
  });

  /// API-10 `manageStaffMember` with `action: "remove"`.
  Future<void> removeStaffMember({
    required String orgId,
    required String staffUid,
  });

  /// API-11 `createQueue`: the Queue starts `closed` with a fresh code.
  Future<QueueConfig> createQueue({
    required String requestId,
    required String orgId,
    String? nameAr,
    String? nameEn,
    String? prefix,
    int? defaultServiceMinutes,
    int? alertThreshold,
    int? graceTimerMinutes,
    int? capacityCap,
  });

  /// API-12 `updateQueueConfig`.
  Future<QueueConfig> updateQueueConfig({
    required String orgId,
    required String queueId,
    FieldPatch<String?> nameAr = const FieldPatch.keep(),
    FieldPatch<String?> nameEn = const FieldPatch.keep(),
    String? prefix,
    int? defaultServiceMinutes,
    int? alertThreshold,
    int? graceTimerMinutes,
    FieldPatch<int?> capacityCap = const FieldPatch.keep(),
  });

  /// API-13 `regenerateQueueCode`.
  Future<RegenerateQueueCodeResult> regenerateQueueCode({
    required String orgId,
    required String queueId,
  });

  /// API-14 `archiveQueue`.
  Future<ArchiveQueueResult> archiveQueue({
    required String orgId,
    required String queueId,
  });

  /// API-25 `watchOrganizationAndQueues`: all Queues for an Admin, assigned
  /// non-archived Queues for Staff.
  Stream<LiveSnapshot<OrganizationAndQueues>> watchOrganizationAndQueues(
    String orgId, {
    bool includeArchived = false,
  });

  /// API-26 `watchOrganizationTeam` (Admin only).
  Stream<LiveSnapshot<OrganizationTeam>> watchOrganizationTeam(String orgId);
}
