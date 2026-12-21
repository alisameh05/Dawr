import 'support/fake_provider_fixture.dart';
import 'support/organization_repository_contract.dart';

void main() {
  defineOrganizationRepositoryContract(
    name: 'Fake',
    createFixture: createFakeProviderFixture,
  );
}
