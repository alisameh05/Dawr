import 'support/fake_provider_fixture.dart';
import 'support/queue_ops_repository_contract.dart';

void main() {
  defineQueueOpsRepositoryContract(
    name: 'Fake',
    createFixture: createFakeProviderFixture,
  );
}
