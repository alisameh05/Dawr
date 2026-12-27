import 'package:dawr/features/organization/domain/staff_invite_validation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const available = ['que_1', 'que_2', 'que_3', 'que_4', 'que_5', 'que_6'];

  group('staffInviteFieldFromWireName', () {
    test('maps API-07 field names and ignores unknown names', () {
      expect(
        staffInviteFieldFromWireName('assignedQueueIds'),
        StaffInviteField.assignedQueueIds,
      );
      expect(staffInviteFieldFromWireName('email'), StaffInviteField.email);
      expect(staffInviteFieldFromWireName('orgId'), isNull);
      expect(staffInviteFieldFromWireName(null), isNull);
    });
  });

  group('validateStaffInviteDraft', () {
    test('accepts code-only invite with one or more available queues', () {
      const draft = StaffInviteDraft(
        assignedQueueIds: {'que_1', 'que_2'},
        sendByEmail: false,
        email: 'ignored-invalid-email',
      );
      final result = validateStaffInviteDraft(
        draft,
        availableQueueIds: available,
      );
      expect(result.isValid, isTrue);
      expect(result.values!.assignedQueueIds, ['que_1', 'que_2']);
      expect(result.values!.email, isNull);
    });

    test('preserves availableQueueIds order and drops stale selections', () {
      const draft = StaffInviteDraft(
        assignedQueueIds: {'que_archived', 'que_2'},
        sendByEmail: false,
        email: '',
      );
      final result = validateStaffInviteDraft(
        draft,
        availableQueueIds: available,
      );
      expect(result.isValid, isTrue);
      expect(result.values!.assignedQueueIds, ['que_2']);
    });

    test('requires at least one active queue', () {
      const draft = StaffInviteDraft(
        assignedQueueIds: {},
        sendByEmail: false,
        email: '',
      );
      final result = validateStaffInviteDraft(
        draft,
        availableQueueIds: available,
      );
      expect(result.isValid, isFalse);
      expect(
        result.errors[StaffInviteField.assignedQueueIds],
        isA<NoQueuesSelectedError>(),
      );
    });

    test('rejects all-archived queue selection as no queues selected', () {
      const draft = StaffInviteDraft(
        assignedQueueIds: {'que_archived'},
        sendByEmail: false,
        email: '',
      );
      final result = validateStaffInviteDraft(
        draft,
        availableQueueIds: available,
      );
      expect(result.isValid, isFalse);
      expect(
        result.errors[StaffInviteField.assignedQueueIds],
        isA<NoQueuesSelectedError>(),
      );
    });

    test('rejects selecting more than maxQueuesPerStaff queues', () {
      final draft = StaffInviteDraft(
        assignedQueueIds: available.toSet(),
        sendByEmail: false,
        email: '',
      );
      final result = validateStaffInviteDraft(
        draft,
        availableQueueIds: available,
      );
      expect(result.isValid, isFalse);
      expect(
        result.errors[StaffInviteField.assignedQueueIds],
        isA<TooManyQueuesSelectedError>(),
      );
    });

    test('validates email format when sendByEmail is enabled', () {
      for (final bad in ['', '   ', 'staff', 'staff@', 'a@b', 'a b@c.com']) {
        final result = validateStaffInviteDraft(
          StaffInviteDraft(
            assignedQueueIds: const {'que_1'},
            sendByEmail: true,
            email: bad,
          ),
          availableQueueIds: available,
        );
        expect(
          result.errors[StaffInviteField.email],
          isA<InvalidEmailError>(),
          reason: 'Expected invalid email for "$bad"',
        );
      }
    });

    test('rejects control characters and emails over 254 chars', () {
      final ctrl = validateStaffInviteDraft(
        const StaffInviteDraft(
          assignedQueueIds: {'que_1'},
          sendByEmail: true,
          email: 'staff@example.com\nBcc:evil@example.com',
        ),
        availableQueueIds: available,
      );
      expect(
        ctrl.errors[StaffInviteField.email],
        isA<EmailControlCharsError>(),
      );

      final longLocal = 'a' * 245;
      final tooLong = validateStaffInviteDraft(
        StaffInviteDraft(
          assignedQueueIds: const {'que_1'},
          sendByEmail: true,
          email: '$longLocal@example.com',
        ),
        availableQueueIds: available,
      );
      expect(tooLong.errors[StaffInviteField.email], isA<EmailTooLongError>());
    });

    test('trims valid email when sendByEmail is enabled', () {
      final result = validateStaffInviteDraft(
        const StaffInviteDraft(
          assignedQueueIds: {'que_1'},
          sendByEmail: true,
          email: '  mona.ali@clinic.org  ',
        ),
        availableQueueIds: available,
      );
      expect(result.isValid, isTrue);
      expect(result.values!.email, 'mona.ali@clinic.org');
    });

    test('reports both queue and email errors together', () {
      final result = validateStaffInviteDraft(
        const StaffInviteDraft(
          assignedQueueIds: {},
          sendByEmail: true,
          email: 'not-an-email',
        ),
        availableQueueIds: available,
      );
      expect(result.isValid, isFalse);
      expect(
        result.errors[StaffInviteField.assignedQueueIds],
        isA<NoQueuesSelectedError>(),
      );
      expect(result.errors[StaffInviteField.email], isA<InvalidEmailError>());
    });
  });

  group('team slot math', () {
    test('counts active staff plus pending invites excluding Admin', () {
      expect(usedStaffPlaces(staffCount: 0, pendingInviteCount: 0), 0);
      expect(usedStaffPlaces(staffCount: 1, pendingInviteCount: 1), 2);
      expect(freeStaffPlaces(staffCount: 1, pendingInviteCount: 1), 8);
      expect(freeStaffPlaces(staffCount: 8, pendingInviteCount: 2), 0);
      expect(freeStaffPlaces(staffCount: 10, pendingInviteCount: 1), 0);
    });
  });
}
