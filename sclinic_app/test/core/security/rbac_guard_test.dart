import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/core/security/license_models.dart';
import 'package:sclinic_app/core/security/role_permission_service.dart';
import 'package:sclinic_app/data/local/database.dart';
import 'package:sclinic_app/domain/enums/sclinic_enums.dart';
import 'package:sclinic_app/domain/registry/medical_specialty_registry.dart';
import 'package:sclinic_app/presentation/blocs/auth/session_cubit.dart';
import 'package:sclinic_app/presentation/blocs/license/license_cubit.dart';
import 'package:sclinic_app/presentation/router/route_access_guard.dart';

User _makeUser(
  UserRole role, {
  int id = 1,
  int? cashboxId = 1,
  String permissionsJson = '[]',
  String? allowedSpecialtiesJson,
  String? allowedSubmodulesJson,
}) {
  final now = DateTime.utc(2026, 12, 3);
  return User(
    id: id,
    uuid: 'u-${role.name}-$id',
    username: '${role.name}_$id',
    passwordHash: 'hash',
    pinHash: 'pin',
    fullName: 'User ${role.name}',
    role: role.dbValue,
    assignedCashboxId: cashboxId,
    permissionsJson: permissionsJson,
    allowedSpecialtiesJson: allowedSpecialtiesJson,
    allowedSubmodulesJson: allowedSubmodulesJson,
    isActive: true,
    mustChangePassword: false,
    isSynced: false,
    updatedAt: now,
  );
}

