import { FIXTURE_REGION, formatFixtureRegion } from "../shared/sample";

export function integrationMetadata(): string {
  return formatFixtureRegion(FIXTURE_REGION);
}
