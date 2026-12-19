export const USER_ROLES = ["customer", "service_provider"] as const;
export type UserRole = (typeof USER_ROLES)[number];

export const MEMBER_ROLES = ["admin", "staff"] as const;
export type MemberRole = (typeof MEMBER_ROLES)[number];

export const LANGUAGES = ["ar", "en"] as const;
export type Language = (typeof LANGUAGES)[number];

export const ORG_CATEGORIES = [
  "university_office",
  "clinic",
  "barbershop",
  "service_center",
  "other",
] as const;
export type OrgCategory = (typeof ORG_CATEGORIES)[number];

export const INVITE_STATUSES = ["pending", "redeemed", "revoked", "expired"] as const;
export type InviteStatus = (typeof INVITE_STATUSES)[number];

export const QUEUE_STATUSES = ["open", "paused", "draining", "closed"] as const;
export type QueueStatus = (typeof QUEUE_STATUSES)[number];

export const TICKET_STATUSES = [
  "waiting",
  "called",
  "serving",
  "completed",
  "completed_auto_closed",
  "missed",
  "canceled",
] as const;
export type TicketStatus = (typeof TICKET_STATUSES)[number];

export const RATE_LIMIT_ACTIONS = [
  "lookupQueue",
  "joinQueue",
  "redeemStaffInvite",
  "inviteEmail",
] as const;
export type RateLimitAction = (typeof RATE_LIMIT_ACTIONS)[number];

export const IDEMPOTENCY_OPERATIONS = [
  "createOrganization",
  "createStaffInvite",
  "createQueue",
  "addWalkInTicket",
  "callNext",
] as const;
export type IdempotencyOperation = (typeof IDEMPOTENCY_OPERATIONS)[number];

export const QUEUE_TRANSITION_ACTIONS = [
  "open",
  "pause",
  "resume",
  "closeDrain",
  "closeCancel",
] as const;
export type QueueTransitionAction = (typeof QUEUE_TRANSITION_ACTIONS)[number];

export const ADVANCE_TICKET_ACTIONS = [
  "callNext",
  "startServing",
  "complete",
  "skip",
  "recall",
] as const;
export type AdvanceTicketAction = (typeof ADVANCE_TICKET_ACTIONS)[number];

export const MANAGE_STAFF_ACTIONS = ["assignQueues", "remove"] as const;
export type ManageStaffAction = (typeof MANAGE_STAFF_ACTIONS)[number];

export const EMAIL_DELIVERY_STATUSES = [
  "not_requested",
  "quota_exhausted",
  "pending",
  "sent",
  "timed_out",
  "failed",
] as const;
export type EmailDeliveryStatus = (typeof EMAIL_DELIVERY_STATUSES)[number];

export interface OrganizationWire {
  readonly orgId: string;
  readonly nameAr: string | null;
  readonly nameEn: string | null;
  readonly category: OrgCategory;
  readonly adminUid: string;
  readonly activeQueueCount: number;
  readonly staffCount: number;
  readonly createdAt: string;
  readonly updatedAt: string;
}

export interface StaffMemberWire {
  readonly uid: string;
  readonly displayName: string;
  readonly memberRole: "staff";
  readonly assignedQueueIds: readonly string[];
  readonly joinedAt: string;
}

export interface StaffInviteWire {
  readonly inviteId: string;
  readonly orgId: string;
  readonly inviteCode: string;
  readonly email: string | null;
  readonly assignedQueueIds: readonly string[];
  readonly status: InviteStatus;
  readonly expiresAt: string;
  readonly createdAt: string;
}
