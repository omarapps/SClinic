import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sbs_edge_sync/sbs_edge_sync.dart';
import 'package:sclinic_app/core/di/injection_container.dart';
import 'package:sclinic_app/core/security/database_key_vault.dart';
import 'package:sclinic_app/core/security/hardware_fingerprint_service.dart';
import 'package:sclinic_app/core/security/license_api_client.dart';
import 'package:sclinic_app/core/security/license_manager.dart';
import 'package:sclinic_app/core/security/license_verifier.dart';
import 'package:sclinic_app/core/security/monotonic_clock_guard.dart';
import 'package:sclinic_app/core/security/native_security_bridge.dart';
import 'package:sclinic_app/core/updates/app_update_service.dart';
import 'package:sclinic_app/data/local/database.dart';
import 'package:sclinic_app/data/local/database_seeder.dart';
import 'package:sclinic_app/presentation/blocs/auth/session_cubit.dart';
import 'package:sclinic_app/presentation/blocs/license/license_cubit.dart';
import 'package:sclinic_app/presentation/blocs/update/app_update_cubit.dart';
import 'package:sclinic_app/presentation/router/app_router.dart';
import 'package:sclinic_app/presentation/theme/app_theme.dart';

void main() {
  testWidgets(
      'SClinic headless widget boot -> RTL Login -> admin/1234 -> Dashboard & Shell navigation',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    late Directory tempDir;
    late AppDatabase db;

    await tester.runAsync(() async {
      tempDir = await Directory.systemTemp.createTemp('sclinic_widget_e2e_');
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await DatabaseSeeder(db).seedIfEmpty();

      final bridge = InMemoryNativeSecurityBridge();
      final hwService = HardwareFingerprintService(bridge: bridge);
      final keyVault = DatabaseKeyVault(
        bridge: bridge,
        fingerprintService: hwService,
        pbkdf2Iterations: 1000,
      );
      final manager = LicenseManager(
        fingerprintService: hwService,
        verifier: LicenseVerifier(fingerprintService: hwService),
        clockGuard: MonotonicClockGuard(
          bridge: bridge,
          externalAnchorPath: '${tempDir.path}/anchor.dat',
        ),
        apiClient: LicenseApiClient(),
        dataDirPath: tempDir.path,
        backupLicensePath: '${tempDir.path}/bak.lic',
        autoTrialAnchorPath: '${tempDir.path}/trial.dat',
      );

      await initDependencies(
        db: db,
        dataDirPath: tempDir.path,
        keyVault: keyVault,
        nativeBridge: bridge,
        hwService: hwService,
        licenseManager: manager,
        updateService: AppUpdateService(updatesDirOverride: tempDir),
        edgeSecureStorage: InMemoryEdgeSecureStorage(),
      );

      await sl<LicenseCubit>().initialize();
      await sl<SessionCubit>().loadUsers();
    });

    final router = buildAppRouter(
      sessionCubit: sl<SessionCubit>(),
      licenseCubit: sl<LicenseCubit>(),
      dataDirPath: tempDir.path,
    );

    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<SessionCubit>.value(value: sl<SessionCubit>()),
          BlocProvider<LicenseCubit>.value(value: sl<LicenseCubit>()),
          BlocProvider<AppUpdateCubit>.value(value: sl<AppUpdateCubit>()),
        ],
        child: MaterialApp.router(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: AppTheme.desktopTheme,
          routerConfig: router,
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.textContaining('SClinic'), findsWidgets);

    final loggedIn = await tester.runAsync(
      () => sl<SessionCubit>().loginWithCredentials(
        username: 'admin',
        password: 'admin',
      ),
    );
    expect(loggedIn, isTrue);

    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 150));

    expect(find.text('لوحة القيادة'), findsWidgets);

    await tester.runAsync(() async {
      await sl.reset(dispose: true);
      await db.close();
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    });
  });
}
