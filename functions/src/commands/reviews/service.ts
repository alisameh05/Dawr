import { Timestamp, type Firestore } from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";
import {
  assertPlainObject,
  createDawrError,
  readOptionalNullableTrimmedString,
  readRequiredInt,
  readRequiredResourceId,
  toIsoUtcString,
  type StructuredLogger,
} from "../../shared";

const REVIEW_WINDOW_MS = 24 * 60 * 60 * 1000;
const REVIEW_RATING_RANGE = { min: 1, max: 5 };
const REVIEW_COMMENT_LENGTH = { minLength: 1, maxLength: 300 };
const FIRESTORE_ABORTED = 10;
const FIRESTORE_UNAVAILABLE = 14;

interface SubmitReviewDeps {
  readonly db: Pick<Firestore, "doc" | "collection" | "runTransaction">;
  readonly logger: StructuredLogger;
  readonly now: () => Date;
}

export async function executeSubmitReview(
  { db, logger, now }: SubmitReviewDeps,
  customerUid: string,
  rawData: unknown,
) {
  const data = assertPlainObject(rawData);
  const prototype: unknown = Object.getPrototypeOf(data);
  if (prototype !== Object.prototype && prototype !== null) {
    throw createDawrError("invalid_input", { params: { field: "data" } });
  }
  const ticketId = readRequiredResourceId(data, "ticketId");
  const rating = readRequiredInt(data, "rating", REVIEW_RATING_RANGE);
  const comment = readOptionalNullableTrimmedString(data, "comment", REVIEW_COMMENT_LENGTH);

  try {
    const ticketRef = db.doc(`tickets/${ticketId}`);
    const reviewRef = db.collection("reviews").doc();

    return await db.runTransaction(async (tx) => {
      const ticket = (await tx.get(ticketRef)).data();
      if (!ticket || ticket.customerUid !== customerUid || ticket.isWalkIn === true) {
        throw createDawrError("not_found");
      }
      if (ticket.status !== "completed") {
        throw createDawrError("invalid_ticket_state");
      }
      if (ticket.reviewed === true) {
        throw createDawrError("review_already_submitted");
      }
      if (ticket.reviewed !== false || !(ticket.completedAt instanceof Timestamp)) {
        throw new Error("Invalid completed Ticket record");
      }

      const createdAt = now();
      if (createdAt.getTime() > ticket.completedAt.toMillis() + REVIEW_WINDOW_MS) {
        throw createDawrError("review_window_expired");
      }

      tx.create(reviewRef, {
        reviewId: reviewRef.id,
        orgId: ticket.orgId,
        queueId: ticket.queueId,
        ticketId,
        ticketNumber: ticket.ticketNumber,
        rating,
        comment: comment.present ? comment.value : null,
        createdAt: Timestamp.fromDate(createdAt),
      });
      tx.update(ticketRef, { reviewed: true });

      return { reviewId: reviewRef.id, ticketId, createdAt: toIsoUtcString(createdAt) };
    });
  } catch (err) {
    if (err instanceof HttpsError) {
      throw err;
    }
    const code = typeof err === "object" && err !== null && "code" in err ? err.code : undefined;
    if (code === FIRESTORE_ABORTED || code === "aborted") {
      throw createDawrError("conflict_retry");
    }
    if (code === FIRESTORE_UNAVAILABLE || code === "unavailable") {
      throw createDawrError("service_unavailable");
    }
    logger.error("callable_unexpected_failure", {
      operation: "submitReview",
      errorCode: "internal_error",
    });
    throw createDawrError("internal_error");
  }
}
