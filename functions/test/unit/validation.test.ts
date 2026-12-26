import { HttpsError } from "firebase-functions/v2/https";
import { describe, expect, it } from "vitest";
import { LANGUAGES, ORG_CATEGORIES } from "../../src/shared/domain-types";
import {
  assertPlainObject,
  parseQueueCodeOrUrl,
  readBilingualNames,
  readOptionalEnum,
  readOptionalNullableEmail,
  readOptionalNullableInt,
  readOptionalNullableTrimmedString,
  readOptionalPrefix,
  readRequiredEnum,
  readRequiredIdArray,
  readRequiredInt,
  readRequiredInviteCode,
  readRequiredQueueCode,
  readRequiredResourceId,
  readRequiredTrimmedString,
  readRequiredUuidV4,
} from "../../src/shared/validation";

function expectInvalidInput(fn: () => unknown, expectedField?: string): void {
  try {
    fn();
    expect.unreachable("Expected invalid_input HttpsError to be thrown");
  } catch (err) {
    expect(err).toBeInstanceOf(HttpsError);
    const httpsErr = err as HttpsError;
    expect(httpsErr.code).toBe("invalid-argument");
    expect((httpsErr.details as { errorCode: string }).errorCode).toBe("invalid_input");
    if (expectedField !== undefined) {
      expect((httpsErr.details as { params?: { field?: string } }).params?.field).toBe(
        expectedField,
      );
    }
  }
}

