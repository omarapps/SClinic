import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../core/security/role_permission_service.dart';
import '../../core/utils/arabic_labels.dart';
import '../blocs/auth/session_cubit.dart';
import '../blocs/license/license_cubit.dart';
import '../router/route_access_guard.dart';
import '../theme/app_theme.dart';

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

/// Persistent RTL responsive desktop/tablet navigation shell for S-Clinic.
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
    final user = session.currentUser;
    final width = MediaQuery.of(context).size.width;
    final isWide = width >= 960;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        drawer: isWide
            ? null
            : Drawer(
                child: _buildSidebarContent(
                  context: context,
                  sessionCubit: sessionCubit,
                ),
              ),
        body: Row(
          children: [
            if (isWide)
              Material(
                color: Colors.white,
                child: Container(
                  width: 248,
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(color: Colors.grey.shade200),
                    ),
                  ),
                  child: _buildSidebarContent(
                    context: context,
                    sessionCubit: sessionCubit,
                  ),
                ),
              ),
            Expanded(
              child: Column(
                children: [
                  _buildTopBar(
                    context: context,
                    isWide: isWide,
                    session: session,
                    license: license,
                    roleName: user != null ? ArabicLabels.role(user.role) : '',
                  ),
                  if (license != null && license.isReadOnlyExpired)
                    Container(
                      width: double.infinity,
                      color: AppTheme.warningAmber.withValues(alpha: 0.14),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            color: AppTheme.warningAmber,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              license.evaluation.messageAr ??
                                  'الترخيص منتهي — النظام في وضع القراءة فقط',
                              style: const TextStyle(
                                color: AppTheme.textPrimary,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => context.go(AppRoutes.license),
                            child: const Text('تفعيل الآن'),
                          ),
                        ],
                      ),
                    ),
                  Expanded(child: child),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSidebarContent({
    required BuildContext context,
    required SessionCubit sessionCubit,
  }) {
    return SafeArea(
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: Colors.grey.shade200)),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 19,
                  backgroundColor: AppTheme.primaryTeal.withValues(alpha: 0.12),
                  child: const Icon(
                    Icons.medical_services_rounded,
                    color: AppTheme.primaryTeal,
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'S-Clinic',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      Text(
                        'إدارة عيادات الأسنان والحجوزات',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
              children: [
                for (final section in _sections) ...[
                  Builder(
                    builder: (context) {
                      final visibleItems = section.items
                          .where((item) => _canShowItem(sessionCubit, item))
                          .toList();
                      if (visibleItems.isEmpty) return const SizedBox.shrink();
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                            child: Text(
                              section.title,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ),
                          for (final item in visibleItems)
                            _buildNavTile(context, item),
                        ],
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavTile(BuildContext context, _NavItem item) {
    final isActive = currentLocation == item.route ||
        (item.route != AppRoutes.dashboard &&
            currentLocation.startsWith('${item.route}/'));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: isActive
            ? AppTheme.primaryTeal.withValues(alpha: 0.12)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: ListTile(
        dense: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        leading: Icon(
          item.icon,
          size: 20,
          color: isActive ? AppTheme.primaryTeal : AppTheme.textSecondary,
        ),
        title: Text(
          item.label,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
            color: isActive ? AppTheme.primaryTeal : AppTheme.textPrimary,
          ),
        ),
        onTap: () {
          if (Scaffold.maybeOf(context)?.isDrawerOpen ?? false) {
            Navigator.of(context).pop();
          }
          context.go(item.route);
        },
      ),
      ),
    );
  }

  Widget _buildTopBar({
    required BuildContext context,
    required bool isWide,
    required SessionState session,
    required LicenseState? license,
    required String roleName,
  }) {
    final openShift = session.openShift;
    final user = session.currentUser;

    return Container(
      height: 58,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Colors.grey.shade200)),
      ),
      child: Row(
        children: [
          if (!isWide)
            Builder(
              builder: (ctx) => IconButton(
                icon: const Icon(Icons.menu),
                onPressed: () => Scaffold.of(ctx).openDrawer(),
                tooltip: 'القائمة الرئيسية',
              ),
            ),
          Expanded(
            child: Text(
              clinicName,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 15,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
          // Shift status pill
          Tooltip(
            message: openShift != null
                ? 'الوردية رقم #${openShift.id} مفتوحة'
                : 'لا توجد وردية مفتوحة حالياً',
            child: InkWell(
              onTap: context.read<SessionCubit>().can(AppCapability.closeOwnShift)
                  ? () => context.go(AppRoutes.shifts)
                  : null,
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: (openShift != null
                          ? AppTheme.successGreen
                          : Colors.grey.shade500)
                      .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      openShift != null
                          ? Icons.lock_open_rounded
                          : Icons.lock_outline_rounded,
                      size: 15,
                      color: openShift != null
                          ? AppTheme.successGreen
                          : Colors.grey.shade700,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      openShift != null
                          ? 'وردية #${openShift.id}'
                          : 'بدون وردية',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: openShift != null
                            ? AppTheme.successGreen
                            : Colors.grey.shade700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          // AnswerMachine reminder badge
          if (context.read<SessionCubit>().can(AppCapability.manageBookingsAndQueue))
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
          // Cloud sync status badge
          Tooltip(
            message: cloudLinked
                ? 'مرتبط بـ SBS Edge — معلق: $pendingSyncCount'
                : 'وضع محلي غير مرتبط بالسحابة',
            child: InkWell(
              onTap: context
                      .read<SessionCubit>()
                      .can(AppCapability.manageCloudAndSystem)
                  ? () => context.go(AppRoutes.cloud)
                  : null,
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: (cloudLinked
                          ? AppTheme.primaryTeal
                          : Colors.blueGrey)
                      .withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      cloudLinked
                          ? Icons.cloud_done_outlined
                          : Icons.cloud_off_outlined,
                      size: 16,
                      color: cloudLinked ? AppTheme.primaryTeal : Colors.blueGrey,
                    ),
                    if (pendingSyncCount > 0) ...[
                      const SizedBox(width: 4),
                      Text(
                        '$pendingSyncCount',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.warningAmber,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          // Active user chip + PIN switch / logout menu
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
                backgroundColor: AppTheme.primaryTeal,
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
        ],
      ),
    );
  }
}
