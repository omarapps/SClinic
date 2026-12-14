import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:sbs_erp_ui/sbs_erp_ui.dart';

import '../../core/di/injection_container.dart';
import '../../core/security/license_models.dart';
import '../../core/security/role_permission_service.dart';
import '../../core/services/facility_config_controller.dart';
import '../../core/utils/arabic_labels.dart';
import '../../data/local/database.dart';
import '../../domain/registry/medical_specialty_registry.dart';
import '../blocs/auth/session_cubit.dart';
import '../blocs/license/license_cubit.dart';
import '../blocs/update/app_update_cubit.dart';
import '../router/route_access_guard.dart';

class _NavItem {
  const _NavItem({
    required this.route,
    required this.label,
    required this.icon,
    this.requiredCaps,
  });

  final String route;
  final String label;
  final IconData icon;
  final List<AppCapability>? requiredCaps;
}

class _NavSection {
  const _NavSection({required this.title, required this.items});

  final String title;
  final List<_NavItem> items;
}

/// Persistent RTL responsive desktop/tablet navigation shell for SClinic,
/// powered by [UnifiedAppShell] and SAcademy's color system.
class AppShell extends StatelessWidget {
  const AppShell({
    super.key,
    required this.currentLocation,
    required this.child,
    this.clinicName = 'عيادة سويزات لطب الأسنان',
    this.pendingSyncCount = 0,
    this.pendingReminderCount = 0,
    this.cloudLinked = false,
  });

  final String currentLocation;
  final Widget child;
  final String clinicName;
  final int pendingSyncCount;
  final int pendingReminderCount;
  final bool cloudLinked;

  static const List<_NavSection> _sections = [
    _NavSection(
      title: 'الاستقبال والمواعيد',
      items: [
        _NavItem(
          route: AppRoutes.dashboard,
          label: 'لوحة القيادة',
          icon: Icons.dashboard_outlined,
        ),
        _NavItem(
          route: AppRoutes.calendar,
          label: 'تقويم المواعيد',
          icon: Icons.calendar_month_outlined,
          requiredCaps: [AppCapability.manageBookingsAndQueue],
        ),
        _NavItem(
          route: AppRoutes.queue,
          label: 'طابور الانتظار',
          icon: Icons.queue_outlined,
          requiredCaps: [AppCapability.manageBookingsAndQueue],
        ),
        _NavItem(
          route: AppRoutes.reminders,
          label: 'التذكيرات والاستدعاء',
          icon: Icons.notifications_active_outlined,
          requiredCaps: [AppCapability.manageBookingsAndQueue],
        ),
      ],
    ),
    _NavSection(
      title: 'المرضى والعيادة',
      items: [
        _NavItem(
          route: AppRoutes.patients,
          label: 'ملفات المرضى والأسنان',
          icon: Icons.medical_information_outlined,
          requiredCaps: [AppCapability.managePatients],
        ),
        _NavItem(
          route: AppRoutes.setupProviders,
          label: 'الأطباء والجداول',
          icon: Icons.badge_outlined,
          requiredCaps: [AppCapability.manageClinicSetup],
        ),
        _NavItem(
          route: AppRoutes.setupChairs,
          label: 'كراسي الأسنان',
          icon: Icons.chair_alt_outlined,
          requiredCaps: [AppCapability.manageClinicSetup],
        ),
        _NavItem(
          route: AppRoutes.setupServices,
          label: 'الخدمات والتسعير',
          icon: Icons.design_services_outlined,
          requiredCaps: [AppCapability.manageClinicSetup],
        ),
        _NavItem(
          route: AppRoutes.setupSchedules,
          label: 'جداول عمل الأطباء',
          icon: Icons.schedule_outlined,
          requiredCaps: [AppCapability.manageClinicSetup],
        ),
      ],
    ),
    _NavSection(
      title: 'الخزينة والمالية',
      items: [
        _NavItem(
          route: AppRoutes.billing,
          label: 'تحصيل الفواتير',
          icon: Icons.point_of_sale_outlined,
          requiredCaps: [AppCapability.collectFees],
        ),
        _NavItem(
          route: AppRoutes.shifts,
          label: 'الورديات والخزائن',
          icon: Icons.lock_clock_outlined,
          requiredCaps: [
            AppCapability.closeOwnShift,
            AppCapability.viewAllCashboxes,
          ],
        ),
        _NavItem(
          route: AppRoutes.settlements,
          label: 'تسويات الأطباء',
          icon: Icons.account_balance_wallet_outlined,
          requiredCaps: [AppCapability.settleDoctors],
        ),
        _NavItem(
          route: AppRoutes.expenses,
          label: 'المصروفات والمستهلكات',
          icon: Icons.inventory_2_outlined,
          requiredCaps: [
            AppCapability.collectFees,
            AppCapability.viewAllCashboxes,
            AppCapability.voidReceiptOrDiscount,
          ],
        ),
        _NavItem(
          route: AppRoutes.reports,
          label: 'التقارير والتحليلات',
          icon: Icons.analytics_outlined,
          requiredCaps: [AppCapability.viewFinancialReports],
        ),
      ],
    ),
    _NavSection(
      title: 'السحابة والإعدادات',
      items: [
        _NavItem(
          route: AppRoutes.cloud,
          label: 'الربط السحابي (SBS)',
          icon: Icons.cloud_sync_outlined,
          requiredCaps: [AppCapability.manageCloudAndSystem],
        ),
        _NavItem(
          route: AppRoutes.settings,
          label: 'إعدادات النظام',
          icon: Icons.settings_outlined,
          requiredCaps: [AppCapability.manageCloudAndSystem],
        ),
      ],
    ),
  ];