describe("API.md validation conventions", () => {
  it("enforces plain object payloads", () => {
    expect(assertPlainObject({ ok: true })).toEqual({ ok: true });
    expectInvalidInput(() => assertPlainObject(null), "data");
    expectInvalidInput(() => assertPlainObject([]), "data");
    expectInvalidInput(() => assertPlainObject("text"), "data");
  });

  it("validates resource IDs and strictly lowercase UUID v4 requestIds", () => {
    expect(readRequiredResourceId({ orgId: "  org_112233  " }, "orgId")).toBe("org_112233");
    expectInvalidInput(() => readRequiredResourceId({ orgId: "" }, "orgId"), "orgId");
    expectInvalidInput(() => readRequiredResourceId({ orgId: "org/123" }, "orgId"), "orgId");
    expectInvalidInput(() => readRequiredResourceId({ orgId: "a b" }, "orgId"), "orgId");

    const validUuid = "550e8400-e29b-41d4-a716-446655440001";
    expect(readRequiredUuidV4({ requestId: `  ${validUuid}  ` }, "requestId")).toBe(validUuid);
    // Rejects uppercase UUID v4 and non-v4 UUIDs
    expectInvalidInput(
      () =>
        readRequiredUuidV4(
          { requestId: "550E8400-E29B-41D4-A716-446655440001" },
          "requestId",
        ),
      "requestId",
    );
    expectInvalidInput(
      () =>
        readRequiredUuidV4(
          { requestId: "550e8400-e29b-11d4-a716-446655440001" },
          "requestId",
        ),
      "requestId",
    );
  });

  it("validates enums and rejects explicit null on non-nullable enums", () => {
    expect(readRequiredEnum({ category: "  clinic  " }, "category", ORG_CATEGORIES)).toBe(
      "clinic",
    );
    expectInvalidInput(
      () => readRequiredEnum({ category: "unknown" }, "category", ORG_CATEGORIES),
      "category",
    );
    expect(readOptionalEnum({}, "language", LANGUAGES)).toBeUndefined();
    expect(readOptionalEnum({ language: "ar" }, "language", LANGUAGES)).toBe("ar");
    expectInvalidInput(
      () => readOptionalEnum({ language: null }, "language", LANGUAGES),
      "language",
    );
  });

  it("trims strings, preserves omitted vs explicit null semantics, and checks numeric bounds", () => {
    expect(
      readRequiredTrimmedString({ displayName: "  Nour Hassan  " }, "displayName", {
        minLength: 2,
        maxLength: 50,
      }),
    ).toBe("Nour Hassan");
    expectInvalidInput(
      () =>
        readRequiredTrimmedString({ displayName: "   A   " }, "displayName", {
          minLength: 2,
          maxLength: 50,
        }),
      "displayName",
    );

    // Omitted vs explicit null vs trimmed string
    expect(
      readOptionalNullableTrimmedString({}, "fcmToken", { minLength: 1, maxLength: 4096 }),
    ).toEqual({ present: false });
    expect(
      readOptionalNullableTrimmedString({ fcmToken: null }, "fcmToken", {
        minLength: 1,
        maxLength: 4096,
      }),
    ).toEqual({ present: true, value: null });
    expect(
      readOptionalNullableTrimmedString({ fcmToken: "  tok_123  " }, "fcmToken", {
        minLength: 1,
        maxLength: 4096,
      }),
    ).toEqual({ present: true, value: "tok_123" });
    expectInvalidInput(
      () =>
        readOptionalNullableTrimmedString({ fcmToken: "   " }, "fcmToken", {
          minLength: 1,
          maxLength: 4096,
        }),
      "fcmToken",
    );

    expect(readRequiredInt({ rating: 5 }, "rating", { min: 1, max: 5 })).toBe(5);
    expectInvalidInput(
      () => readRequiredInt({ rating: 3.5 }, "rating", { min: 1, max: 5 }),
      "rating",
    );
    expect(
      readOptionalNullableInt({ capacityCap: null }, "capacityCap", { min: 10, max: 500 }),
    ).toEqual({ present: true, value: null });
    expect(readOptionalNullableInt({}, "capacityCap", { min: 10, max: 500 })).toEqual({
      present: false,
    });
    expectInvalidInput(
      () => readOptionalNullableInt({ capacityCap: 9 }, "capacityCap", { min: 10, max: 500 }),
      "capacityCap",
    );
  });

  it("rejects L in Queue codes and QR URLs but accepts it in Staff invite codes", () => {
    expectInvalidInput(
      () => readRequiredQueueCode({ fallbackCode: "K7L4P9" }, "fallbackCode"),
      "fallbackCode",
    );
    expect(parseQueueCodeOrUrl("k7l4p9")).toBeNull();
    expect(parseQueueCodeOrUrl("https://dawr-prod.web.app/q/K7L4P9")).toBeNull();
    expect(readRequiredInviteCode({ inviteCode: "w4l9r2np" }, "inviteCode")).toBe("W4L9R2NP");
  });

  it("uppercases and validates Queue codes, QR URLs, invite codes, prefixes, bilingual names, and emails", () => {
    expect(readRequiredQueueCode({ fallbackCode: " k7m4p9 " }, "fallbackCode")).toBe("K7M4P9");
    expectInvalidInput(
      () => readRequiredQueueCode({ fallbackCode: "O0I123" }, "fallbackCode"),
      "fallbackCode",
    );

    expect(readRequiredInviteCode({ inviteCode: " w4k9r2np " }, "inviteCode")).toBe(
      "W4K9R2NP",
    );
    expect(parseQueueCodeOrUrl(" https://dawr-prod.web.app/q/k7m4p9 ")).toBe("K7M4P9");
    expect(parseQueueCodeOrUrl("http://127.0.0.1:5000/q/k7m4p9")).toBe("K7M4P9");
    expect(parseQueueCodeOrUrl("http://dawr-prod.web.app/q/k7m4p9")).toBeNull();
    expect(parseQueueCodeOrUrl("k7m4p9")).toBe("K7M4P9");
    expect(parseQueueCodeOrUrl("https://dawr-prod.web.app/q/INVALID1")).toBeNull();

    expect(readOptionalPrefix({}, "prefix")).toBeUndefined();
    expect(readOptionalPrefix({ prefix: " ab " }, "prefix")).toBe("AB");
    expectInvalidInput(() => readOptionalPrefix({ prefix: "A1" }, "prefix"), "prefix");

    expect(
      readBilingualNames(
        { nameAr: "  شؤون الطلاب  ", nameEn: null },
        { maxLength: 80, requireAtLeastOne: true },
      ),
    ).toEqual({
      nameAr: { present: true, value: "شؤون الطلاب" },
      nameEn: { present: true, value: null },
    });
    expectInvalidInput(
      () =>
        readBilingualNames(
          { nameAr: null, nameEn: null },
          { maxLength: 80, requireAtLeastOne: true },
        ),
      "nameAr",
    );

    expect(readOptionalNullableEmail({ email: " clerk@example.com " }, "email")).toEqual({
      present: true,
      value: "clerk@example.com",
    });
    expectInvalidInput(
      () => readOptionalNullableEmail({ email: "bad\r\n@example.com" }, "email"),
      "email",
    );
    expectInvalidInput(
      () => readOptionalNullableEmail({ email: "bad\0@example.com" }, "email"),
      "email",
    );

    expect(
      readRequiredIdArray(
        { assignedQueueIds: [" que_1 ", "que_2"] },
        "assignedQueueIds",
        { minItems: 1, maxItems: 5, unique: true },
      ),
    ).toEqual(["que_1", "que_2"]);
    expectInvalidInput(
      () =>
        readRequiredIdArray(
          { assignedQueueIds: ["que_1", "que_1"] },
          "assignedQueueIds",
          { minItems: 1, maxItems: 5, unique: true },
        ),
      "assignedQueueIds",
    );
  });
});
