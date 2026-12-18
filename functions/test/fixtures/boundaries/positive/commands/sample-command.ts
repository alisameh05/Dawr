import { integrationMetadata } from "../integrations/sample-integration";
import { FIXTURE_REGION } from "../shared/sample";

export function runSampleCommand(): string {
  return `${FIXTURE_REGION}:${integrationMetadata()}`;
}
