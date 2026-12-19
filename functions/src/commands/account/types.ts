import type { Language, MemberRole, UserRole } from "../../shared";

export interface UserAccountDto {
  readonly uid: string;
  readonly role: UserRole;
  readonly displayName: string;
  readonly language: Language;
  readonly orgId: string | null;
  readonly memberRole: MemberRole | null;
  readonly assignedQueueIds: string[];
  readonly hasFcmToken: boolean;
  readonly createdAt: string;
  readonly updatedAt: string;
}

export interface RegisterUserInput {
  readonly role: UserRole;
  readonly displayName: string;
  readonly language: Language;
  readonly fcmToken: string | null;
}

export interface RegisterUserResponse {
  readonly user: UserAccountDto;
  readonly requiresTokenRefresh: boolean;
}

export interface UpdateUserProfileInput {
  readonly displayName: string | undefined;
  readonly language: Language | undefined;
  readonly fcmToken:
    | { readonly present: false }
    | { readonly present: true; readonly value: string | null };
}

export interface UpdateUserProfileResponse {
  readonly user: UserAccountDto;
}

export interface DeleteAccountInput {
  readonly confirmPhrase: "DELETE";
}

export interface DeleteAccountResponse {
  readonly deleted: true;
  readonly canceledTicketIds: string[];
}

export interface CallerAuthSession {
  readonly uid: string;
  readonly rawIdToken: string | null;
  readonly tokenIatSeconds?: number | undefined;
}

export interface Ev03ApproachingTurnCandidate {
  readonly ticketId: string;
  readonly queueId: string;
  readonly orgId: string;
  readonly customerUid: string;
  readonly ticketNumber: string;
  readonly peopleAhead: number;
}
