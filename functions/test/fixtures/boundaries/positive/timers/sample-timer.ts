import { integrationMetadata } from "../integrations/sample-integration";
import { FIXTURE_REGION } from "../shared/sample";

export function runSampleTimer(): string {
  return `${FIXTURE_REGION}:${integrationMetadata()}`;
}
