import 'package:dawr/core/domain/request_id.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Source of the UUID v4 `requestId` every idempotent command carries.
///
/// Tests override it with a deterministic generator.
final requestIdGeneratorProvider = Provider<RequestIdGenerator>(
  (ref) => RandomRequestIdGenerator(),
);
