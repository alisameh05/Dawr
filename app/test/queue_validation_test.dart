import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/organization/domain/queue_validation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 20, 12);

  QueueConfig makeQueue({
    String queueId = 'que_1',
    String prefix = 'A',
    String? nameAr = 'الاستقبال',
    String? nameEn = 'Reception',
    QueueStatus status = QueueStatus.closed,
    bool archived = false,
    int defaultServiceMinutes = 5,
    int alertThreshold = 2,
    int graceTimerMinutes = 3,
    int? capacityCap,
  }) => QueueConfig(
    queueId: queueId,
    orgId: 'org_1',
    nameAr: nameAr,
    nameEn: nameEn,
    prefix: prefix,
    fallbackCode: 'K7M4P9',
    qrUrl: 'https://example.com/q/K7M4P9',
    status: status,
    archived: archived,
    defaultServiceMinutes: defaultServiceMinutes,
    alertThreshold: alertThreshold,
    graceTimerMinutes: graceTimerMinutes,
    capacityCap: capacityCap,
    effectiveAvgServiceMinutes: defaultServiceMinutes.toDouble(),
    currentSessionId: status == QueueStatus.closed ? null : 'ses_1',
    createdAt: now,
    updatedAt: now,
  );

  group('prefix suggestion and ticket preview', () {
    test('suggests A when no active Queues exist', () {
      expect(suggestQueuePrefix(const []), 'A');
      expect(suggestQueuePrefix([makeQueue(prefix: 'A', archived: true)]), 'A');
    });

    test('skips active prefixes in alphabetical order', () {
      expect(
        suggestQueuePrefix([
          makeQueue(queueId: 'q1', prefix: 'A'),
          makeQueue(queueId: 'q2', prefix: 'C'),
        ]),
        'B',
      );
      expect(
        suggestQueuePrefix([
          makeQueue(queueId: 'q1', prefix: 'A'),
          makeQueue(queueId: 'q2', prefix: 'B'),
          makeQueue(queueId: 'q3', prefix: 'C'),
          makeQueue(queueId: 'q4', prefix: 'D'),
          makeQueue(queueId: 'q5', prefix: 'E'),
        ]),
        'F',
      );
    });

    test(
      'ignores multi-letter prefixes when suggesting next single letter',
      () {
        expect(
          suggestQueuePrefix([
            makeQueue(queueId: 'q1', prefix: 'AB'),
            makeQueue(queueId: 'q2', prefix: 'A'),
          ]),
          'B',
        );
      },
    );

    test('formats ticket preview from valid normalized prefix', () {
      expect(previewTicketNumber('a'), 'A-001');
      expect(previewTicketNumber(' lab '), 'LAB-001');
      expect(previewTicketNumber(''), isNull);
      expect(previewTicketNumber('ABCD'), isNull);
      expect(previewTicketNumber('A1'), isNull);
      expect(previewTicketNumber('ش'), isNull);
    });
  });

  group('integer parsing', () {
    test('accepts ASCII and Arabic-Indic whole numbers', () {
      expect(parseQueueInteger('5'), 5);
      expect(parseQueueInteger(' 120 '), 120);
      expect(parseQueueInteger('١٢'), 12);
      expect(parseQueueInteger('۰'), 0);
      expect(parseQueueInteger('-1'), -1);
      expect(parseQueueInteger(''), isNull);
      expect(parseQueueInteger('5.5'), isNull);
      expect(parseQueueInteger('5a'), isNull);
    });
  });

  group('R-05 edge validation', () {
    QueueDraft validDraft({
      String nameAr = '',
      String nameEn = 'Lab',
      String prefix = 'A',
      String service = '5',
      String alert = '2',
      String grace = '3',
      String capacity = '',
      bool capacityUnlimited = true,
    }) => QueueDraft(
      nameAr: nameAr,
      nameEn: nameEn,
      prefix: prefix,
      defaultServiceMinutes: service,
      alertThreshold: alert,
      graceTimerMinutes: grace,
      capacityCap: capacity,
      capacityUnlimited: capacityUnlimited,
    );

    test('defaults match R-05', () {
      final draft = QueueDraft.forCreate(suggestedPrefix: 'B');
      expect(draft.prefix, 'B');
      expect(draft.defaultServiceMinutes, '5');
      expect(draft.alertThreshold, '2');
      expect(draft.graceTimerMinutes, '3');
      expect(draft.capacityUnlimited, isTrue);
      expect(draft.capacityCap, isEmpty);
    });

    test('requires at least one name and enforces 2-60 trimmed chars', () {
      final bothEmpty = validateQueueDraft(
        validDraft(nameAr: '  ', nameEn: ''),
        activeQueues: const [],
        primaryNameField: QueueField.nameEn,
      );
      expect(bothEmpty.errors[QueueField.nameEn], isA<BothNamesEmptyError>());
      expect(bothEmpty.values, isNull);

      // Primary field respects Arabic.
      final bothEmptyAr = validateQueueDraft(
        validDraft(nameAr: '', nameEn: ''),
        activeQueues: const [],
        primaryNameField: QueueField.nameAr,
      );
      expect(bothEmptyAr.errors[QueueField.nameAr], isA<BothNamesEmptyError>());

      // Single language allowed at exact boundaries 2 and 60.
      expect(
        validateQueueDraft(
          validDraft(nameEn: '  AB  ', nameAr: ''),
          activeQueues: const [],
        ).values?.nameEn,
        'AB',
      );
      expect(
        validateQueueDraft(
          validDraft(nameEn: 'A' * 60, nameAr: ''),
          activeQueues: const [],
        ).values?.nameEn?.length,
        60,
      );
      expect(
        validateQueueDraft(
          validDraft(nameAr: 'شط', nameEn: ''),
          activeQueues: const [],
        ).values?.nameAr,
        'شط',
      );
      expect(
        validateQueueDraft(
          validDraft(nameAr: 'ش' * 60, nameEn: ''),
          activeQueues: const [],
        ).values?.nameAr?.length,
        60,
      );

      // Beyond edges: 1 and 61 chars fail on the exact field.
      final enTooShort = validateQueueDraft(
        validDraft(nameEn: ' A ', nameAr: 'الاستقبال'),
        activeQueues: const [],
      );
      expect(enTooShort.errors[QueueField.nameEn], isA<NameLengthError>());
      expect(enTooShort.errors[QueueField.nameAr], isNull);

      final enTooLong = validateQueueDraft(
        validDraft(nameEn: 'A' * 61),
        activeQueues: const [],
      );
      expect(enTooLong.errors[QueueField.nameEn], isA<NameLengthError>());

      final arTooShort = validateQueueDraft(
        validDraft(nameAr: 'ش', nameEn: 'Lab'),
        activeQueues: const [],
      );
      expect(arTooShort.errors[QueueField.nameAr], isA<NameLengthError>());

      final arTooLong = validateQueueDraft(
        validDraft(nameAr: 'ش' * 61, nameEn: ''),
        activeQueues: const [],
      );
      expect(arTooLong.errors[QueueField.nameAr], isA<NameLengthError>());

      // Control characters rejected.
      final ctrl = validateQueueDraft(
        validDraft(nameEn: 'Lab\u0007Test'),
        activeQueues: const [],
      );
      expect(ctrl.errors[QueueField.nameEn], isA<NameControlCharsError>());
    });

    test('validates prefix 1-3 uppercase A-Z, duplicate, and lock', () {
      for (final ok in ['A', 'a', ' AB ', 'XYZ']) {
        expect(
          validateQueueDraft(
            validDraft(prefix: ok),
            activeQueues: const [],
          ).errors[QueueField.prefix],
          isNull,
          reason: ok,
        );
      }
      for (final bad in ['', '   ', 'ABCD', 'A1', 'A-B', 'ش']) {
        expect(
          validateQueueDraft(
            validDraft(prefix: bad),
            activeQueues: const [],
          ).errors[QueueField.prefix],
          isA<PrefixFormatError>(),
          reason: bad,
        );
      }

      final existing = makeQueue(queueId: 'que_rec', prefix: 'A');
      final archived = makeQueue(
        queueId: 'que_old',
        prefix: 'Z',
        archived: true,
      );

      final dup = validateQueueDraft(
        validDraft(prefix: 'a'),
        activeQueues: [existing, archived],
      );
      expect(
        dup.errors[QueueField.prefix],
        isA<PrefixDuplicateError>().having(
          (e) => e.conflictingQueue.queueId,
          'conflictingQueue',
          'que_rec',
        ),
      );

      // Archived Queue prefix may be reused.
      expect(
        validateQueueDraft(
          validDraft(prefix: 'Z'),
          activeQueues: [existing, archived],
        ).errors[QueueField.prefix],
        isNull,
      );

      // Editing self keeps its own prefix.
      expect(
        validateQueueDraft(
          validDraft(prefix: 'A'),
          activeQueues: [existing],
          editing: existing,
        ).errors[QueueField.prefix],
        isNull,
      );

      // Editing locked non-closed Queue allows unchanged prefix, rejects change.
      for (final status in [
        QueueStatus.open,
        QueueStatus.paused,
        QueueStatus.draining,
      ]) {
        final openQueue = makeQueue(
          queueId: 'que_open',
          prefix: 'A',
          status: status,
        );
        expect(
          validateQueueDraft(
            validDraft(prefix: 'A'),
            activeQueues: [openQueue],
            editing: openQueue,
          ).errors[QueueField.prefix],
          isNull,
        );
        expect(
          validateQueueDraft(
            validDraft(prefix: 'B'),
            activeQueues: [openQueue],
            editing: openQueue,
          ).errors[QueueField.prefix],
          isA<PrefixLockedError>(),
        );
      }
    });

    test('checks defaultServiceMinutes at and beyond 1 and 120', () {
      expect(
        validateQueueDraft(
          validDraft(service: '1'),
          activeQueues: const [],
        ).values?.defaultServiceMinutes,
        1,
      );
      expect(
        validateQueueDraft(
          validDraft(service: '120'),
          activeQueues: const [],
        ).values?.defaultServiceMinutes,
        120,
      );
      for (final bad in ['', '0', '-1', '121', '5.5', 'abc']) {
        expect(
          validateQueueDraft(
            validDraft(service: bad),
            activeQueues: const [],
          ).errors[QueueField.defaultServiceMinutes],
          isA<ServiceMinutesRangeError>(),
          reason: bad,
        );
      }
    });

    test('checks alertThreshold at and beyond 1 and 10', () {
      expect(
        validateQueueDraft(
          validDraft(alert: '1'),
          activeQueues: const [],
        ).values?.alertThreshold,
        1,
      );
      expect(
        validateQueueDraft(
          validDraft(alert: '10'),
          activeQueues: const [],
        ).values?.alertThreshold,
        10,
      );
      for (final bad in ['', '0', '-2', '11', '2.5', 'x']) {
        expect(
          validateQueueDraft(
            validDraft(alert: bad),
            activeQueues: const [],
          ).errors[QueueField.alertThreshold],
          isA<AlertThresholdRangeError>(),
          reason: bad,
        );
      }
    });

    test('checks graceTimerMinutes at and beyond 1 and 10', () {
      expect(
        validateQueueDraft(
          validDraft(grace: '1'),
          activeQueues: const [],
        ).values?.graceTimerMinutes,
        1,
      );
      expect(
        validateQueueDraft(
          validDraft(grace: '10'),
          activeQueues: const [],
        ).values?.graceTimerMinutes,
        10,
      );
      for (final bad in ['', '0', '-3', '11', '3.5', 'x']) {
        expect(
          validateQueueDraft(
            validDraft(grace: bad),
            activeQueues: const [],
          ).errors[QueueField.graceTimerMinutes],
          isA<GraceTimerMinutesRangeError>(),
          reason: bad,
        );
      }
    });

    test('checks capacityCap at and beyond 10 and 500 when limited', () {
      expect(
        validateQueueDraft(
          validDraft(capacityUnlimited: true, capacity: '3'),
          activeQueues: const [],
        ).values?.capacityCap,
        isNull,
      );
      expect(
        validateQueueDraft(
          validDraft(capacityUnlimited: false, capacity: '10'),
          activeQueues: const [],
        ).values?.capacityCap,
        10,
      );
      expect(
        validateQueueDraft(
          validDraft(capacityUnlimited: false, capacity: '500'),
          activeQueues: const [],
        ).values?.capacityCap,
        500,
      );
      for (final bad in ['', '9', '0', '-1', '501', '50.5', 'x']) {
        expect(
          validateQueueDraft(
            validDraft(capacityUnlimited: false, capacity: bad),
            activeQueues: const [],
          ).errors[QueueField.capacityCap],
          isA<CapacityCapRangeError>(),
          reason: bad,
        );
      }
    });
  });

  group('edit diffing', () {
    test(
      'includes only changed fields and handles clearing nullable fields',
      () {
        final original = makeQueue(
          nameAr: 'الاستقبال',
          nameEn: 'Reception',
          prefix: 'A',
          defaultServiceMinutes: 5,
          alertThreshold: 2,
          graceTimerMinutes: 3,
          capacityCap: 40,
        );

        final unchanged = QueueEditChanges.between(
          original,
          const ValidatedQueueRules(
            nameAr: 'الاستقبال',
            nameEn: 'Reception',
            prefix: 'A',
            defaultServiceMinutes: 5,
            alertThreshold: 2,
            graceTimerMinutes: 3,
            capacityCap: 40,
          ),
        );
        expect(unchanged.isEmpty, isTrue);
        expect(unchanged.changedFields, isEmpty);

        final cleared = QueueEditChanges.between(
          original,
          const ValidatedQueueRules(
            nameAr: 'الاستقبال',
            nameEn: null,
            prefix: 'A',
            defaultServiceMinutes: 5,
            alertThreshold: 4,
            graceTimerMinutes: 3,
            capacityCap: null,
          ),
        );
        expect(cleared.isEmpty, isFalse);
        expect(cleared.changedFields, [
          QueueField.nameEn,
          QueueField.alertThreshold,
          QueueField.capacityCap,
        ]);
        expect(cleared.nameAr, isA<FieldKept<String?>>());
        expect(
          cleared.nameEn,
          isA<FieldSet<String?>>().having((p) => p.value, 'value', isNull),
        );
        expect(cleared.prefix, isNull);
        expect(cleared.alertThreshold, 4);
        expect(
          cleared.capacityCap,
          isA<FieldSet<int?>>().having((p) => p.value, 'value', isNull),
        );

        final updated = makeQueue(
          nameAr: 'الاستقبال',
          nameEn: null,
          prefix: 'A',
          defaultServiceMinutes: 5,
          alertThreshold: 4,
          graceTimerMinutes: 3,
          capacityCap: null,
        );
        expect(cleared.matchesQueue(original), isFalse);
        expect(cleared.matchesQueue(updated), isTrue);

        // Concurrent edit to an untouched field must not make an applied edit
        // look unsaved, and applyOnto must preserve the untouched field.
        final concurrentlyRenamed = makeQueue(
          nameAr: 'الاستقبال الرئيسي',
          nameEn: null,
          prefix: 'A',
          defaultServiceMinutes: 5,
          alertThreshold: 4,
          graceTimerMinutes: 3,
          capacityCap: null,
        );
        expect(cleared.matchesQueue(concurrentlyRenamed), isTrue);

        final unappliedWithOtherChange = makeQueue(
          nameAr: 'الاستقبال الرئيسي',
          nameEn: 'Reception',
          prefix: 'A',
          defaultServiceMinutes: 5,
          alertThreshold: 2,
          graceTimerMinutes: 3,
          capacityCap: 40,
        );
        expect(cleared.matchesQueue(unappliedWithOtherChange), isFalse);
        final merged = cleared.applyOnto(unappliedWithOtherChange);
        expect(merged.nameAr, 'الاستقبال الرئيسي');
        expect(merged.nameEn, isNull);
        expect(merged.alertThreshold, 4);
        expect(merged.capacityCap, isNull);
      },
    );
  });
}
