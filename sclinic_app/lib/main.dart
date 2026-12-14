import 'dart:io';
import 'dart:ui';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:sbs_edge_sync/sbs_edge_sync.dart';
import 'package:sbs_erp_security/sbs_erp_security.dart'
    show WindowsTlsHttpOverrides;
import 'package:sbs_erp_ui/sbs_erp_ui.dart';

import 'core/di/injection_container.dart';
import 'core/security/database_key_vault.dart';
import 'core/security/hardware_fingerprint_service.dart';
import 'core/security/license_api_client.dart';
import 'core/security/license_manager.dart';
import 'core/security/license_verifier.dart';
import 'core/security/monotonic_clock_guard.dart';
import 'core/security/native_security_bridge.dart';
import 'core/services/facility_config_controller.dart';
import 'core/services/reminder_scheduler_service.dart';
import 'core/services/sclinic_crash_reporter.dart';
import 'core/updates/app_update_models.dart';
import 'core/updates/app_update_service.dart';
import 'core/utils/app_storage_dir.dart';
import 'data/local/database.dart';
import 'data/local/database_encryption_migrator.dart';
import 'data/local/database_seeder.dart';
import 'presentation/blocs/auth/session_cubit.dart';
import 'presentation/blocs/license/license_cubit.dart';
import 'presentation/blocs/update/app_update_cubit.dart';
import 'presentation/router/app_router.dart';
import 'presentation/screens/license/database_unlock_screen.dart';
import 'presentation/theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  WindowsTlsHttpOverrides.install();

  final crashReporter = SClinicCrashReporter();
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    crashReporter.recordErrorFireAndForget(
      details.exception,
      details.stack,
      isFatal: true,
      route: 'flutter_error',
    );
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    crashReporter.recordErrorFireAndForget(
      error,
      stack,
      isFatal: true,
      route: 'platform_dispatcher',
    );
    return false;
  };

  // 1. Apply any verified staged desktop update BEFORE opening SQLCipher DB
  final updateService = AppUpdateService();
  final startupUpdateResult = await updateService.applyStagedUpdateOnStartup();
  if (startupUpdateResult.status == StagedUpdateApplyStatus.appliedAndExiting) {
    exit(0);
  }

  final dataDir = await resolveWritableAppDir('SClinic');
  final nativeBridge = MethodChannelNativeSecurityBridge();
  final hwService = HardwareFingerprintService(bridge: nativeBridge);
  final keyVault = DatabaseKeyVault(
    bridge: nativeBridge,
    fingerprintService: hwService,
  );
  final verifier = LicenseVerifier(fingerprintService: hwService);
  final clockGuard = MonotonicClockGuard(bridge: nativeBridge);
  final licenseManager = LicenseManager(
    fingerprintService: hwService,
    verifier: verifier,
    clockGuard: clockGuard,
    apiClient: LicenseApiClient(),
    dataDirPath: dataDir.path,
    bridge: nativeBridge,
  );

  final preEval = await licenseManager.evaluate();
  final dbFile = File(p.join(dataDir.path, 'sclinic.db'));
  final hw = await hwService.collect();
  crashReporter.setDeviceId(hw.displayDeviceCode);

  String? dekHex;
  String? unlockError;

  try {
    if (await keyVault.hasVault(dataDir.path)) {
      final dek = await keyVault.unlockDek(
        dataDirPath: dataDir.path,
        hw: hw,
        activeLicenseId: preEval.payload?.licenseId,
      );
      dekHex = DatabaseKeyVault.bytesToHex(dek);
    } else {
      final init = await keyVault.initializeNewVault(
        dataDirPath: dataDir.path,
        hw: hw,
        activeLicenseId: preEval.payload?.licenseId,
      );
      dekHex = init.dekHex;
    }

    if (await dbFile.exists() && dekHex.isNotEmpty) {
      await const DatabaseEncryptionMigrator().migrateIfPlaintext(
        dbFile: dbFile,
        dekHex: dekHex,
      );
    }
  } on DatabaseLockedDifferentHardwareException catch (e, st) {
    unlockError = e.message;
    dekHex = null;
    crashReporter.recordBusinessFailure(
      operation: 'sqlcipher_hardware_mismatch',
      error: e,
      stack: st,
    );
  } catch (e, st) {
    unlockError = 'تعذّر فتح خزنة المفاتيح المشفرة: $e';
    dekHex = null;
    crashReporter.recordBusinessFailure(
      operation: 'sqlcipher_unlock',
      error: e,
      stack: st,
    );
  }

  runApp(
    SClinicRootApp(
      dataDirPath: dataDir.path,
      keyVault: keyVault,
      nativeBridge: nativeBridge,
      hwService: hwService,
      licenseManager: licenseManager,
      updateService: updateService,
      startupUpdateResult: startupUpdateResult,
      crashReporter: crashReporter,
      initialDekHex: dekHex,
      initialUnlockError: unlockError,
    ),
  );
}

class SClinicRootApp extends StatefulWidget {
  const SClinicRootApp({
    super.key,
    required this.dataDirPath,
    required this.keyVault,
    required this.nativeBridge,
    required this.hwService,
    required this.licenseManager,
    required this.updateService,
    required this.startupUpdateResult,
    required this.crashReporter,
    this.initialDekHex,
    this.initialUnlockError,
  });

