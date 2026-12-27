import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/organization/domain/organization_validation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('validateOrganizationDraft', () {
    test('accepts Arabic only with a category', () {
      final result = validateOrganizationDraft(
        const OrganizationDraft(
          nameAr: '  عيادة النيل  ',
          nameEn: '',
          category: OrganizationCategory.clinic,
        ),
      );
      expect(result.isValid, isTrue);
      expect(result.values!.nameAr, 'عيادة النيل');
      expect(result.values!.nameEn, isNull);
      expect(result.values!.category, OrganizationCategory.clinic);
    });

    test('accepts English only with a category', () {
      final result = validateOrganizationDraft(
        const OrganizationDraft(
          nameAr: '   ',
          nameEn: '  Nile Clinic  ',
          category: OrganizationCategory.clinic,
        ),
      );
      expect(result.isValid, isTrue);
      expect(result.values!.nameAr, isNull);
      expect(result.values!.nameEn, 'Nile Clinic');
    });

    test('accepts both names at exact 2 and 80 trimmed lengths', () {
      final maxName = 'A' * 80;
      final result = validateOrganizationDraft(
        OrganizationDraft(
          nameAr: ' د ',
          nameEn: '  $maxName  ',
          category: OrganizationCategory.other,
        ),
      );
      expect(result.isValid, isFalse);
      expect(
        result.errors[OrganizationField.nameAr],
        isA<OrgNameLengthError>(),
      );
      expect(result.errors[OrganizationField.nameEn], isNull);

      final valid = validateOrganizationDraft(
        OrganizationDraft(
          nameAr: ' دو ',
          nameEn: '  $maxName  ',
          category: OrganizationCategory.other,
        ),
      );
      expect(valid.isValid, isTrue);
      expect(valid.values!.nameAr, 'دو');
      expect(valid.values!.nameEn, maxName);
    });

    test(
      'rejects names shorter than 2 or longer than 80 trimmed characters',
      () {
        final tooLong = 'B' * 81;
        final result = validateOrganizationDraft(
          OrganizationDraft(
            nameAr: 'أ',
            nameEn: tooLong,
            category: OrganizationCategory.barbershop,
          ),
        );
        expect(result.isValid, isFalse);
        expect(
          result.errors[OrganizationField.nameAr],
          isA<OrgNameLengthError>(),
        );
        expect(
          result.errors[OrganizationField.nameEn],
          isA<OrgNameLengthError>(),
        );
      },
    );

    test('rejects control characters in names', () {
      final result = validateOrganizationDraft(
        const OrganizationDraft(
          nameAr: 'عيادة\nالنيل',
          nameEn: 'Nile\tClinic',
          category: OrganizationCategory.clinic,
        ),
      );
      expect(result.isValid, isFalse);
      expect(
        result.errors[OrganizationField.nameAr],
        isA<OrgNameControlCharsError>(),
      );
      expect(
        result.errors[OrganizationField.nameEn],
        isA<OrgNameControlCharsError>(),
      );
    });

    test('requires at least one name and puts error on primaryNameField', () {
      final enResult = validateOrganizationDraft(
        const OrganizationDraft(nameAr: '', nameEn: '   ', category: null),
        primaryNameField: OrganizationField.nameEn,
      );
      expect(enResult.isValid, isFalse);
      expect(
        enResult.errors[OrganizationField.nameEn],
        isA<BothOrgNamesEmptyError>(),
      );
      expect(
        enResult.errors[OrganizationField.category],
        isA<OrgCategoryRequiredError>(),
      );

      final arResult = validateOrganizationDraft(
        const OrganizationDraft(
          nameAr: '',
          nameEn: '',
          category: OrganizationCategory.universityOffice,
        ),
        primaryNameField: OrganizationField.nameAr,
      );
      expect(arResult.isValid, isFalse);
      expect(
        arResult.errors[OrganizationField.nameAr],
        isA<BothOrgNamesEmptyError>(),
      );
      expect(arResult.errors.containsKey(OrganizationField.nameEn), isFalse);
    });

    test('requires category even when names are valid', () {
      final result = validateOrganizationDraft(
        const OrganizationDraft(
          nameAr: '',
          nameEn: 'Nile Clinic',
          category: null,
        ),
      );
      expect(result.isValid, isFalse);
      expect(
        result.errors[OrganizationField.category],
        isA<OrgCategoryRequiredError>(),
      );
      expect(result.errors.length, 1);
    });

    test('maps API-04 invalid_input field wire names', () {
      expect(organizationFieldFromWireName('nameAr'), OrganizationField.nameAr);
      expect(organizationFieldFromWireName('nameEn'), OrganizationField.nameEn);
      expect(
        organizationFieldFromWireName('category'),
        OrganizationField.category,
      );
      expect(organizationFieldFromWireName('requestId'), isNull);
      expect(organizationFieldFromWireName(null), isNull);
    });
  });

  group('OrganizationEditChanges', () {
    final baseTime = DateTime.utc(2026, 12, 20, 12);
    Organization makeOrg({
      String? nameAr = 'عيادة النيل',
      String? nameEn = 'Nile Clinic',
      OrganizationCategory category = OrganizationCategory.clinic,
    }) => Organization(
      orgId: 'org_1',
      nameAr: nameAr,
      nameEn: nameEn,
      category: category,
      adminUid: 'admin_1',
      activeQueueCount: 1,
      staffCount: 0,
      createdAt: baseTime,
      updatedAt: baseTime,
    );

    test('reports empty when nothing changed', () {
      final org = makeOrg();
      final changes = OrganizationEditChanges.between(
        org,
        const ValidatedOrganization(
          nameAr: 'عيادة النيل',
          nameEn: 'Nile Clinic',
          category: OrganizationCategory.clinic,
        ),
      );
      expect(changes.isEmpty, isTrue);
      expect(changes.changedFields, isEmpty);
      expect(changes.nameAr, isA<FieldKept<String?>>());
      expect(changes.nameEn, isA<FieldKept<String?>>());
      expect(changes.category, isNull);
    });

    test('sends only changed English name and keeps Arabic and category', () {
      final org = makeOrg();
      final changes = OrganizationEditChanges.between(
        org,
        const ValidatedOrganization(
          nameAr: 'عيادة النيل',
          nameEn: 'New Nile Clinic',
          category: OrganizationCategory.clinic,
        ),
      );
      expect(changes.isEmpty, isFalse);
      expect(changes.changedFields, [OrganizationField.nameEn]);
      expect(changes.nameAr, isA<FieldKept<String?>>());
      expect((changes.nameEn as FieldSet<String?>).value, 'New Nile Clinic');
      expect(changes.category, isNull);
    });

    test('clearing Arabic name sends explicit null while keeping English', () {
      final org = makeOrg();
      final changes = OrganizationEditChanges.between(
        org,
        const ValidatedOrganization(
          nameAr: null,
          nameEn: 'Nile Clinic',
          category: OrganizationCategory.clinic,
        ),
      );
      expect(changes.changedFields, [OrganizationField.nameAr]);
      expect(changes.nameAr, isA<FieldSet<String?>>());
      expect((changes.nameAr as FieldSet<String?>).value, isNull);
      expect(changes.nameEn, isA<FieldKept<String?>>());
      expect(changes.category, isNull);
    });

    test('clearing English name sends explicit null while keeping Arabic', () {
      final org = makeOrg();
      final changes = OrganizationEditChanges.between(
        org,
        const ValidatedOrganization(
          nameAr: 'عيادة النيل',
          nameEn: null,
          category: OrganizationCategory.clinic,
        ),
      );
      expect(changes.changedFields, [OrganizationField.nameEn]);
      expect(changes.nameEn, isA<FieldSet<String?>>());
      expect((changes.nameEn as FieldSet<String?>).value, isNull);
      expect(changes.nameAr, isA<FieldKept<String?>>());
      expect(changes.category, isNull);
    });

    test('matchesOrganization checks only changed fields', () {
      final org = makeOrg();
      final changes = OrganizationEditChanges.between(
        org,
        const ValidatedOrganization(
          nameAr: 'عيادة النيل',
          nameEn: 'New Nile Clinic',
          category: OrganizationCategory.clinic,
        ),
      );
      final concurrentOtherField = makeOrg(
        nameAr: 'عيادة النيل الجديدة',
        nameEn: 'New Nile Clinic',
        category: OrganizationCategory.other,
      );
      expect(changes.matchesOrganization(concurrentOtherField), isTrue);
      expect(changes.matchesOrganization(org), isFalse);
    });

    test(
      'applyOnto merges pending edits onto a newer Organization snapshot',
      () {
        final org = makeOrg();
        final changes = OrganizationEditChanges.between(
          org,
          const ValidatedOrganization(
            nameAr: 'عيادة النيل',
            nameEn: 'New Nile Clinic',
            category: OrganizationCategory.clinic,
          ),
        );
        final newer = makeOrg(
          nameAr: 'عيادة المعادي',
          nameEn: 'Nile Clinic',
          category: OrganizationCategory.serviceCenter,
        );
        final merged = changes.applyOnto(newer);
        expect(merged.nameAr, 'عيادة المعادي');
        expect(merged.nameEn, 'New Nile Clinic');
        expect(merged.category, OrganizationCategory.serviceCenter);
      },
    );

    test('OrganizationDraft.fromOrganization populates nullable names', () {
      final draft = OrganizationDraft.fromOrganization(makeOrg(nameAr: null));
      expect(draft.nameAr, '');
      expect(draft.nameEn, 'Nile Clinic');
      expect(draft.category, OrganizationCategory.clinic);
    });
  });
}
