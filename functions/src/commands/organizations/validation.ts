import {
  assertPlainObject,
  createDawrError,
  ORG_CATEGORIES,
  readBilingualNames,
  readOptionalEnum,
  readRequiredEnum,
  readRequiredResourceId,
  readRequiredTrimmedString,
  readRequiredUuidV4,
  toDateFromTimestampLike,
  toIsoUtcString,
  type OptionalNullableField,
  type OrgCategory,
} from "../../shared";
import { ORG_NAME_MAX_LENGTH, type OrganizationDto } from "./types";

export const DELETE_CONFIRM_PHRASE = "DELETE" as const;
export const REAUTH_MAX_AGE_SECONDS = 300 as const;

export interface ParsedCreateOrganizationInput {
  readonly requestId: string;
  readonly nameAr: string | null;
  readonly nameEn: string | null;
  readonly category: OrgCategory;
}

export interface ParsedUpdateOrganizationInput {
  readonly orgId: string;
  readonly nameAr: OptionalNullableField<string>;
  readonly nameEn: OptionalNullableField<string>;
  readonly category: OrgCategory | undefined;
}

export interface ParsedDeleteOrganizationInput {
  readonly orgId: string;
  readonly confirmPhrase: string;
}

/**
 * Parses and validates API-04 (`createOrganization`) request payloads (R-03, API.md).
 */
export function parseCreateOrganizationInput(
  rawData: unknown,
): ParsedCreateOrganizationInput {
  const obj = assertPlainObject(rawData);
  const requestId = readRequiredUuidV4(obj, "requestId");
  const { nameAr, nameEn } = readBilingualNames(obj, {
    maxLength: ORG_NAME_MAX_LENGTH,
    requireAtLeastOne: true,
  });
  const category = readRequiredEnum(obj, "category", ORG_CATEGORIES);

  return {
    requestId,
    nameAr: nameAr.present ? nameAr.value : null,
    nameEn: nameEn.present ? nameEn.value : null,
    category,
  };
}

/**
 * Parses and validates API-05 (`updateOrganization`) request payloads (R-03, API.md).
 */
export function parseUpdateOrganizationInput(
  rawData: unknown,
): ParsedUpdateOrganizationInput {
  const obj = assertPlainObject(rawData);
  const orgId = readRequiredResourceId(obj, "orgId");
  const { nameAr, nameEn } = readBilingualNames(obj, {
    maxLength: ORG_NAME_MAX_LENGTH,
    requireAtLeastOne: false,
  });
  const category = readOptionalEnum(obj, "category", ORG_CATEGORIES);

  if (nameAr.present && nameAr.value === null && nameEn.present && nameEn.value === null) {
    throw createDawrError("invalid_input", {
      message: "At least one of nameAr or nameEn must remain non-null.",
      params: { field: "nameAr" },
    });
  }

  return {
    orgId,
    nameAr,
    nameEn,
    category,
  };
}

/**
 * Parses and validates API-06 (`deleteOrganization`) request payloads (R-03, TR-12, API.md).
 */
export function parseDeleteOrganizationInput(
  rawData: unknown,
): ParsedDeleteOrganizationInput {
  const obj = assertPlainObject(rawData);
  const orgId = readRequiredResourceId(obj, "orgId");
  const confirmPhrase = readRequiredTrimmedString(obj, "confirmPhrase", {
    minLength: 1,
    maxLength: 64,
  });

  if (confirmPhrase !== DELETE_CONFIRM_PHRASE) {
    throw createDawrError("invalid_input", {
      message: 'confirmPhrase must equal "DELETE".',
      params: { field: "confirmPhrase" },
    });
  }

  return {
    orgId,
    confirmPhrase,
  };
}

/**
 * Maps a persisted DB-03 `organizations` document to the public API.md `Organization` DTO.
 */
export function toOrganizationDto(data: Record<string, unknown>): OrganizationDto {
  const createdAt = toDateFromTimestampLike(data["createdAt"]);
  const updatedAt = toDateFromTimestampLike(data["updatedAt"]);
  if (createdAt === null || updatedAt === null) {
    throw createDawrError("internal_error", {
      message: "Organization document is missing valid timestamps.",
    });
  }

  return {
    orgId: String(data["orgId"]),
    nameAr: typeof data["nameAr"] === "string" ? data["nameAr"] : null,
    nameEn: typeof data["nameEn"] === "string" ? data["nameEn"] : null,
    category: data["category"] as OrgCategory,
    adminUid: String(data["adminUid"]),
    activeQueueCount: Number(data["activeQueueCount"] ?? 0),
    staffCount: Number(data["staffCount"] ?? 0),
    createdAt: toIsoUtcString(createdAt),
    updatedAt: toIsoUtcString(updatedAt),
  };
}