  bool _canShowItem(SessionCubit session, _NavItem item) {
    final caps = item.requiredCaps;
    if (caps == null || caps.isEmpty) return true;
    return caps.any(session.can);
  }

  @override
  Widget build(BuildContext context) {
    final sessionCubit = context.watch<SessionCubit>();
    final session = sessionCubit.state;
    final license = context.watch<LicenseCubit?>()?.state;
    final updateState = context.watch<AppUpdateCubit?>()?.state;
    final user = session.currentUser;
    final openShift = session.openShift;
    final roleName = user != null ? ArabicLabels.role(user.role) : '';
    final tokens = SbsErpTokens.of(context);
    final facilityController = sl.isRegistered<FacilityConfigController>()
        ? sl<FacilityConfigController>()
        : null;

    if (facilityController == null) {
      return _buildShell(
        context,
        sessionCubit: sessionCubit,
        user: user,
        openShift: openShift,
        license: license,
        updateState: updateState,
        roleName: roleName,
        tokens: tokens,
        facilityConfig: const FacilityConfig(),
      );
    }

    return ValueListenableBuilder<FacilityConfig>(
      valueListenable: facilityController,
      builder: (context, facilityConfig, _) => _buildShell(
        context,
        sessionCubit: sessionCubit,
        user: user,
        openShift: openShift,
        license: license,
        updateState: updateState,
        roleName: roleName,
        tokens: tokens,
        facilityConfig: facilityConfig,
      ),
    );
  }

