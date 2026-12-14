import '../../core/security/role_permission_service.dart';
import '../../data/local/database.dart';
import '../../domain/registry/medical_specialty_registry.dart';
import '../blocs/auth/session_cubit.dart';
import '../blocs/license/license_cubit.dart';

/// Canonical SClinic application route constants.
abstract final class AppRoutes {
  static const String unlock = '/unlock';
  static const String license = '/license';
  static const String login = '/login';
  static const String onboarding = '/onboarding';

  static const String dashboard = '/dashboard';
  static const String calendar = '/calendar';
  static const String queue = '/queue';
  static const String reminders = '/reminders';
  static const String patients = '/patients';
  static const String patientProfilePattern = '/patients/:id';
  static String patientProfile(int patientId) => '/patients/$patientId';

  static const String billing = '/billing';
  static const String shifts = '/shifts';
  static const String settlements = '/settlements';
  static const String expenses = '/expenses';
  static const String reports = '/reports';

  static const String setupProviders = '/setup/providers';
  static const String setupChairs = '/setup/chairs';
  static const String setupServices = '/setup/services';
  static const String setupSchedules = '/setup/schedules';

  static const String cloud = '/cloud';

  static const String settings = '/settings';
  static const String settingsBackup = '/settings/backup';
  static const String settingsLan = '/settings/lan';
  static const String settingsPrinters = '/settings/printers';
  static const String settingsUsers = '/settings/users';
  static const String settingsAnswerMachine = '/settings/answer-machine';
  static const String settingsLicense = '/settings/license';
  static const String settingsHospitalConfig = '/settings/hospital-config';

  // Hospital HIS — Specialty Workspaces & Clinical Sub-Modules
  static const String specialtyPattern = '/specialties/:key';
  static String specialty(String key) => '/specialties/$key';
  static const String hospitalLab = '/hospital/lab';
  static const String hospitalRadiology = '/hospital/radiology';
  static const String hospitalPharmacy = '/hospital/pharmacy';
  static const String hospitalOr = '/hospital/or';
  static const String hospitalInpatient = '/hospital/inpatient';
  static const String hospitalEmergency = '/hospital/emergency';
}

/// Evaluates startup, license, auth, and 6-role RBAC route guards cleanly
/// without requiring live widgets or BuildContext.
class RouteAccessGuard {
  const RouteAccessGuard({
    this.permissionService = const RolePermissionService(),
  });

  final RolePermissionService permissionService;

  static const Set<String> _publicRoutes = {
    AppRoutes.unlock,
    AppRoutes.license,
    AppRoutes.login,
  };

  /// Returns `null` when [location] is permitted, or the redirect target path.
  String? evaluateRedirect({
    required String location,
    required bool isDatabaseLocked,
    LicenseState? licenseState,
    required SessionState sessionState,
    FacilityConfig? facilityConfig,
  }) {
    if (isDatabaseLocked) {
      return location == AppRoutes.unlock ? null : AppRoutes.unlock;
    }

    if (location == AppRoutes.unlock) {
      if (licenseState != null && licenseState.requiresActivationScreen) {
        return AppRoutes.license;
      }
      return sessionState.isAuthenticated
          ? AppRoutes.dashboard
          : AppRoutes.login;
    }

    if (licenseState != null &&
        licenseState.requiresActivationScreen &&
        location != AppRoutes.license) {
      return AppRoutes.license;
    }

    if (!sessionState.isAuthenticated) {
      if (location == AppRoutes.license || location == AppRoutes.login) {
        return null;
      }
      return AppRoutes.login;
    }

    if (location == AppRoutes.login ||
        (location == AppRoutes.license &&
            !(licenseState?.requiresActivationScreen ?? false))) {
      return AppRoutes.dashboard;
    }

    if (_publicRoutes.contains(location) || location == AppRoutes.dashboard) {
      return null;
    }

    if (location == AppRoutes.onboarding) {
      final user = sessionState.currentUser!;
      return permissionService.hasUserCapability(
        user,
        AppCapability.manageClinicSetup,
      )
          ? null
          : AppRoutes.dashboard;
    }

    final user = sessionState.currentUser!;
    if (!canAccessRoute(user, location, facilityConfig: facilityConfig)) {
      return AppRoutes.dashboard;
    }
    return null;
  }

