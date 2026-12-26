export {
  buildScaffoldStatus,
  DAWR_REGION,
  DAWR_TIME_ZONE,
  type ScaffoldStatus,
} from "./runtime";

export {
  ADVANCE_TICKET_ACTIONS,
  EMAIL_DELIVERY_STATUSES,
  IDEMPOTENCY_OPERATIONS,
  INVITE_STATUSES,
  LANGUAGES,
  MANAGE_STAFF_ACTIONS,
  MEMBER_ROLES,
  ORG_CATEGORIES,
  QUEUE_STATUSES,
  QUEUE_TRANSITION_ACTIONS,
  RATE_LIMIT_ACTIONS,
  TICKET_STATUSES,
  USER_ROLES,
  type AdvanceTicketAction,
  type EmailDeliveryStatus,
  type IdempotencyOperation,
  type InviteStatus,
  type Language,
  type ManageStaffAction,
  type MemberRole,
  type OrganizationWire,
  type OrgCategory,
  type QueueStatus,
  type QueueTransitionAction,
  type RateLimitAction,
  type StaffInviteWire,
  type StaffMemberWire,
  type TicketStatus,
  type UserRole,
} from "./domain-types";

export {
  calculateAdaptiveEta,
  ETA_MAX_VALID_SERVICE_SECONDS,
  ETA_MIN_ADAPTED_SAMPLES,
  ETA_MIN_VALID_SERVICE_SECONDS,
  ETA_OUTLIER_MULTIPLIER,
  ETA_ROLLING_WINDOW_SIZE,
  isValidAdaptiveEtaSample,
  recalculateEffectiveAvgServiceMinutes,
  updateRollingServiceWindow,
  type AdaptiveEtaResult,
  type CalculateAdaptiveEtaInput,
  type UpdateRollingServiceWindowInput,
  type UpdateRollingServiceWindowResult,
} from "./adaptive-eta";

export {
  getCairoDateString,
  getCairoDateTimeInfo,
  getCairoHourKey,
  getNextCairoMidnight,
  getStaffReadableUntilForCairoDate,
  toIsoUtcString,
  type CairoDateTimeInfo,
} from "./cairo-time";

export {
  buildQueueQrUrl,
  generateCallNonce,
  generateInviteCode,
  generateQueueFallbackCode,
  INVITE_CODE_ALPHABET,
  INVITE_CODE_LENGTH,
  QUEUE_CODE_ALPHABET,
  QUEUE_CODE_LENGTH,
} from "./codes";

export {
  createDawrError,
  DAWR_ERROR_SPECS,
  isDawrErrorCode,
  type CreateDawrErrorOptions,
  type DawrErrorCode,
  type DawrErrorSpec,
  type ErrorDetails,
  type ErrorDetailsParams,
} from "./errors";

export {
  assertPlainObject,
  EMAIL_PATTERN,
  hasControlCharacter,
  INVITE_CODE_PATTERN,
  isLowercaseUuidV4,
  isValidEmailAddress,
  isValidResourceId,
  LOOPBACK_HOSTS,
  parseQueueCodeOrUrl,
  QUEUE_CODE_PATTERN,
  QUEUE_PREFIX_PATTERN,
  readBilingualNames,
  readOptionalEnum,
  readOptionalInt,
  readOptionalNullableEmail,
  readOptionalNullableInt,
  readOptionalNullableTrimmedString,
  readOptionalPrefix,
  readOptionalTrimmedString,
  readRequiredEnum,
  readRequiredIdArray,
  readRequiredInt,
  readRequiredInviteCode,
  readRequiredQueueCode,
  readRequiredResourceId,
  readRequiredTrimmedString,
  readRequiredUuidV4,
  RESOURCE_ID_PATTERN,
  UUID_V4_LOWERCASE_PATTERN,
  type IntRangeBounds,
  type OptionalNullableField,
  type StringLengthBounds,
} from "./validation";

export {
  createStructuredLogger,
  sanitizeLogContext,
  scrubLogMessage,
  type LogSeverity,
  type SafeLogContext,
  type StructuredLogEntry,
  type StructuredLogger,
  type StructuredLogSink,
} from "./logger";

export {
  toDateFromTimestampLike,
  type FirestoreDbLike,
  type FirestoreDocumentSnapshotLike,
  type FirestoreTransactionLike,
} from "./firestore-ports";

export {
  consumeRateLimit,
  evaluateRateLimitWindow,
  getRateLimitDocId,
  getRateLimitDocPath,
  prepareRateLimitCheck,
  RATE_LIMIT_RULES,
  RATE_LIMITS_COLLECTION,
  type PreparedRateLimitCheck,
  type RateLimitAllowedResult,
  type RateLimitCheckParams,
  type RateLimitDeniedResult,
  type RateLimitEvaluation,
  type RateLimitRecord,
  type RateLimitRule,
} from "./rate-limit";

export {
  findNewApproachingTurns,
  isApproachingAlertEligible,
  type ApproachingTurnCandidate,
  type ApproachingTurnCrossing,
  type ApproachingTurnQueuePositions,
} from "./approaching-alerts";

export {
  getIdempotencyDocId,
  getIdempotencyDocPath,
  IDEMPOTENCY_KEYS_COLLECTION,
  IDEMPOTENCY_TTL_HOURS,
  IDEMPOTENCY_TTL_MS,
  prepareIdempotencyKey,
  type CommitIdempotencyOptions,
  type PrepareIdempotencyParams,
  type PreparedIdempotencyResult,
} from "./idempotency";
