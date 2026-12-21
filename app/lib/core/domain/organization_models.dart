import 'package:dawr/core/domain/ticket_models.dart';

/// Staff invite status from the API.md `StaffInvite` shared object.
enum StaffInviteStatus {
  pending('pending'),
  redeemed('redeemed'),
  revoked('revoked'),
  expired('expired');

  const StaffInviteStatus(this.wireValue);

  final String wireValue;
}

/// API.md `StaffMember`: a Staff user of an Organization (never the Admin).
final class StaffMember {
  StaffMember({
    required this.uid,
    required this.displayName,
    required List<String> assignedQueueIds,
    required DateTime joinedAt,
  }) : assignedQueueIds = List.unmodifiable(assignedQueueIds),
       joinedAt = joinedAt.toUtc();

  final String uid;
  final String displayName;
  final List<String> assignedQueueIds;
  final DateTime joinedAt;
}

/// API.md `StaffInvite`.
final class StaffInvite {
  StaffInvite({
    required this.inviteId,
    required this.orgId,
    required this.inviteCode,
    required this.email,
    required List<String> assignedQueueIds,
    required this.status,
    required DateTime expiresAt,
    required DateTime createdAt,
  }) : assignedQueueIds = List.unmodifiable(assignedQueueIds),
       expiresAt = expiresAt.toUtc(),
       createdAt = createdAt.toUtc();

  final String inviteId;
  final String orgId;
  final String inviteCode;
  final String? email;
  final List<String> assignedQueueIds;
  final StaffInviteStatus status;
  final DateTime expiresAt;
  final DateTime createdAt;

  StaffInvite withStatus(StaffInviteStatus status) => StaffInvite(
    inviteId: inviteId,
    orgId: orgId,
    inviteCode: inviteCode,
    email: email,
    assignedQueueIds: assignedQueueIds,
    status: status,
    expiresAt: expiresAt,
    createdAt: createdAt,
  );
}

/// API-25 payload: the Organization and the Queues the caller may read.
final class OrganizationAndQueues {
  OrganizationAndQueues({
    required this.organization,
    required List<QueueConfig> queues,
  }) : queues = List.unmodifiable(queues);

  final Organization organization;
  final List<QueueConfig> queues;
}

/// API-26 payload: Staff members and pending invites, newest first.
final class OrganizationTeam {
  OrganizationTeam({
    required List<StaffMember> staffMembers,
    required List<StaffInvite> pendingInvites,
  }) : staffMembers = List.unmodifiable(staffMembers),
       pendingInvites = List.unmodifiable(pendingInvites);

  final List<StaffMember> staffMembers;
  final List<StaffInvite> pendingInvites;
}

/// API-06 response.
final class DeleteOrganizationResult {
  const DeleteOrganizationResult({
    required this.removedStaffCount,
    required this.archivedQueueCount,
  });

  final int removedStaffCount;
  final int archivedQueueCount;
}

/// API-07 response. [emailSent] is true only when delivery was confirmed.
final class CreateStaffInviteResult {
  const CreateStaffInviteResult({
    required this.invite,
    required this.emailSent,
  });

  final StaffInvite invite;
  final bool emailSent;
}

/// API-09 response.
final class RedeemStaffInviteResult {
  RedeemStaffInviteResult({
    required this.organization,
    required List<String> assignedQueueIds,
  }) : assignedQueueIds = List.unmodifiable(assignedQueueIds);

  final Organization organization;
  final List<String> assignedQueueIds;
}

/// API-13 response.
final class RegenerateQueueCodeResult {
  RegenerateQueueCodeResult({
    required this.queueId,
    required this.fallbackCode,
    required this.qrUrl,
    required DateTime updatedAt,
  }) : updatedAt = updatedAt.toUtc();

  final String queueId;
  final String fallbackCode;
  final String qrUrl;
  final DateTime updatedAt;
}

/// API-14 response.
final class ArchiveQueueResult {
  ArchiveQueueResult({required this.queueId, required DateTime updatedAt})
    : updatedAt = updatedAt.toUtc();

  final String queueId;
  final DateTime updatedAt;
}