  Widget _buildShell(
    BuildContext context, {
    required SessionCubit sessionCubit,
    required User? user,
    required Shift? openShift,
    required LicenseState? license,
    required AppUpdateState? updateState,
    required String roleName,
    required SbsErpTokens tokens,
    required FacilityConfig facilityConfig,
  }) {
    final permService = sl.isRegistered<RolePermissionService>()
        ? sl<RolePermissionService>()
        : const RolePermissionService();
    final isDentalOnly = facilityConfig.enabledSpecialties.length == 1 &&
        facilityConfig.enabledSpecialties.contains('dental');

    final visibleSections = <SbsNavSection>[];
    for (final section in _sections) {
      final items = section.items
          .where((item) => _canShowItem(sessionCubit, item))
          .map((item) {
            var label = item.label;
            if (!isDentalOnly) {
              if (item.route == AppRoutes.patients) {
                label = 'ملفات المرضى (EMR)';
              } else if (item.route == AppRoutes.setupChairs) {
                label = 'الكراسي والغرف';
              }
            }
            return SbsNavItem(
              id: item.route,
              label: label,
              icon: item.icon,
              matchPrefixes: item.route == AppRoutes.patients
                  ? const [AppRoutes.patients]
                  : const [],
            );
          })
          .toList();
      if (items.isNotEmpty) {
        visibleSections.add(SbsNavSection(title: section.title, items: items));
      }
    }

    if (user != null) {
      final specialtyItems = <SbsNavItem>[];
      for (final sp in MedicalSpecialtyRegistry.specialties) {
        if (sp.key == 'dental') continue;
        if (permService.canAccessSpecialty(
          user,
          sp.key,
          facilityConfig.enabledSpecialties,
        )) {
          specialtyItems.add(
            SbsNavItem(
              id: AppRoutes.specialty(sp.key),
              label: sp.labelAr,
              icon: _iconForSpecialty(sp.key),
            ),
          );
        }
      }
      if (specialtyItems.isNotEmpty) {
        visibleSections.insert(
          visibleSections.length > 2 ? 2 : visibleSections.length,
          SbsNavSection(title: 'العيادات التخصصية', items: specialtyItems),
        );
      }

      final subModuleItems = <SbsNavItem>[];
      for (final sub in MedicalSpecialtyRegistry.subModules) {
        if (permService.canAccessSubModule(
          user,
          sub.key,
          facilityConfig.enabledSubModules,
        )) {
          subModuleItems.add(
            SbsNavItem(
              id: sub.route,
              label: sub.labelAr,
              icon: _iconForSubModule(sub.key),
            ),
          );
        }
      }
      if (subModuleItems.isNotEmpty) {
        visibleSections.insert(
          visibleSections.length > 3 ? 3 : visibleSections.length,
          SbsNavSection(title: 'أقسام المستشفى المساندة', items: subModuleItems),
        );
      }
    }

    final topBanners = <SbsShellBanner>[];
    if (license != null && license.isReadOnlyExpired) {
      topBanners.add(
        SbsShellBanner(
          tone: SbsBannerTone.warning,
          icon: Icons.warning_amber_rounded,
          message: license.evaluation.messageAr ??
              'الترخيص منتهي — النظام في وضع القراءة فقط',
          actionLabel: 'تفعيل الآن',
          onAction: () => context.go(AppRoutes.license),
        ),
      );
    }

    final bottomBanners = <SbsShellBanner>[];
    if (updateState != null &&
        (updateState.showStagedBanner || updateState.showJustUpdatedBanner)) {
      final isJustUpdated = updateState.showJustUpdatedBanner;
      final staged = updateState.stagedUpdate;
      final isMandatory = !isJustUpdated && (staged?.mandatory ?? false);
      bottomBanners.add(
        SbsShellBanner(
          tone: isJustUpdated
              ? SbsBannerTone.success
              : isMandatory
                  ? SbsBannerTone.warning
                  : SbsBannerTone.info,
          icon: isJustUpdated
              ? Icons.verified_outlined
              : Icons.system_update_alt_rounded,
          message: isJustUpdated
              ? 'تم تحديث SClinic بنجاح إلى الإصدار v${updateState.justUpdatedVersion}.'
              : 'تم تجهيز التحديث الجديد (v${staged!.version}) — سيتم تطبيقه تلقائياً عند إعادة التشغيل.',
          dismissLabel: !isMandatory ? 'إخفاء' : null,
          onDismiss: !isMandatory && sl.isRegistered<AppUpdateCubit>()
              ? () => sl<AppUpdateCubit>().dismissBanner()
              : null,
        ),
      );
    }

    final topBarActions = <Widget>[
      SbsStatusPill(
        icon: openShift != null
            ? Icons.lock_open_rounded
            : Icons.lock_outline_rounded,
        color: openShift != null ? tokens.success : tokens.textSecondary,
        label: openShift != null ? 'وردية #${openShift.id}' : 'بدون وردية',
        tooltip: openShift != null
            ? 'الوردية رقم #${openShift.id} مفتوحة'
            : 'لا توجد وردية مفتوحة حالياً',
        onTap: sessionCubit.can(AppCapability.closeOwnShift)
            ? () => context.go(AppRoutes.shifts)
            : null,
      ),
      if (sessionCubit.can(AppCapability.manageBookingsAndQueue))
        Tooltip(
          message: 'تذكيرات AnswerMachine المنتظرة: $pendingReminderCount',
          child: IconButton(
            onPressed: () => context.go(AppRoutes.reminders),
            icon: Badge(
              isLabelVisible: pendingReminderCount > 0,
              label: Text('$pendingReminderCount'),
              child: const Icon(Icons.notifications_outlined, size: 20),
            ),
          ),
        ),
      SbsStatusPill(
        icon: cloudLinked
            ? Icons.cloud_done_outlined
            : Icons.cloud_off_outlined,
        color: pendingSyncCount > 0
            ? tokens.warning
            : (cloudLinked ? tokens.primary : tokens.textSecondary),
        label: pendingSyncCount > 0
            ? '$pendingSyncCount معلق'
            : (cloudLinked ? 'سحابي: متصل' : 'وضع محلي'),
        tooltip: cloudLinked
            ? 'مرتبط بـ SBS Edge — معلق: $pendingSyncCount'
            : 'وضع محلي غير مرتبط بالسحابة',
        onTap: sessionCubit.can(AppCapability.manageCloudAndSystem)
            ? () => context.go(AppRoutes.cloud)
            : null,
      ),
      if (sl.isRegistered<ThemeModeController>())
        SbsThemeToggleButton(
          controller: sl<ThemeModeController>(),
          compact: true,
        ),
      PopupMenuButton<String>(
        tooltip: 'تبديل المستخدم أو تسجيل الخروج',
        onSelected: (value) {
          if (value == 'logout' || value == 'switch') {
            context.read<SessionCubit>().logout();
            context.go(AppRoutes.login);
          }
        },
        itemBuilder: (_) => const [
          PopupMenuItem(
            value: 'switch',
            child: Row(
              children: [
                Icon(Icons.switch_account_outlined, size: 18),
                SizedBox(width: 8),
                Text('تبديل سريع (PIN)'),
              ],
            ),
          ),
          PopupMenuItem(
            value: 'logout',
            child: Row(
              children: [
                Icon(Icons.logout_rounded, size: 18, color: Colors.red),
                SizedBox(width: 8),
                Text('تسجيل الخروج'),
              ],
            ),
          ),
        ],
        child: Chip(
          avatar: CircleAvatar(
            backgroundColor: tokens.primary,
            child: Text(
              (user?.fullName ?? 'U').characters.first,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
          label: Text(
            '${user?.fullName ?? ''} • $roleName',
            style: const TextStyle(fontSize: 12.5),
          ),
        ),
      ),
    ];

    final bottomPills = <Widget>[
      SbsStatusPill(
        icon: openShift != null ? Icons.lock_open : Icons.lock_outline,
        color: openShift != null ? tokens.success : tokens.warning,
        label: openShift != null
            ? 'وردية #${openShift.id}'
            : 'لا توجد وردية مفتوحة',
        onTap: sessionCubit.can(AppCapability.closeOwnShift)
            ? () => context.go(AppRoutes.shifts)
            : null,
      ),
      if (license != null)
        Builder(
          builder: (_) {
            final eval = license.evaluation;
            final isTrial = eval.payload?.edition == LicenseEdition.trial;
            final isErr = !eval.isOperational;
            final days = eval.daysRemaining;
            final label = isErr
                ? 'الترخيص منتهي (قراءة فقط)'
                : (isTrial
                    ? 'تجريبي • متبقي ${days ?? 0} يوم'
                    : 'مرخّص • ${eval.payload?.edition.labelAr ?? ''}');
            return SbsStatusPill(
              icon: isErr
                  ? Icons.warning_amber_rounded
                  : Icons.verified_user_outlined,
              color: isErr
                  ? tokens.danger
                  : (eval.status == LicenseStatus.expiringSoon
                      ? tokens.warning
                      : tokens.success),
              label: label,
              onTap: () => context.go(AppRoutes.settingsLicense),
            );
          },
        ),
      SbsStatusPill(
        icon: cloudLinked
            ? Icons.cloud_done_outlined
            : Icons.cloud_queue_outlined,
        color: cloudLinked ? tokens.success : tokens.textSecondary,
        label: cloudLinked
            ? (pendingSyncCount > 0
                ? 'سحابي: $pendingSyncCount معلق'
                : 'سحابي: متصل')
            : 'سحابي: غير مربوط',
        onTap: sessionCubit.can(AppCapability.manageCloudAndSystem)
            ? () => context.go(AppRoutes.cloud)
            : null,
      ),
    ];

    return UnifiedAppShell(
      appName: 'S-Clinic',
      appSubtitle: isDentalOnly ? 'Suezat Dental ERP' : 'Suezat Hospital HIS',
      brandAssetPath: 'assets/images/sclinic_logo.png',
      topBarTitle: clinicName,
      sections: visibleSections,
      selectedId: currentLocation,
      onSelect: (route) => context.go(route),
      topBarActions: topBarActions,
      topBanners: topBanners,
      bottomBanners: bottomBanners,
      bottomStatusPills: bottomPills,
      currentUser: user != null
          ? SbsShellUser(
              fullName: user.fullName,
              roleLabel: roleName,
            )
          : null,
      switchUserLabel: 'تبديل سريع (PIN)',
      onSwitchUser: () {
        context.read<SessionCubit>().logout();
        context.go(AppRoutes.login);
      },
      onLogout: () {
        context.read<SessionCubit>().logout();
        context.go(AppRoutes.login);
      },
      child: child,
    );
  }

  static IconData _iconForSpecialty(String key) {
    return switch (key) {
      'ophthalmology' => Icons.remove_red_eye_outlined,
      'cardiology' => Icons.monitor_heart_outlined,
      'pediatrics' => Icons.child_care_outlined,
      'obgyn' => Icons.pregnant_woman_outlined,
      'orthopedics' => Icons.accessibility_new_outlined,
      'general_surgery' => Icons.medical_services_outlined,
      'ent' => Icons.hearing_outlined,
      'dermatology' => Icons.face_retouching_natural_outlined,
      'neurology' => Icons.psychology_outlined,
      'urology' => Icons.water_drop_outlined,
      _ => Icons.local_hospital_outlined,
    };
  }

  static IconData _iconForSubModule(String key) {
    return switch (key) {
      'lab' => Icons.science_outlined,
      'radiology' => Icons.biotech_outlined,
      'pharmacy' => Icons.local_pharmacy_outlined,
      'or_surgery' => Icons.medical_information_outlined,
      'inpatient' => Icons.bed_outlined,
      'emergency' => Icons.emergency_outlined,
      _ => Icons.local_hospital_outlined,
    };
  }
}