  final String dataDirPath;
  final DatabaseKeyVault keyVault;
  final NativeSecurityBridge nativeBridge;
  final HardwareFingerprintService hwService;
  final LicenseManager licenseManager;
  final AppUpdateService updateService;
  final StagedUpdateApplyResult startupUpdateResult;
  final SClinicCrashReporter crashReporter;
  final String? initialDekHex;
  final String? initialUnlockError;

  @override
  State<SClinicRootApp> createState() => _SClinicRootAppState();
}

class _SClinicRootAppState extends State<SClinicRootApp> {
  bool _ready = false;
  bool _locked = false;
  String? _unlockError;
  GoRouter? _router;
  AppDatabase? _db;

  @override
  void initState() {
    super.initState();
    _unlockError = widget.initialUnlockError;
    if (widget.initialDekHex == null ||
        widget.initialDekHex!.isEmpty ||
        _unlockError != null) {
      _unlockError ??= 'تعذّر فتح قاعدة البيانات المشفرة: مفتاح التشفير غير متاح.';
      _locked = true;
    } else {
      _bootWithDek(widget.initialDekHex);
    }
  }

  Future<void> _bootWithDek(String? dekHex) async {
    try {
      final db = AppDatabase(encryptionKeyHex: dekHex);
      await DatabaseSeeder(db).seedIfEmpty();
      final clinicName =
          await db.clinicSetupDao.getSetting('clinic_name_ar') ??
          'عيادة سويزات لطب الأسنان';

      await initDependencies(
        db: db,
        dataDirPath: widget.dataDirPath,
        keyVault: widget.keyVault,
        nativeBridge: widget.nativeBridge,
        hwService: widget.hwService,
        licenseManager: widget.licenseManager,
        updateService: widget.updateService,
        startupUpdateResult: widget.startupUpdateResult,
        crashReporter: widget.crashReporter,
        activeDekHex: dekHex,
      );

      await sl<LicenseCubit>().initialize();
      await sl<SessionCubit>().loadUsers();
      await sl<EdgeCloudBindingService>().init();
      sl<ReminderSchedulerService>().start();
      if (sl<EdgeCloudBindingService>().isLinked) {
        sl<EdgeSyncEngine>().start();
      }
      await sl<AppUpdateCubit>().initialize();
      await sl<FacilityConfigController>().reload();

      final router = buildAppRouter(
        sessionCubit: sl<SessionCubit>(),
        licenseCubit: sl<LicenseCubit>(),
        dataDirPath: widget.dataDirPath,
        activeDekHex: dekHex,
        clinicName: clinicName,
      );

      if (!mounted) {
        await db.close();
        return;
      }
      setState(() {
        _db = db;
        _router = router;
        _locked = false;
        _ready = true;
      });
    } catch (e, st) {
      widget.crashReporter.recordBusinessFailure(
        operation: 'db_boot',
        error: e,
        stack: st,
      );
      if (!mounted) return;
      setState(() {
        _unlockError = 'تعذّر بدء تشغيل قاعدة البيانات المشفرة: $e';
        _locked = true;
      });
    }
  }

  Future<void> _handleUnlockWithRecoveryKey(String key) async {
    try {
      final hw = await widget.hwService.collect();
      final eval = await widget.licenseManager.evaluate();
      final Uint8List dek = await widget.keyVault.unlockWithRecoveryKey(
        dataDirPath: widget.dataDirPath,
        recoveryKey: key,
        hw: hw,
        activeLicenseId: eval.payload?.licenseId,
      );
      await _bootWithDek(DatabaseKeyVault.bytesToHex(dek));
    } catch (e) {
      if (!mounted) return;
      setState(() => _unlockError = 'فشل فتح قاعدة البيانات: $e');
    }
  }

  @override
  void dispose() {
    if (sl.isRegistered<ReminderSchedulerService>()) {
      sl<ReminderSchedulerService>().stop();
    }
    if (sl.isRegistered<EdgeSyncEngine>()) {
      sl<EdgeSyncEngine>().stop();
    }
    _db?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_locked) {
      return MaterialApp(
        title: 'S-Clinic ERP',
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.desktopTheme,
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: DatabaseUnlockScreen(
            onUnlockWithRecoveryKey: _handleUnlockWithRecoveryKey,
            errorMessage: _unlockError,
          ),
        ),
      );
    }

    if (!_ready || _router == null) {
      return MaterialApp(
        title: 'S-Clinic ERP',
        theme: AppTheme.desktopTheme,
        home: const Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 14),
                  Text('جارٍ فتح وتجهيز S-Clinic المشفر...'),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final themeController =
        sl.isRegistered<ThemeModeController>() ? sl<ThemeModeController>() : null;

    Widget buildRouterApp(ThemeMode mode) => MaterialApp.router(
          title: 'S-Clinic ERP',
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: AppTheme.desktopTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: mode,
          routerConfig: _router!,
        );

    return MultiBlocProvider(
      providers: [
        BlocProvider<SessionCubit>.value(value: sl<SessionCubit>()),
        BlocProvider<LicenseCubit>.value(value: sl<LicenseCubit>()),
        BlocProvider<AppUpdateCubit>.value(value: sl<AppUpdateCubit>()),
      ],
      child: themeController == null
          ? buildRouterApp(ThemeMode.light)
          : ValueListenableBuilder<ThemeMode>(
              valueListenable: themeController,
              builder: (context, mode, _) => buildRouterApp(mode),
            ),
    );
  }
}