  /// Checks whether [user] has capability and facility/user scope to visit [location].
  bool canAccessRoute(
    User user,
    String location, {
    FacilityConfig? facilityConfig,
  }) {
    final normalized = _normalizeRoute(location);
    final allowedCaps = requiredCapabilitiesForRoute(normalized);
    if (allowedCaps != null &&
        !allowedCaps.any((cap) => permissionService.hasUserCapability(user, cap))) {
      return false;
    }

    if (facilityConfig != null) {
      if (normalized.startsWith('/specialties/')) {
        final key = normalized.substring('/specialties/'.length);
        return permissionService.canAccessSpecialty(
          user,
          key,
          facilityConfig.enabledSpecialties,
        );
      }
      final subKey = _subModuleKeyForRoute(normalized);
      if (subKey != null) {
        return permissionService.canAccessSubModule(
          user,
          subKey,
          facilityConfig.enabledSubModules,
        );
      }
    }

    return true;
  }

  static String? _subModuleKeyForRoute(String normalized) {
    return switch (normalized) {
      AppRoutes.hospitalLab => 'lab',
      AppRoutes.hospitalRadiology => 'radiology',
      AppRoutes.hospitalPharmacy => 'pharmacy',
      AppRoutes.hospitalOr => 'or_surgery',
      AppRoutes.hospitalInpatient => 'inpatient',
      AppRoutes.hospitalEmergency => 'emergency',
      _ => null,
    };
  }

  /// Required capability list (OR-semantics) per route prefix. Returns `null`
  /// when any authenticated user may open the route.
  static List<AppCapability>? requiredCapabilitiesForRoute(String location) {
    final normalized = _normalizeRoute(location);
    if (normalized == AppRoutes.dashboard || _publicRoutes.contains(normalized)) {
      return null;
    }
    if (normalized == AppRoutes.calendar ||
        normalized == AppRoutes.queue ||
        normalized == AppRoutes.reminders) {
      return const [AppCapability.manageBookingsAndQueue];
    }
    if (normalized == AppRoutes.patients ||
        normalized.startsWith('/patients/')) {
      return const [AppCapability.managePatients];
    }
    if (normalized == AppRoutes.billing) {
      return const [AppCapability.collectFees];
    }
    if (normalized == AppRoutes.shifts) {
      return const [
        AppCapability.closeOwnShift,
        AppCapability.viewAllCashboxes,
      ];
    }
    if (normalized == AppRoutes.settlements) {
      return const [AppCapability.settleDoctors];
    }
    if (normalized == AppRoutes.expenses) {
      return const [
        AppCapability.collectFees,
        AppCapability.viewAllCashboxes,
        AppCapability.voidReceiptOrDiscount,
      ];
    }
    if (normalized == AppRoutes.reports) {
      return const [AppCapability.viewFinancialReports];
    }
    if (normalized == AppRoutes.setupProviders ||
        normalized == AppRoutes.setupChairs ||
        normalized == AppRoutes.setupServices ||
        normalized == AppRoutes.setupSchedules ||
        normalized == AppRoutes.onboarding) {
      return const [AppCapability.manageClinicSetup];
    }
    if (normalized == AppRoutes.settingsPrinters) {
      return const [
        AppCapability.manageClinicSetup,
        AppCapability.manageCloudAndSystem,
      ];
    }
    if (normalized == AppRoutes.cloud ||
        normalized == AppRoutes.settings ||
        normalized.startsWith('/settings/')) {
      return const [AppCapability.manageCloudAndSystem];
    }
    if (normalized.startsWith('/specialties/')) {
      return const [
        AppCapability.manageSpecialtyEncounters,
        AppCapability.viewClinicalNotes,
      ];
    }
    if (normalized == AppRoutes.hospitalLab) {
      return const [AppCapability.manageLabWorklist];
    }
    if (normalized == AppRoutes.hospitalRadiology) {
      return const [AppCapability.manageRadiologyWorklist];
    }
    if (normalized == AppRoutes.hospitalPharmacy) {
      return const [AppCapability.managePharmacyDispensing];
    }
    if (normalized == AppRoutes.hospitalOr) {
      return const [AppCapability.manageOrBoard];
    }
    if (normalized == AppRoutes.hospitalInpatient) {
      return const [AppCapability.manageInpatient];
    }
    if (normalized == AppRoutes.hospitalEmergency) {
      return const [AppCapability.manageEmergency];
    }
    return null;
  }

  static String _normalizeRoute(String raw) {
    final q = raw.indexOf('?');
    final clean = q >= 0 ? raw.substring(0, q) : raw;
    if (clean.length > 1 && clean.endsWith('/')) {
      return clean.substring(0, clean.length - 1);
    }
    return clean;
  }
}
