import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:sbs_edge_sync/sbs_edge_sync.dart';

import '../../core/di/injection_container.dart';
import '../../core/printing/clinic_pdf_generators.dart';
import '../../core/printing/print_config_service.dart';
import '../../core/printing/universal_print_service.dart';
import '../../core/security/database_key_vault.dart';
import '../../core/security/native_security_bridge.dart';
import '../../core/security/role_permission_service.dart';
import '../../core/services/answer_machine_reminder_service.dart';
import '../../core/services/backup_service.dart';
import '../../core/services/facility_config_controller.dart';
import '../../core/services/reminder_template_engine.dart';
import '../../core/services/year_end_archive_service.dart';
import '../../data/local/daos/booking_dao.dart';
import '../../data/local/daos/clinic_setup_dao.dart';
import '../../data/local/daos/clinical_dao.dart';
import '../../data/local/daos/hospital_dao.dart';
import '../../data/local/daos/treasury_dao.dart';
import '../../domain/usecases/chart_tooth_usecase.dart';
import '../../domain/usecases/check_in_walk_in_usecase.dart';
import '../../domain/usecases/clinical_records_usecases.dart';
import '../../domain/usecases/close_shift_usecase.dart';
import '../../domain/usecases/open_shift_usecase.dart';
import '../../domain/usecases/register_patient_usecase.dart';
import '../../domain/usecases/restore_database_usecase.dart';
import '../../domain/usecases/treatment_plan_usecases.dart';
import '../../domain/usecases/treasury_usecases.dart';
import '../../domain/usecases/upsert_medical_history_usecase.dart';
import '../blocs/auth/session_cubit.dart';
import '../blocs/booking/booking_calendar_bloc.dart';
import '../blocs/cloud/cloud_sync_bloc.dart';
import '../blocs/license/license_cubit.dart';
import '../screens/auth/login_screen.dart';
import '../screens/booking/booking_calendar_screen.dart';
import '../screens/booking/reminders_recalls_screen.dart';
import '../screens/booking/waiting_queue_screen.dart';
import '../screens/cloud_settings/cloud_binding_screen.dart';
import '../screens/dashboard/dashboard_screen.dart';
import '../screens/hospital/generic_specialty_workspace_screen.dart';
import '../screens/hospital/hospital_config_screen.dart';
import '../screens/hospital/hospital_submodules_screens.dart';
import '../screens/license/database_unlock_screen.dart';
import '../screens/license/license_activation_screen.dart';
import '../screens/license/license_settings_screen.dart';
import '../screens/onboarding/quick_setup_wizard_screen.dart';
import '../screens/patients/patient_profile_screen.dart';
import '../screens/patients/patients_directory_screen.dart';
import '../screens/reports/analytics_reports_screen.dart';
import '../screens/settings/answer_machine_settings_screen.dart';
import '../screens/settings/backup_restore_screen.dart';
import '../screens/settings/lan_network_settings_screen.dart';
import '../screens/settings/printer_settings_screen.dart';
import '../screens/settings/system_settings_hub_screen.dart';
import '../screens/settings/users_cashboxes_screen.dart';
import '../screens/setup/chairs_management_screen.dart';
import '../screens/setup/provider_schedules_screen.dart';
import '../screens/setup/providers_management_screen.dart';
import '../screens/setup/services_catalog_screen.dart';
import '../screens/treasury/cashier_billing_screen.dart';
import '../screens/treasury/doctor_settlement_screen.dart';
import '../screens/treasury/expenses_consumables_screen.dart';
import '../screens/treasury/shifts_cashbox_screen.dart';
import '../widgets/app_shell.dart';
import 'route_access_guard.dart';

class _GoRouterRefreshMultiStream extends ChangeNotifier {
  _GoRouterRefreshMultiStream(List<Stream<dynamic>> streams) {
    for (final stream in streams) {
      _subs.add(stream.listen((_) => notifyListeners()));
    }
  }

  final List<StreamSubscription<dynamic>> _subs = [];

  void trigger() => notifyListeners();

  @override
  void dispose() {
    for (final sub in _subs) {
      sub.cancel();
    }
    super.dispose();
  }
}

