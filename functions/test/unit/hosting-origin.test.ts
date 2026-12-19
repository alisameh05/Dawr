import { describe, expect, it } from "vitest";
import { isUrlOnHostingOrigin, resolveHostingOrigin } from "../../src/shared/hosting-origin";

describe("resolveHostingOrigin", () => {
  it("uses explicit Hosting configuration before emulator and project defaults", () => {
    expect(resolveHostingOrigin({
      DAWR_HOSTING_ORIGIN: " https://QM.example.test:443/ ",
      FUNCTIONS_EMULATOR: "true",
      GCLOUD_PROJECT: "demo-dawr",
    })).toBe("https://qm.example.test");
  });

  it("allows loopback HTTP and falls back to the emulator or valid Firebase project", () => {
    expect(resolveHostingOrigin({ DAWR_HOSTING_ORIGIN: "http://[::1]:5021/" }))
      .toBe("http://[::1]:5021");
    expect(resolveHostingOrigin({ DAWR_HOSTING_ORIGIN: " ", FUNCTIONS_EMULATOR: "true" }))
      .toBe("http://127.0.0.1:5000");
    expect(resolveHostingOrigin({ GCLOUD_PROJECT: "demo-dawr" }))
      .toBe("https://demo-dawr.web.app");
    expect(resolveHostingOrigin({ GOOGLE_CLOUD_PROJECT: "demo-dawr" }))
      .toBe("https://demo-dawr.web.app");
    expect(resolveHostingOrigin({ GCLOUD_PROJECT: "bad/project" })).toBeNull();
    expect(resolveHostingOrigin({})).toBeNull();
  });

  it.each([
    "not a URL",
    "http://qm.example.test",
    "https://qm.example.test/q/",
    "https://qm.example.test/?test=1",
    "https://qm.example.test/#test",
    "https://qm:qm@qm.example.test",
  ])("fails closed for invalid explicit origin %s", (origin) => {
    expect(resolveHostingOrigin({
      DAWR_HOSTING_ORIGIN: origin, FUNCTIONS_EMULATOR: "true", GCLOUD_PROJECT: "demo-dawr",
    })).toBeNull();
  });
});

describe("isUrlOnHostingOrigin", () => {
  const origin = "https://qm.example.test";

  it("accepts an absolute URL on the exact normalized origin", () => {
    expect(isUrlOnHostingOrigin(" https://QM.example.test:443/q/ABC234 ", origin)).toBe(true);
    expect(isUrlOnHostingOrigin("http://127.0.0.1:5000/q/ABC234", "http://127.0.0.1:5000"))
      .toBe(true);
  });

  it.each([
    "/q/ABC234",
    "http://qm.example.test/q/ABC234",
    "https://qm.example.test:444/q/ABC234",
    "https://qm.example.test.evil.example.test/q/ABC234",
    "https://qm@qm.example.test/q/ABC234",
    "https://qm.example.test/q/ABC234?test=1",
    "https://qm.example.test/q/ABC234#test",
  ])("rejects a foreign or invalid QR URL %s", (url) => {
    expect(isUrlOnHostingOrigin(url, origin)).toBe(false);
  });
});
