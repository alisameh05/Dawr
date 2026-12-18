import { integrationMetadata } from "../integrations/sample-integration";
import { FIXTURE_REGION } from "../shared/sample";

export function runSampleScheduled(): string {
  return `${FIXTURE_REGION}:${integrationMetadata()}`;
}
