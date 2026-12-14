import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get_it/get_it.dart';
import 'package:path/path.dart' as p;
import 'package:sbs_edge_sync/sbs_edge_sync.dart';
import 'package:sbs_erp_ui/sbs_erp_ui.dart';

import '../../data/local/daos/booking_dao.dart';
import '../../data/local/daos/clinic_setup_dao.dart';
import '../../data/local/daos/clinical_dao.dart';
import '../../data/local/daos/hospital_dao.dart';
import '../../data/local/daos/sync_dao.dart';
import '../../data/local/daos/treasury_dao.dart';
import '../../data/local/database.dart';
import '../../domain/services/appointment_conflict_engine.dart';
import '../../domain/services/auto_schedule_generator_service.dart';
import '../../domain/services/slot_generator_service.dart';
import '../../domain/usecases/book_appointment_usecase.dart';
import '../../domain/usecases/cancel_appointment_usecase.dart';
import '../../domain/usecases/chart_tooth_usecase.dart';
import '../../domain/usecases/check_in_walk_in_usecase.dart';
import '../../domain/usecases/clinical_records_usecases.dart';
import '../../domain/usecases/close_shift_usecase.dart';
import '../../domain/usecases/open_shift_usecase.dart';
import '../../domain/usecases/register_patient_usecase.dart';
import '../../domain/usecases/reschedule_appointment_usecase.dart';
import '../../domain/usecases/restore_database_usecase.dart';
import '../../domain/usecases/transition_appointment_usecase.dart';
import '../../domain/usecases/treatment_plan_usecases.dart';
import '../../domain/usecases/treasury_usecases.dart';
import '../../domain/usecases/upsert_medical_history_usecase.dart';
import '../../presentation/blocs/auth/session_cubit.dart';
import '../../presentation/blocs/booking/booking_calendar_bloc.dart';
import '../../presentation/blocs/cloud/cloud_sync_bloc.dart';
import '../../presentation/blocs/license/license_cubit.dart';
import '../../presentation/blocs/update/app_update_cubit.dart';
import '../edge/sclinic_edge_outbox_store.dart';
import '../edge/sclinic_edge_sync_adapter.dart';
import '../lan/lan_delta_applier.dart';
import '../lan/lan_sync_client.dart';
import '../lan/lan_sync_coordinator.dart';
import '../lan/lan_sync_server.dart';
import '../printing/clinic_pdf_generators.dart';
import '../printing/print_config_service.dart';
import '../printing/universal_print_service.dart';
import '../security/audit_logger.dart';
import '../security/database_key_vault.dart';
import '../security/hardware_fingerprint_service.dart';
import '../security/license_manager.dart';
import '../security/license_policy_guard.dart';
import '../security/native_security_bridge.dart';
import '../security/role_permission_service.dart';
import '../services/answer_machine_reminder_service.dart';
import '../services/backup_service.dart';
import '../services/facility_config_controller.dart';
import '../services/outbox_enqueuer.dart';
import '../services/reminder_scheduler_service.dart';
import '../services/reminder_template_engine.dart';
import '../services/sclinic_crash_reporter.dart';
import '../services/year_end_archive_service.dart';
import '../updates/app_update_models.dart';
import '../updates/app_update_service.dart';

final GetIt sl = GetIt.instance;