/// Builds SClinic's [GoRouter] using [RouteAccessGuard] and [AppShell] (`SCL-T24`).
GoRouter buildAppRouter({
  required SessionCubit sessionCubit,
  required LicenseCubit licenseCubit,
  bool isDatabaseLocked = false,
  Future<void> Function(String recoveryKey)? onUnlockWithRecoveryKey,
  String? unlockErrorMessage,
  String dataDirPath = '',
  String? activeDekHex,
  String clinicName = 'عيادة سويزات لطب الأسنان',
}) {
  const guard = RouteAccessGuard();
  final facilityController = sl.isRegistered<FacilityConfigController>()
      ? sl<FacilityConfigController>()
      : null;
  final refreshListenable = _GoRouterRefreshMultiStream([
    sessionCubit.stream,
    licenseCubit.stream,
  ]);
  if (facilityController != null) {
    facilityController.addListener(refreshListenable.trigger);
  }

  final String initialLocation;
  if (isDatabaseLocked) {
    initialLocation = AppRoutes.unlock;
  } else if (licenseCubit.state.requiresActivationScreen) {
    initialLocation = AppRoutes.license;
  } else if (sessionCubit.state.isAuthenticated) {
    initialLocation = AppRoutes.dashboard;
  } else {
    initialLocation = AppRoutes.login;
  }

  return GoRouter(
    initialLocation: initialLocation,
    refreshListenable: refreshListenable,
    redirect: (context, state) {
      return guard.evaluateRedirect(
        location: state.matchedLocation,
        isDatabaseLocked: isDatabaseLocked,
        licenseState: licenseCubit.state,
        sessionState: sessionCubit.state,
        facilityConfig: facilityController?.value,
      );
    },
    routes: [
      GoRoute(
        path: AppRoutes.unlock,
        builder: (context, state) => DatabaseUnlockScreen(
          onUnlockWithRecoveryKey: onUnlockWithRecoveryKey ?? (_) async {},
          errorMessage: unlockErrorMessage,
        ),
      ),
      GoRoute(
        path: AppRoutes.license,
        builder: (context, state) => LicenseActivationScreen(
          bridge: sl.isRegistered<NativeSecurityBridge>()
              ? sl<NativeSecurityBridge>()
              : null,
        ),
      ),
      GoRoute(
        path: AppRoutes.login,
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (context, state) => QuickSetupWizardScreen(
          setupDao: sl<ClinicSetupDao>(),
          onFinished: () => context.go(AppRoutes.dashboard),
        ),
      ),
      ShellRoute(
        builder: (context, state, child) {
          final cloudLinked =
              sl.isRegistered<EdgeCloudBindingService>() &&
              sl<EdgeCloudBindingService>().isLinked;
          final pendingSync = sl.isRegistered<EdgeSyncEngine>()
              ? sl<EdgeSyncEngine>().status.pendingCount
              : 0;
          return AppShell(
            currentLocation: state.matchedLocation,
            clinicName: clinicName,
            cloudLinked: cloudLinked,
            pendingSyncCount: pendingSync,
            child: child,
          );
        },
        routes: [
          GoRoute(
            path: AppRoutes.dashboard,
            builder: (context, state) => DashboardScreen(
              bookingDao: sl<BookingDao>(),
              clinicalDao: sl<ClinicalDao>(),
              setupDao: sl<ClinicSetupDao>(),
              treasuryDao: sl<TreasuryDao>(),
              onNavigate: (route) => context.go(route),
            ),
          ),
          GoRoute(
            path: AppRoutes.calendar,
            builder: (context, state) => BlocProvider<BookingCalendarCubit>(
              create: (_) => sl<BookingCalendarCubit>(),
              child: BookingCalendarScreen(
                clinicalDao: sl<ClinicalDao>(),
                actorUserId: sessionCubit.state.currentUser?.id,
                onOpenPatientProfile: (id) =>
                    context.go(AppRoutes.patientProfile(id)),
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.queue,
            builder: (context, state) => WaitingQueueScreen(
              bookingDao: sl<BookingDao>(),
              clinicalDao: sl<ClinicalDao>(),
              setupDao: sl<ClinicSetupDao>(),
              checkInWalkIn: sl<CheckInWalkInUseCase>(),
              actorUserId: sessionCubit.state.currentUser?.id,
              onOpenPatientProfile: (id) =>
                  context.go(AppRoutes.patientProfile(id)),
            ),
          ),
          GoRoute(
            path: AppRoutes.reminders,
            builder: (context, state) => RemindersRecallsScreen(
              bookingDao: sl<BookingDao>(),
              clinicalDao: sl<ClinicalDao>(),
              reminderService: sl<AnswerMachineReminderService>(),
              templateEngine: sl<ReminderTemplateEngine>(),
              onBookRecall: (_) => context.go(AppRoutes.calendar),
            ),
          ),
          GoRoute(
            path: AppRoutes.patients,
            builder: (context, state) => PatientsDirectoryScreen(
              clinicalDao: sl<ClinicalDao>(),
              registerPatient: sl<RegisterPatientUseCase>(),
              actorUserId: sessionCubit.state.currentUser?.id,
              onOpenProfile: (id) => context.go(AppRoutes.patientProfile(id)),
            ),
          ),
          GoRoute(
            path: AppRoutes.patientProfilePattern,
            builder: (context, state) {
              final id = int.tryParse(state.pathParameters['id'] ?? '0') ?? 0;
              return PatientProfileScreen(
                patientId: id,
                clinicalDao: sl<ClinicalDao>(),
                bookingDao: sl<BookingDao>(),
                setupDao: sl<ClinicSetupDao>(),
                treasuryDao: sl<TreasuryDao>(),
                upsertMedicalHistory: sl<UpsertMedicalHistoryUseCase>(),
                chartTooth: sl<ChartToothUseCase>(),
                createPlan: sl<CreateTreatmentPlanUseCase>(),
                approvePlan: sl<ApproveTreatmentPlanUseCase>(),
                revisePlan: sl<ReviseTreatmentPlanUseCase>(),
                completeLine: sl<CompleteTreatmentLineUseCase>(),
                signProgressNote: sl<SignProgressNoteUseCase>(),
                issuePrescription: sl<IssuePrescriptionUseCase>(),
                signConsent: sl<SignConsentUseCase>(),
                attachFile: sl<AttachClinicalFileUseCase>(),
                actorUserId: sessionCubit.state.currentUser?.id,
                canViewClinicalNotes: sessionCubit.can(
                  AppCapability.viewClinicalNotes,
                ),
                canEditClinical:
                    sessionCubit.can(AppCapability.chartOdontogramAndPlans) ||
                    sessionCubit.can(AppCapability.signSoapAndPrescriptions),
              );
            },
          ),
          GoRoute(
            path: AppRoutes.billing,
            builder: (context, state) => CashierBillingScreen(
              treasuryDao: sl<TreasuryDao>(),
              clinicalDao: sl<ClinicalDao>(),
              setupDao: sl<ClinicSetupDao>(),
              recordPayment: sl<RecordPaymentUseCase>(),
              voidTransaction: sl<VoidTransactionUseCase>(),
              printService: sl<UniversalPrintService>(),
              pdfGenerators: sl<ClinicPdfGenerators>(),
              actorUserId: sessionCubit.state.currentUser?.id ?? 0,
            ),
          ),
          GoRoute(
            path: AppRoutes.shifts,
            builder: (context, state) => ShiftsCashboxScreen(
              treasuryDao: sl<TreasuryDao>(),
              openShift: sl<OpenShiftUseCase>(),
              closeShift: sl<CloseShiftUseCase>(),
              actorUserId: sessionCubit.state.currentUser?.id ?? 0,
            ),
          ),
          GoRoute(
            path: AppRoutes.settlements,
            builder: (context, state) => DoctorSettlementScreen(
              setupDao: sl<ClinicSetupDao>(),
              treasuryDao: sl<TreasuryDao>(),
              settleDoctor: sl<SettleDoctorUseCase>(),
              actorUserId: sessionCubit.state.currentUser?.id ?? 0,
            ),
          ),
          GoRoute(
            path: AppRoutes.expenses,
            builder: (context, state) => ExpensesConsumablesScreen(
              treasuryDao: sl<TreasuryDao>(),
              recordExpense: sl<RecordExpenseUseCase>(),
              issueConsumable: sl<IssueConsumableUseCase>(),
              actorUserId: sessionCubit.state.currentUser?.id ?? 0,
            ),
          ),
          GoRoute(
            path: AppRoutes.reports,
            builder: (context, state) => AnalyticsReportsScreen(
              setupDao: sl<ClinicSetupDao>(),
              treasuryDao: sl<TreasuryDao>(),
            ),
          ),
          GoRoute(
            path: AppRoutes.setupProviders,
            builder: (context, state) =>
                ProvidersManagementScreen(setupDao: sl<ClinicSetupDao>()),
          ),
          GoRoute(
            path: AppRoutes.setupChairs,
            builder: (context, state) =>
                ChairsManagementScreen(setupDao: sl<ClinicSetupDao>()),
          ),
          GoRoute(
            path: AppRoutes.setupServices,
            builder: (context, state) =>
                ServicesCatalogScreen(setupDao: sl<ClinicSetupDao>()),
          ),
          GoRoute(
            path: AppRoutes.setupSchedules,
            builder: (context, state) =>
                ProviderSchedulesScreen(setupDao: sl<ClinicSetupDao>()),
          ),
          GoRoute(
            path: AppRoutes.cloud,
            builder: (context, state) => BlocProvider<CloudSyncBloc>.value(
              value: sl<CloudSyncBloc>(),
              child: CloudBindingScreen(
                bindingService: sl<EdgeCloudBindingService>(),
                syncEngine: sl<EdgeSyncEngine>(),
              ),
            ),
          ),
          GoRoute(
            path: AppRoutes.settings,
            builder: (context, state) => const SystemSettingsHubScreen(),
          ),
          GoRoute(
            path: AppRoutes.settingsBackup,
            builder: (context, state) => BackupRestoreScreen(
              backupService: sl<BackupService>(),
              restoreUseCase: sl<RestoreDatabaseUseCase>(),
              archiveService: sl<YearEndArchiveService>(),
              keyVault: sl<DatabaseKeyVault>(),
              dataDirPath: dataDirPath,
              actorUserId: sessionCubit.state.currentUser?.id ?? 0,
              activeDekHex: activeDekHex,
            ),
          ),
          GoRoute(
            path: AppRoutes.settingsLan,
            builder: (context, state) =>
                LanNetworkSettingsScreen(coordinator: sl()),
          ),
          GoRoute(
            path: AppRoutes.settingsPrinters,
            builder: (context, state) =>
                PrinterSettingsScreen(configService: sl<PrintConfigService>()),
          ),
          GoRoute(
            path: AppRoutes.settingsUsers,
            builder: (context, state) => UsersCashboxesScreen(
              treasuryDao: sl<TreasuryDao>(),
              setupDao: sl<ClinicSetupDao>(),
            ),
          ),
          GoRoute(
            path: AppRoutes.settingsAnswerMachine,
            builder: (context, state) => AnswerMachineSettingsScreen(
              reminderService: sl<AnswerMachineReminderService>(),
              templateEngine: sl<ReminderTemplateEngine>(),
              setupDao: sl<ClinicSetupDao>(),
            ),
          ),
          GoRoute(
            path: AppRoutes.settingsLicense,
            builder: (context, state) => LicenseSettingsScreen(
              keyVault: sl<DatabaseKeyVault>(),
              dataDirPath: dataDirPath,
            ),
          ),
          GoRoute(
            path: AppRoutes.settingsHospitalConfig,
            builder: (context, state) => HospitalConfigScreen(
              facilityConfigController: sl<FacilityConfigController>(),
            ),
          ),
          GoRoute(
            path: AppRoutes.specialtyPattern,
            builder: (context, state) {
              final key = state.pathParameters['key'] ?? 'general';
              return GenericSpecialtyWorkspaceScreen(
                specialtyKey: key,
                hospitalDao: sl<HospitalDao>(),
                setupDao: sl<ClinicSetupDao>(),
                actorUserId: sessionCubit.state.currentUser?.id,
                onOpenPatientProfile: (id) =>
                    context.go(AppRoutes.patientProfile(id)),
              );
            },
          ),
          GoRoute(
            path: AppRoutes.hospitalLab,
            builder: (context, state) => HospitalOrderWorklistScreen(
              orderType: 'lab',
              titleAr: 'المعمل والتحاليل',
              subtitleAr: 'قائمة عمل طلبات التحاليل وإدخال النتائج',
              icon: Icons.science_outlined,
              hospitalDao: sl<HospitalDao>(),
            ),
          ),
          GoRoute(
            path: AppRoutes.hospitalRadiology,
            builder: (context, state) => HospitalOrderWorklistScreen(
              orderType: 'radiology',
              titleAr: 'الأشعة والتصوير',
              subtitleAr: 'قائمة عمل الأشعة والتقارير التشخيصية',
              icon: Icons.biotech_outlined,
              hospitalDao: sl<HospitalDao>(),
            ),
          ),
          GoRoute(
            path: AppRoutes.hospitalPharmacy,
            builder: (context, state) =>
                PharmacyDispensingScreen(hospitalDao: sl<HospitalDao>()),
          ),
          GoRoute(
            path: AppRoutes.hospitalOr,
            builder: (context, state) => HospitalOrderWorklistScreen(
              orderType: 'or_surgery',
              titleAr: 'العمليات الجراحية',
              subtitleAr: 'جدولة ومتابعة الحالات في غرف العمليات',
              icon: Icons.medical_information_outlined,
              hospitalDao: sl<HospitalDao>(),
            ),
          ),
          GoRoute(
            path: AppRoutes.hospitalInpatient,
            builder: (context, state) =>
                InpatientBoardScreen(hospitalDao: sl<HospitalDao>()),
          ),
          GoRoute(
            path: AppRoutes.hospitalEmergency,
            builder: (context, state) =>
                EmergencyBoardScreen(hospitalDao: sl<HospitalDao>()),
          ),
        ],
      ),
    ],
  );
}
