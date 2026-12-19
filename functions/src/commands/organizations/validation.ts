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
  type OptionalNullableField,
  type OrgCategory,
} from "../../shared";
import { ORG_NAME_MAX_LENGTH } from "./types";

export const DELETE_CONFIRM_PHRASE = "DELETE" as const;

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
 * Enforces that at least one bilingual name (`nameAr` or `nameEn`) remains non-null (R-03, DR-03).
 */
export function assertAtLeastOneBilingualName(
  nameAr: string | null,
  nameEn: string | null,
  preferredField: "nameAr" | "nameEn" = "nameAr",
): void {
  if (nameAr === null && nameEn === null) {
    throw createDawrError("invalid_input", {
      message: "At least one of nameAr or nameEn must remain non-null.",
      params: { field: preferredField },
    });
  }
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

  if (nameAr.present && nameEn.present) {
    assertAtLeastOneBilingualName(nameAr.value, nameEn.value, "nameAr");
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
