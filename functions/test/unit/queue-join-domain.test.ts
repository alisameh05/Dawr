import { expect, it } from "vitest";
import { formatTicketNumber, readCodeOrUrl, readQueueCode, requireJoinable } from "../../src/commands/queue-join/domain";

const hostingOrigin = "https://demo-dawr.web.app";
const now = new Date("2026-12-19T10:00:00Z");
const open = {
  status: "open" as const,
  capacityCap: 10,
  countedSessionTickets: 10,
  currentSessionId: "qj-session",
};
const cooldown = new Date("2026-12-19T10:00:01.001Z");

it.each([
  "  k7m4p9\t",
  `${hostingOrigin}/q/k7m4p9`,
  "k7m4p9".padEnd(257),
])("normalizes a fallback code or configured QR URL to the uppercase code (%#)", (codeOrUrl) => {
  expect(readQueueCode(readCodeOrUrl({ codeOrUrl }), hostingOrigin)).toBe("K7M4P9");
});

it.each([undefined, 47, ` ${"A".repeat(257)} `])(
  "rejects missing, non-string and overlong codeOrUrl values as invalid_input (%#)",
  (codeOrUrl) => {
    expect(() => readCodeOrUrl({ codeOrUrl })).toThrow(
      expect.objectContaining({
        code: "invalid-argument",
        details: { errorCode: "invalid_input", params: { field: "codeOrUrl" } },
      }),
    );
  },
);

it.each([
  "https://qj.example.test/q/K7M4P9",
  "https://demo-dawr.web.app/other/K7M4P9",
  "https://demo-dawr.web.app/q/K7M4P9?query=1",
  "https://",
  "",
])("rejects malformed or foreign QR input as queue_code_invalid (%#)", (codeOrUrl) => {
  expect(() => readQueueCode(codeOrUrl, hostingOrigin)).toThrow(
    expect.objectContaining({ code: "not-found", details: { errorCode: "queue_code_invalid" } }),
  );
});

it.each([
  ["A", 1, "A-001"],
  ["ABC", 42, "ABC-042"],
  ["A", 999, "A-999"],
  ["A", 1000, "A-1000"],
] as const)("formats %s sequence %d as %s", (prefix, sequence, expected) => {
  expect(formatTicketNumber(prefix, sequence)).toBe(expected);
});

it.each(["paused", "draining", "closed"] as const)(
  "recovers the existing Ticket before every admission rule when %s",
  (status) => {
    expect(() => requireJoinable({ ...open, status }, "qj-existing", 3, cooldown, now)).toThrow(
      expect.objectContaining({
        code: "already-exists",
        details: { errorCode: "already_in_queue", params: { existingTicketId: "qj-existing" } },
      }),
    );
  },
);

it.each([
  ["paused", "queue_paused"],
  ["draining", "queue_closed"],
  ["closed", "queue_closed"],
] as const)("rejects %s status before cooldown, active-Ticket limit and capacity", (status, errorCode) => {
  expect(() => requireJoinable({ ...open, status }, undefined, 3, cooldown, now)).toThrow(
    expect.objectContaining({ details: { errorCode } }),
  );
});

it("checks cooldown before active-Ticket limit and capacity and rounds up the countdown", () => {
  expect(() => requireJoinable(open, undefined, 3, cooldown, now)).toThrow(
    expect.objectContaining({
      details: { errorCode: "rejoin_cooldown_active", params: { retryAfterSeconds: 2 } },
    }),
  );
});

it("checks the active-Ticket limit before capacity once cooldown expires", () => {
  expect(() => requireJoinable(open, undefined, 3, now, now)).toThrow(
    expect.objectContaining({ details: { errorCode: "active_ticket_limit_reached" } }),
  );
});

it("checks capacity after the other rules and allows the session once space is available", () => {
  expect(() => requireJoinable(open, undefined, 2, now, now)).toThrow(
    expect.objectContaining({ details: { errorCode: "queue_capacity_reached" } }),
  );
  expect(requireJoinable({ ...open, countedSessionTickets: 9 }, undefined, 2, now, now))
    .toBe("qj-session");
});
