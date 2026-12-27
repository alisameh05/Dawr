import 'package:dawr/features/organization/domain/staff_invite_validation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('sameQueueSelection', () {
    test('ignores order and duplicate IDs', () {
      expect(sameQueueSelection(['q1', 'q2'], ['q2', 'q1', 'q2']), isTrue);
      expect(sameQueueSelection(['q1'], ['q1', 'q2']), isFalse);
      expect(sameQueueSelection(const [], const []), isTrue);
    });
  });

  group('staffQueueDiffFor', () {
    test('classifies current, added, removed, and available queues', () {
      expect(
        staffQueueDiffFor(isCurrentlyAssigned: true, isSelected: true),
        StaffQueueDiff.current,
      );
      expect(
        staffQueueDiffFor(isCurrentlyAssigned: false, isSelected: true),
        StaffQueueDiff.added,
      );
      expect(
        staffQueueDiffFor(isCurrentlyAssigned: true, isSelected: false),
        StaffQueueDiff.removed,
      );
      expect(
        staffQueueDiffFor(isCurrentlyAssigned: false, isSelected: false),
        StaffQueueDiff.available,
      );
    });
  });

  group('validateStaffQueueAssignment', () {
    test('disables save when selection matches current active queues', () {
      final result = validateStaffQueueAssignment(
        selectedQueueIds: const ['q2', 'q1'],
        currentQueueIds: const ['q1', 'q2', 'q_archived'],
        availableQueueIds: const ['q1', 'q2', 'q3'],
      );
      expect(result.error, isNull);
      expect(result.hasChanges, isFalse);
      expect(result.canSave, isFalse);
      expect(result.selectedQueueIds, ['q1', 'q2']);
    });

    test('requires at least one selected active queue', () {
      final result = validateStaffQueueAssignment(
        selectedQueueIds: const ['q_archived'],
        currentQueueIds: const ['q1'],
        availableQueueIds: const ['q1', 'q2'],
      );
      expect(result.error, isA<NoQueuesSelectedError>());
      expect(result.hasChanges, isTrue);
      expect(result.canSave, isFalse);
      expect(result.selectedQueueIds, isEmpty);
    });

    test('rejects more than maxQueuesPerStaff queues', () {
      final result = validateStaffQueueAssignment(
        selectedQueueIds: const ['q1', 'q2', 'q3', 'q4', 'q5', 'q6'],
        currentQueueIds: const ['q1'],
        availableQueueIds: const ['q1', 'q2', 'q3', 'q4', 'q5', 'q6'],
      );
      expect(result.error, isA<TooManyQueuesSelectedError>());
      expect(result.canSave, isFalse);
    });

    test('allows saving valid changed selection in available queue order', () {
      final result = validateStaffQueueAssignment(
        selectedQueueIds: const ['q3', 'q1'],
        currentQueueIds: const ['q1', 'q2'],
        availableQueueIds: const ['q1', 'q2', 'q3'],
      );
      expect(result.error, isNull);
      expect(result.hasChanges, isTrue);
      expect(result.canSave, isTrue);
      expect(result.selectedQueueIds, ['q1', 'q3']);
    });
  });
}
