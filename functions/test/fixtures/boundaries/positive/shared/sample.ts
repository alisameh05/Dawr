export const FIXTURE_REGION = "europe-west3" as const;

export function formatFixtureRegion(region: string): string {
  return `region:${region}`;
}
