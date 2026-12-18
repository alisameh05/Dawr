import { GeoPoint, Timestamp } from "firebase-admin/firestore";
import { describe, expect, it } from "vitest";
import { decodeDocumentData, encodeDocumentData } from "../../src/serializer";

describe("Firestore native value serializer", () => {
  it("preserves exact Timestamp seconds and nanoseconds, GeoPoint, Bytes, Arabic strings, nulls, and nested structures", () => {
    const rawDoc: Record<string, unknown> = {
      uid: "usr_01",
      displayName: "نور حسن",
      orgId: null,
      count: 42,
      avgMinutes: 5.5,
      active: true,
      joinedAt: new Timestamp(1766052000, 987654321),
      zeroNanos: new Timestamp(1766052000, 0),
      location: new GeoPoint(30.0444, 31.2357),
      rawBytes: Buffer.from([0, 1, 2, 255]),
      nested: {
        tags: ["vip", null, new Timestamp(1766052100, 123000456)],
      },
      literalSentinelMap: {
        $dawrType: "user-provided-string",
        extra: 1,
      },
    };

    const encoded = encodeDocumentData(rawDoc);
    const jsonRoundTrip = JSON.parse(JSON.stringify(encoded)) as typeof encoded;
    const decoded = decodeDocumentData(jsonRoundTrip);

    expect(decoded["uid"]).toBe("usr_01");
    expect(decoded["displayName"]).toBe("نور حسن");
    expect(decoded["orgId"]).toBeNull();
    expect(decoded["count"]).toBe(42);
    expect(decoded["avgMinutes"]).toBe(5.5);
    expect(decoded["active"]).toBe(true);

    const decodedTs = decoded["joinedAt"];
    expect(decodedTs).toBeInstanceOf(Timestamp);
    expect((decodedTs as Timestamp).seconds).toBe(1766052000);
    expect((decodedTs as Timestamp).nanoseconds).toBe(987654321);

    const decodedZero = decoded["zeroNanos"];
    expect(decodedZero).toBeInstanceOf(Timestamp);
    expect((decodedZero as Timestamp).seconds).toBe(1766052000);
    expect((decodedZero as Timestamp).nanoseconds).toBe(0);

    const decodedGeo = decoded["location"];
    expect(decodedGeo).toBeInstanceOf(GeoPoint);
    expect((decodedGeo as GeoPoint).latitude).toBeCloseTo(30.0444);
    expect((decodedGeo as GeoPoint).longitude).toBeCloseTo(31.2357);

    const decodedBytes = decoded["rawBytes"];
    expect(Buffer.isBuffer(decodedBytes)).toBe(true);
    expect(Buffer.compare(decodedBytes as Buffer, Buffer.from([0, 1, 2, 255]))).toBe(0);

    const decodedNested = decoded["nested"] as { tags: unknown[] };
    expect(decodedNested.tags[0]).toBe("vip");
    expect(decodedNested.tags[1]).toBeNull();
    expect(decodedNested.tags[2]).toBeInstanceOf(Timestamp);
    expect((decodedNested.tags[2] as Timestamp).nanoseconds).toBe(123000456);

    expect(decoded["literalSentinelMap"]).toEqual({
      $dawrType: "user-provided-string",
      extra: 1,
    });
  });
});
