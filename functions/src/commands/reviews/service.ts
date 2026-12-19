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
const REVIEW_COMMENT_BOUNDS = { minLength: 1, maxLength: 300 };
const FIRESTORE_ABORTED = 10;
const FIRESTORE_UNAVAILABLE = 14;

interface SubmitReviewDeps {
  readonly db: Pick<Firestore, "doc" | "collection" | "runTransaction">;
  readonly logger: StructuredLogger;
  readonly now: () => Date;
}

interface SubmitReviewResponse {
  readonly reviewId: string;
  readonly ticketId: string;
  readonly createdAt: string;
}

function readReviewableTicket(data: Record<string, unknown>) {
  const { customerUid, status, reviewed, completedAt, orgId, queueId, ticketNumber } = data;
  if (typeof customerUid !== "string" || typeof status !== "string") {
    throw createDawrError("internal_error");
  }
  if (status !== "completed") {
    throw createDawrError("invalid_ticket_state");
  }
  if (reviewed === true) {
    throw createDawrError("review_already_submitted");
  }
  if (
    reviewed !== false || !(completedAt instanceof Timestamp) ||
    typeof orgId !== "string" || typeof queueId !== "string" || typeof ticketNumber !== "string"
  ) {
    throw createDawrError("internal_error");
  }
  return { orgId, queueId, ticketNumber, completedAt };
}

export async function executeSubmitReview(
  { db, logger, now }: SubmitReviewDeps,
  customerUid: string,
  rawData: unknown,
): Promise<SubmitReviewResponse> {
  const data = assertPlainObject(rawData);
  const ticketId = readRequiredResourceId(data, "ticketId");
  const rating = readRequiredInt(data, "rating", REVIEW_RATING_RANGE);
  const comment = readOptionalNullableTrimmedString(data, "comment", REVIEW_COMMENT_BOUNDS);

  try {
    const ticketRef = db.doc(`tickets/${ticketId}`);
    const reviewRef = db.collection("reviews").doc();

    return await db.runTransaction(async (tx) => {
      const ticketData: Record<string, unknown> | undefined = (await tx.get(ticketRef)).data();
      const ownerUid = ticketData?.customerUid;
      if (
        !ticketData || ticketData.isWalkIn === true || ownerUid === null ||
        (typeof ownerUid === "string" && ownerUid !== customerUid)
      ) {
        throw createDawrError("not_found");
      }
      const ticket = readReviewableTicket(ticketData);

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
    if (code === FIRESTORE_ABORTED || code === "aborted" || code === "ABORTED") {
      throw createDawrError("conflict_retry");
    }
    if (code === FIRESTORE_UNAVAILABLE || code === "unavailable" || code === "UNAVAILABLE") {
      throw createDawrError("service_unavailable");
    }
    logger.error("callable_unexpected_failure", {
      operation: "submitReview",
      errorCode: "internal_error",
    });
    throw createDawrError("internal_error");
  }
}