/// Registers the full S-Clinic dependency graph (`SCL-T34`).
Future<void> initDependencies({
  required AppDatabase db,
  required String dataDirPath,
  required DatabaseKeyVault keyVault,
  required NativeSecurityBridge nativeBridge,
  required HardwareFingerprintService hwService,
  required LicenseManager licenseManager,
  required AppUpdateService updateService,
  StagedUpdateApplyResult? startupUpdateResult,
  SClinicCrashReporter? crashReporter,
  String? activeDekHex,
  EdgeSecureStorage? edgeSecureStorage,
  FlutterSecureStorage? secureStorage,
  Dio? dio,
}) async {
  await sl.reset(dispose: true);

  final themeController = ThemeModeController();
  try {
    await themeController.init();
  } catch (_) {}
  sl.registerSingleton<ThemeModeController>(themeController);

  sl.registerSingleton<SClinicCrashReporter>(
    crashReporter ?? SClinicCrashReporter(),
  );

  // Database & DAOs
  sl.registerSingleton<AppDatabase>(db);
  sl.registerSingleton<ClinicSetupDao>(db.clinicSetupDao);
  final facilityConfigController = FacilityConfigController(db.clinicSetupDao);
  sl.registerSingleton<FacilityConfigController>(facilityConfigController);
  sl.registerSingleton<BookingDao>(db.bookingDao);
  sl.registerSingleton<ClinicalDao>(db.clinicalDao);
  sl.registerSingleton<HospitalDao>(db.hospitalDao);
  sl.registerSingleton<TreasuryDao>(db.treasuryDao);
  sl.registerSingleton<SyncDao>(db.syncDao);

  // Security, Licensing & Audit
  sl.registerSingleton<NativeSecurityBridge>(nativeBridge);
  sl.registerSingleton<HardwareFingerprintService>(hwService);
  sl.registerSingleton<DatabaseKeyVault>(keyVault);
  sl.registerSingleton<LicenseManager>(licenseManager);
  sl.registerSingleton<RolePermissionService>(const RolePermissionService());
  sl.registerSingleton<AuditLogger>(AuditLogger(db));
  sl.registerSingleton<LicensePolicyGuard>(
    LicensePolicyGuard(manager: licenseManager, db: db),
  );

  // LAN Multi-PC Sync
  final lanApplier = LanDeltaApplier(db);
  final lanServer = LanSyncServer(
    db: db,
    applier: lanApplier,
    licenseGuard: sl<LicensePolicyGuard>(),
  );
  final lanClient = LanSyncClient(
    db: db,
    applier: lanApplier,
    fingerprintService: hwService,
    dio: dio,
  );
  final lanCoordinator = LanSyncCoordinator(
    syncDao: db.syncDao,
    server: lanServer,
    client: lanClient,
  );
  sl.registerSingleton<LanDeltaApplier>(lanApplier);
  sl.registerSingleton<LanSyncServer>(lanServer);
  sl.registerSingleton<LanSyncClient>(lanClient);
  sl.registerSingleton<LanSyncCoordinator>(lanCoordinator);
  sl.registerSingleton<LanOutboxRelay>(lanCoordinator);

  // Outbox & AnswerMachine Reminders
  sl.registerSingleton<OutboxEnqueuer>(
    OutboxEnqueuer(db.syncDao, lanRelay: lanCoordinator),
  );
  sl.registerSingleton<ReminderTemplateEngine>(
    ReminderTemplateEngine(db.clinicSetupDao),
  );
  sl.registerSingleton<AnswerMachineReminderService>(
    AnswerMachineReminderService(
      bookingDao: db.bookingDao,
      syncDao: db.syncDao,
      outboxEnqueuer: sl<OutboxEnqueuer>(),
      dio: dio,
      secureStorage: secureStorage,
    ),
  );
  sl.registerSingleton<ReminderSchedulerService>(
    ReminderSchedulerService(sl<AnswerMachineReminderService>()),
  );

  // Booking Domain Services
  sl.registerSingleton<AppointmentConflictEngine>(
    AppointmentConflictEngine(
      bookingDao: db.bookingDao,
      setupDao: db.clinicSetupDao,
      clinicalDao: db.clinicalDao,
    ),
  );
  sl.registerSingleton<SlotGeneratorService>(
    SlotGeneratorService(
      setupDao: db.clinicSetupDao,
      bookingDao: db.bookingDao,
    ),
  );

  // Printing & PDFs
  sl.registerSingleton<PrintConfigService>(PrintConfigService());
  sl.registerSingleton<UniversalPrintService>(UniversalPrintService());
  sl.registerSingleton<ClinicPdfGenerators>(
    ClinicPdfGenerators(printService: sl<UniversalPrintService>()),
  );

  // Backup, Restore, Archive & Auto-Updater
  sl.registerSingleton<BackupService>(BackupService(db));
  sl.registerSingleton<RestoreDatabaseUseCase>(
    RestoreDatabaseUseCase(
      db: db,
      backupService: sl<BackupService>(),
      auditLogger: sl<AuditLogger>(),
    ),
  );
  sl.registerSingleton<YearEndArchiveService>(YearEndArchiveService(db));
  sl.registerSingleton<AppUpdateService>(updateService);

  // Unified Edge Sync (`app_type = 'sclinic'`)
  const edgeConfig = EdgeAppConfig(
    appType: 'sclinic',
    displayNameAr: 'إس-كلينيك',
    displayNameEn: 'S-Clinic',
    defaultBootstrapScopes: SclinicEdgeSyncAdapter.allBootstrapScopes,
    supportedEventTypes: [
      'clinic.patient_upsert',
      'clinic.medical_history_upsert',
      'clinic.tooth_chart_upsert',
      'clinic.treatment_plan_upsert',
      'clinic.appointment_upsert',
      'clinic.visit_upsert',
      'clinic.visit_completed',
      'clinic.progress_note_signed',
      'clinic.prescription_issued',
      'clinic.consent_signed',
      'clinic.attachment_created',
      'clinic.payment',
      'clinic.expense',
      'clinic.doctor_settlement',
      'clinic.consumable_issue',
      'clinic.reminder_dispatch',
      'shift_close',
      'transaction_void',
    ],
    supportsCashbox: true,
    supportsWarehouse: false,
  );
  sl.registerSingleton<EdgeAppConfig>(edgeConfig);
  sl.registerSingleton<EdgeApiClient>(
    EdgeApiClient(baseUrl: edgeConfig.defaultBaseUrl, dio: dio),
  );
  sl.registerSingleton<EdgeCloudBindingService>(
    EdgeCloudBindingService(
      config: edgeConfig,
      apiClient: sl<EdgeApiClient>(),
      secureStorage: edgeSecureStorage,
      licenseTokenProvider: () => licenseManager.readStoredToken(),
      onBindingChanged: (bindingState) async {
        await db.syncDao.setSyncState(
          'is_linked',
          bindingState.isLinked ? 'true' : 'false',
        );
        await db.syncDao.setSyncState(
          'terminal_revoked',
          bindingState.isRevoked ? 'true' : 'false',
        );
      },
    ),
  );
  sl.registerSingleton<SclinicEdgeOutboxStore>(
    SclinicEdgeOutboxStore(db.syncDao),
  );
  sl.registerSingleton<SclinicEdgeSyncAdapter>(
    SclinicEdgeSyncAdapter(
      db: db,
      syncDao: db.syncDao,
      onSettingsSynced: () => facilityConfigController.reload(),
    ),
  );
  sl.registerSingleton<EdgeSyncEngine>(
    EdgeSyncEngine(
      config: edgeConfig,
      bindingService: sl<EdgeCloudBindingService>(),
      apiClient: sl<EdgeApiClient>(),
      outboxStore: sl<SclinicEdgeOutboxStore>(),
      adapter: sl<SclinicEdgeSyncAdapter>(),
    ),
  );

  // Domain UseCases
  sl.registerSingleton<BookAppointmentUseCase>(
    BookAppointmentUseCase(
      db: db,
      bookingDao: db.bookingDao,
      setupDao: db.clinicSetupDao,
      clinicalDao: db.clinicalDao,
      conflictEngine: sl<AppointmentConflictEngine>(),
      templateEngine: sl<ReminderTemplateEngine>(),
      reminderService: sl<AnswerMachineReminderService>(),
      outboxEnqueuer: sl<OutboxEnqueuer>(),
      auditLogger: sl<AuditLogger>(),
    ),
  );
  sl.registerLazySingleton<AutoScheduleGeneratorService>(
    () => AutoScheduleGeneratorService(
      slotGenerator: sl<SlotGeneratorService>(),
      bookAppointment: sl<BookAppointmentUseCase>(),
      setupDao: db.clinicSetupDao,
    ),
  );
  sl.registerSingleton<RescheduleAppointmentUseCase>(
    RescheduleAppointmentUseCase(
      db: db,
      bookingDao: db.bookingDao,
      setupDao: db.clinicSetupDao,
      clinicalDao: db.clinicalDao,
      conflictEngine: sl<AppointmentConflictEngine>(),
      templateEngine: sl<ReminderTemplateEngine>(),
      reminderService: sl<AnswerMachineReminderService>(),
      outboxEnqueuer: sl<OutboxEnqueuer>(),
      auditLogger: sl<AuditLogger>(),
    ),
  );
  sl.registerSingleton<TransitionAppointmentUseCase>(
    TransitionAppointmentUseCase(
      db: db,
      bookingDao: db.bookingDao,
      clinicalDao: db.clinicalDao,
      outboxEnqueuer: sl<OutboxEnqueuer>(),
      auditLogger: sl<AuditLogger>(),
    ),
  );
  sl.registerSingleton<CancelAppointmentUseCase>(
    CancelAppointmentUseCase(
      db: db,
      bookingDao: db.bookingDao,
      setupDao: db.clinicSetupDao,
      clinicalDao: db.clinicalDao,
      templateEngine: sl<ReminderTemplateEngine>(),
      reminderService: sl<AnswerMachineReminderService>(),
      outboxEnqueuer: sl<OutboxEnqueuer>(),
      auditLogger: sl<AuditLogger>(),
    ),
  );
  sl.registerSingleton<CheckInWalkInUseCase>(
    CheckInWalkInUseCase(
      db: db,
      bookingDao: db.bookingDao,
      clinicalDao: db.clinicalDao,
      outboxEnqueuer: sl<OutboxEnqueuer>(),
      auditLogger: sl<AuditLogger>(),
    ),
  );

  sl.registerSingleton<RegisterPatientUseCase>(
    RegisterPatientUseCase(
      db: db,
      clinicalDao: db.clinicalDao,
      outboxEnqueuer: sl<OutboxEnqueuer>(),
      auditLogger: sl<AuditLogger>(),
    ),
  );
  sl.registerSingleton<UpsertMedicalHistoryUseCase>(
    UpsertMedicalHistoryUseCase(
      db: db,
      clinicalDao: db.clinicalDao,
      outboxEnqueuer: sl<OutboxEnqueuer>(),
      auditLogger: sl<AuditLogger>(),
    ),
  );
  sl.registerSingleton<ChartToothUseCase>(
    ChartToothUseCase(
      db: db,
      clinicalDao: db.clinicalDao,
      outboxEnqueuer: sl<OutboxEnqueuer>(),
    ),
  );
  sl.registerSingleton<CreateTreatmentPlanUseCase>(
    CreateTreatmentPlanUseCase(
      db: db,
      clinicalDao: db.clinicalDao,
      setupDao: db.clinicSetupDao,
      outboxEnqueuer: sl<OutboxEnqueuer>(),
      auditLogger: sl<AuditLogger>(),
    ),
  );
  sl.registerSingleton<ApproveTreatmentPlanUseCase>(
    ApproveTreatmentPlanUseCase(
      db: db,
      clinicalDao: db.clinicalDao,
      outboxEnqueuer: sl<OutboxEnqueuer>(),
      auditLogger: sl<AuditLogger>(),
    ),
  );
  sl.registerSingleton<ReviseTreatmentPlanUseCase>(
    ReviseTreatmentPlanUseCase(
      db: db,
      clinicalDao: db.clinicalDao,
      setupDao: db.clinicSetupDao,
      outboxEnqueuer: sl<OutboxEnqueuer>(),
      auditLogger: sl<AuditLogger>(),
    ),
  );
  sl.registerSingleton<CompleteTreatmentLineUseCase>(
    CompleteTreatmentLineUseCase(
      db: db,
      clinicalDao: db.clinicalDao,
      setupDao: db.clinicSetupDao,
      bookingDao: db.bookingDao,
      outboxEnqueuer: sl<OutboxEnqueuer>(),
      auditLogger: sl<AuditLogger>(),
    ),
  );
  sl.registerSingleton<SignProgressNoteUseCase>(
    SignProgressNoteUseCase(
      db: db,
      clinicalDao: db.clinicalDao,
      setupDao: db.clinicSetupDao,
      outboxEnqueuer: sl<OutboxEnqueuer>(),
      auditLogger: sl<AuditLogger>(),
    ),
  );
  sl.registerSingleton<IssuePrescriptionUseCase>(
    IssuePrescriptionUseCase(
      db: db,
      clinicalDao: db.clinicalDao,
      outboxEnqueuer: sl<OutboxEnqueuer>(),
    ),
  );
  sl.registerSingleton<SignConsentUseCase>(
    SignConsentUseCase(
      db: db,
      clinicalDao: db.clinicalDao,
      outboxEnqueuer: sl<OutboxEnqueuer>(),
    ),
  );
  sl.registerSingleton<AttachClinicalFileUseCase>(
    AttachClinicalFileUseCase(
      db: db,
      clinicalDao: db.clinicalDao,
      outboxEnqueuer: sl<OutboxEnqueuer>(),
    ),
  );

  sl.registerSingleton<OpenShiftUseCase>(
    OpenShiftUseCase(
      db: db,
      treasuryDao: db.treasuryDao,
      permissionService: sl<RolePermissionService>(),
      auditLogger: sl<AuditLogger>(),
    ),
  );
  sl.registerSingleton<CloseShiftUseCase>(
    CloseShiftUseCase(
      db: db,
      treasuryDao: db.treasuryDao,
      permissionService: sl<RolePermissionService>(),
      auditLogger: sl<AuditLogger>(),
      outboxEnqueuer: sl<OutboxEnqueuer>(),
      onShiftClosedBackup: () async {
        await sl<BackupService>().createHotBackup(
          primaryDirPath: p.join(dataDirPath, 'backups'),
          keystorePath: keyVault.keystoreFileIn(dataDirPath).path,
          attachmentsDirPath: p.join(dataDirPath, 'Attachments'),
          trigger: BackupTriggerType.shiftClose,
        );
      },
    ),
  );
  sl.registerSingleton<RecordPaymentUseCase>(
    RecordPaymentUseCase(
      db: db,
      treasuryDao: db.treasuryDao,
      setupDao: db.clinicSetupDao,
      clinicalDao: db.clinicalDao,
      permissionService: sl<RolePermissionService>(),
      auditLogger: sl<AuditLogger>(),
      outboxEnqueuer: sl<OutboxEnqueuer>(),
    ),
  );
  sl.registerSingleton<VoidTransactionUseCase>(
    VoidTransactionUseCase(
      db: db,
      treasuryDao: db.treasuryDao,
      setupDao: db.clinicSetupDao,
      permissionService: sl<RolePermissionService>(),
      auditLogger: sl<AuditLogger>(),
      outboxEnqueuer: sl<OutboxEnqueuer>(),
    ),
  );
  sl.registerSingleton<RecordExpenseUseCase>(
    RecordExpenseUseCase(
      db: db,
      treasuryDao: db.treasuryDao,
      permissionService: sl<RolePermissionService>(),
      auditLogger: sl<AuditLogger>(),
      outboxEnqueuer: sl<OutboxEnqueuer>(),
    ),
  );
  sl.registerSingleton<SettleDoctorUseCase>(
    SettleDoctorUseCase(
      db: db,
      treasuryDao: db.treasuryDao,
      setupDao: db.clinicSetupDao,
      permissionService: sl<RolePermissionService>(),
      auditLogger: sl<AuditLogger>(),
      outboxEnqueuer: sl<OutboxEnqueuer>(),
    ),
  );
  sl.registerSingleton<IssueConsumableUseCase>(
    IssueConsumableUseCase(
      db: db,
      treasuryDao: db.treasuryDao,
      outboxEnqueuer: sl<OutboxEnqueuer>(),
    ),
  );

  // Presentation Cubits & Blocs
  sl.registerSingleton<SessionCubit>(
    SessionCubit(
      treasuryDao: db.treasuryDao,
      permissionService: sl<RolePermissionService>(),
    ),
  );
  sl.registerSingleton<LicenseCubit>(
    LicenseCubit(manager: licenseManager, db: db),
  );
  sl.registerSingleton<AppUpdateCubit>(
    AppUpdateCubit(
      service: updateService,
      startupApplyResult: startupUpdateResult,
    ),
  );
  sl.registerSingleton<CloudSyncBloc>(
    CloudSyncBloc(
      bindingService: sl<EdgeCloudBindingService>(),
      syncEngine: sl<EdgeSyncEngine>(),
      syncDao: db.syncDao,
    ),
  );
  sl.registerFactory<BookingCalendarCubit>(
    () => BookingCalendarCubit(
      setupDao: db.clinicSetupDao,
      bookingDao: db.bookingDao,
      clinicalDao: db.clinicalDao,
      slotGenerator: sl<SlotGeneratorService>(),
      autoScheduleGenerator: sl<AutoScheduleGeneratorService>(),
      bookAppointment: sl<BookAppointmentUseCase>(),
      rescheduleAppointment: sl<RescheduleAppointmentUseCase>(),
      transitionAppointment: sl<TransitionAppointmentUseCase>(),
      cancelAppointment: sl<CancelAppointmentUseCase>(),
    ),
  );
}
