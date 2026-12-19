import { GrpcStatus } from "firebase-admin/firestore";
import { HttpsError } from "firebase-functions/v2/https";
import { createDawrError, type StructuredLogger } from "../../shared";

export function mapQueueCallableError(
  error: unknown,
  operation: "lookupQueue" | "joinQueue",
  logger: Pick<StructuredLogger, "error">,
): HttpsError {
  if (error instanceof HttpsError) {
    return error;
  }
  if (error instanceof Error && "code" in error) {
    if (error.code === GrpcStatus.ABORTED) {
      return createDawrError("conflict_retry");
    }
    if (error.code === GrpcStatus.UNAVAILABLE) {
      return createDawrError("service_unavailable");
    }
  }
  // Never log raw Firestore errors, which may contain Queue code document paths.
  logger.error("callable_unexpected_failure", { operation, errorCode: "internal_error" });
  return createDawrError("internal_error");
}
