import { HttpsError } from "firebase-functions/v2/https";
import { createDawrError, type StructuredLogger } from "../../shared";

const GRPC_ABORTED = 10;
const GRPC_UNAVAILABLE = 14;

export function mapCancelTicketError(error: unknown, logger: StructuredLogger): never {
  if (error instanceof HttpsError) {
    throw error;
  }
  if (typeof error === "object" && error !== null && "code" in error) {
    if (error.code === GRPC_ABORTED || error.code === "aborted") {
      throw createDawrError("conflict_retry");
    }
    if (error.code === GRPC_UNAVAILABLE || error.code === "unavailable") {
      throw createDawrError("service_unavailable");
    }
  }
  logger.error("callable_unexpected_failure", {
    operation: "cancelTicket",
    errorCode: "internal_error",
  });
  throw createDawrError("internal_error");
}