void main() {
  const perms = RolePermissionService();
  const guard = RouteAccessGuard(permissionService: perms);

  group('6-role RBAC capability & route matrix', () {
    test('owner has full access across all capabilities and routes', () {
      final owner = _makeUser(UserRole.owner);
      for (final cap in AppCapability.values) {
        expect(perms.hasUserCapability(owner, cap), isTrue);
      }
      expect(guard.canAccessRoute(owner, AppRoutes.reports), isTrue);
      expect(guard.canAccessRoute(owner, AppRoutes.settlements), isTrue);
      expect(guard.canAccessRoute(owner, AppRoutes.settingsUsers), isTrue);
      expect(guard.canAccessRoute(owner, AppRoutes.cloud), isTrue);
    });

    test('receptionist accesses calendar/queue/patients/billing/shifts but NOT reports/settlements/settings', () {
      final rec = _makeUser(UserRole.receptionist);
      expect(guard.canAccessRoute(rec, AppRoutes.calendar), isTrue);
      expect(guard.canAccessRoute(rec, AppRoutes.queue), isTrue);
      expect(guard.canAccessRoute(rec, AppRoutes.reminders), isTrue);
      expect(guard.canAccessRoute(rec, AppRoutes.patients), isTrue);
      expect(guard.canAccessRoute(rec, AppRoutes.billing), isTrue);
      expect(guard.canAccessRoute(rec, AppRoutes.shifts), isTrue);

      expect(guard.canAccessRoute(rec, AppRoutes.reports), isFalse);
      expect(guard.canAccessRoute(rec, AppRoutes.settlements), isFalse);
      expect(guard.canAccessRoute(rec, AppRoutes.settingsUsers), isFalse);
      expect(guard.canAccessRoute(rec, AppRoutes.settingsBackup), isFalse);
      expect(guard.canAccessRoute(rec, AppRoutes.cloud), isFalse);
      expect(perms.hasUserCapability(rec, AppCapability.chartOdontogramAndPlans), isFalse);
      expect(perms.hasUserCapability(rec, AppCapability.viewExpectedCashDuringShift), isFalse);
    });

    test('doctor accesses clinical workflow, calendar, queue & patients but NOT cashbox or admin settings', () {
      final doc = _makeUser(UserRole.doctor, cashboxId: null);
      expect(guard.canAccessRoute(doc, AppRoutes.calendar), isTrue);
      expect(guard.canAccessRoute(doc, AppRoutes.queue), isTrue);
      expect(guard.canAccessRoute(doc, AppRoutes.patients), isTrue);
      expect(guard.canAccessRoute(doc, AppRoutes.patientProfile(12)), isTrue);
      expect(perms.hasUserCapability(doc, AppCapability.signSoapAndPrescriptions), isTrue);
      expect(perms.hasUserCapability(doc, AppCapability.chartOdontogramAndPlans), isTrue);

      expect(guard.canAccessRoute(doc, AppRoutes.billing), isFalse);
      expect(guard.canAccessRoute(doc, AppRoutes.shifts), isFalse);
      expect(guard.canAccessRoute(doc, AppRoutes.reports), isFalse);
      expect(guard.canAccessRoute(doc, AppRoutes.settings), isFalse);
      expect(
        () => perms.assertCashboxAccess(doc, 1),
        throwsA(isA<UnauthorizedCashboxAccessException>()),
      );
    });

    test('assistant can view queue/patients/odontogram chart but cannot sign SOAP or touch billing/settings', () {
      final asst = _makeUser(UserRole.assistant, cashboxId: null);
      expect(guard.canAccessRoute(asst, AppRoutes.queue), isTrue);
      expect(guard.canAccessRoute(asst, AppRoutes.patients), isTrue);
      expect(perms.hasUserCapability(asst, AppCapability.chartOdontogramAndPlans), isTrue);

      expect(perms.hasUserCapability(asst, AppCapability.signSoapAndPrescriptions), isFalse);
      expect(guard.canAccessRoute(asst, AppRoutes.billing), isFalse);
      expect(guard.canAccessRoute(asst, AppRoutes.reports), isFalse);
      expect(
        () => perms.assertCashboxAccess(asst, 1),
        throwsA(isA<UnauthorizedCashboxAccessException>()),
      );
    });

    test('cashier collects fees & manages own shift/cashbox ONLY and cannot view clinical notes or reports', () {
      final cashier = _makeUser(UserRole.cashier, cashboxId: 2);
      expect(guard.canAccessRoute(cashier, AppRoutes.billing), isTrue);
      expect(guard.canAccessRoute(cashier, AppRoutes.shifts), isTrue);
      expect(guard.canAccessRoute(cashier, AppRoutes.patients), isTrue);

      expect(guard.canAccessRoute(cashier, AppRoutes.reports), isFalse);
      expect(guard.canAccessRoute(cashier, AppRoutes.settlements), isFalse);
      expect(guard.canAccessRoute(cashier, AppRoutes.calendar), isFalse);
      expect(perms.hasUserCapability(cashier, AppCapability.viewClinicalNotes), isFalse);
      expect(perms.hasUserCapability(cashier, AppCapability.viewExpectedCashDuringShift), isFalse);

      perms.assertCashboxAccess(cashier, 2);
      expect(
        () => perms.assertCashboxAccess(cashier, 1),
        throwsA(isA<UnauthorizedCashboxAccessException>()),
      );
    });

    test('accountant accesses financial reports, settlements, expenses, voids & all cashboxes, not clinical', () {
      final acc = _makeUser(UserRole.accountant);
      expect(guard.canAccessRoute(acc, AppRoutes.reports), isTrue);
      expect(guard.canAccessRoute(acc, AppRoutes.settlements), isTrue);
      expect(guard.canAccessRoute(acc, AppRoutes.shifts), isTrue);
      expect(guard.canAccessRoute(acc, AppRoutes.expenses), isTrue);
      expect(guard.canAccessRoute(acc, AppRoutes.billing), isTrue);
      expect(perms.canViewExpectedCash(UserRole.accountant), isTrue);
      perms.assertCashboxAccess(acc, 99);

      expect(guard.canAccessRoute(acc, AppRoutes.calendar), isFalse);
      expect(guard.canAccessRoute(acc, AppRoutes.settingsBackup), isFalse);
    });

    test('evaluateRedirect handles locked DB, unlicensed state, unauthenticated user, and forbidden routes', () {
      final rec = _makeUser(UserRole.receptionist);
      final authed = SessionState(currentUser: rec);
      const validLicense = LicenseState(
        evaluation: LicenseEvaluation(status: LicenseStatus.valid),
      );

      // 1. Locked DB overrides everything -> /unlock
      expect(
        guard.evaluateRedirect(
          location: AppRoutes.dashboard,
          isDatabaseLocked: true,
          licenseState: validLicense,
          sessionState: authed,
        ),
        equals(AppRoutes.unlock),
      );

      // 2. Requires activation overrides auth -> /license
      const unlicensed = LicenseState(
        evaluation: LicenseEvaluation(status: LicenseStatus.unlicensed),
      );
      expect(
        guard.evaluateRedirect(
          location: AppRoutes.dashboard,
          isDatabaseLocked: false,
          licenseState: unlicensed,
          sessionState: authed,
        ),
        equals(AppRoutes.license),
      );

      // 3. Unauthenticated -> /login
      expect(
        guard.evaluateRedirect(
          location: AppRoutes.dashboard,
          isDatabaseLocked: false,
          licenseState: validLicense,
          sessionState: const SessionState(),
        ),
        equals(AppRoutes.login),
      );

      // 4. Forbidden role route -> /dashboard
      expect(
        guard.evaluateRedirect(
          location: AppRoutes.settlements,
          isDatabaseLocked: false,
          licenseState: validLicense,
          sessionState: authed,
        ),
        equals(AppRoutes.dashboard),
      );

      // 5. Allowed role route -> null (stay)
      expect(
        guard.evaluateRedirect(
          location: AppRoutes.calendar,
          isDatabaseLocked: false,
          licenseState: validLicense,
          sessionState: authed,
        ),
        isNull,
      );
    });
  });

  group('HIS-SHELL Double-Gate Visibility (Facility ∩ Role ∩ User Scope)', () {
    const hospitalConfig = FacilityConfig(
      profile: FacilityProfile.hospital,
      enabledSpecialties: {'dental', 'cardiology', 'pediatrics'},
      enabledSubModules: {'lab', 'pharmacy', 'inpatient', 'emergency'},
    );

    test('specialist doctor sees ONLY assigned specialty and cannot access others', () {
      final cardiologist = _makeUser(
        UserRole.doctor,
        cashboxId: null,
        allowedSpecialtiesJson: '["cardiology"]',
      );

      expect(
        perms.canAccessSpecialty(
          cardiologist,
          'cardiology',
          hospitalConfig.enabledSpecialties,
        ),
        isTrue,
      );
      expect(
        perms.canAccessSpecialty(
          cardiologist,
          'pediatrics',
          hospitalConfig.enabledSpecialties,
        ),
        isFalse,
      );
      expect(
        guard.canAccessRoute(
          cardiologist,
          AppRoutes.specialty('cardiology'),
          facilityConfig: hospitalConfig,
        ),
        isTrue,
      );
      expect(
        guard.canAccessRoute(
          cardiologist,
          AppRoutes.specialty('pediatrics'),
          facilityConfig: hospitalConfig,
        ),
        isFalse,
      );
    });

    test('custom department user accesses ONLY permitted hospital sub-module', () {
      final labTech = _makeUser(
        UserRole.assistant,
        cashboxId: null,
        permissionsJson: RolePermissionService.encodeCustomPermissions({
          AppCapability.manageLabWorklist,
          AppCapability.managePharmacyDispensing,
        }),
        allowedSubmodulesJson: '["lab"]',
      );

      expect(
        guard.canAccessRoute(
          labTech,
          AppRoutes.hospitalLab,
          facilityConfig: hospitalConfig,
        ),
        isTrue,
      );
      expect(
        guard.canAccessRoute(
          labTech,
          AppRoutes.hospitalPharmacy,
          facilityConfig: hospitalConfig,
        ),
        isFalse,
      );
      expect(
        guard.canAccessRoute(
          labTech,
          AppRoutes.hospitalEmergency,
          facilityConfig: hospitalConfig,
        ),
        isFalse,
      );
    });

    test('owner sees all facility-enabled specialties and sub-modules, never disabled ones', () {
      final owner = _makeUser(UserRole.owner);
      expect(
        guard.canAccessRoute(
          owner,
          AppRoutes.specialty('cardiology'),
          facilityConfig: hospitalConfig,
        ),
        isTrue,
      );
      expect(
        guard.canAccessRoute(
          owner,
          AppRoutes.specialty('neurology'),
          facilityConfig: hospitalConfig,
        ),
        isFalse,
      );
      expect(
        guard.canAccessRoute(
          owner,
          AppRoutes.hospitalLab,
          facilityConfig: hospitalConfig,
        ),
        isTrue,
      );
      expect(
        guard.canAccessRoute(
          owner,
          AppRoutes.hospitalRadiology,
          facilityConfig: hospitalConfig,
        ),
        isFalse,
      );
    });
  });
}
