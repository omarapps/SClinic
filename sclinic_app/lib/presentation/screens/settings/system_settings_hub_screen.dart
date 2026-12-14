import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../blocs/update/app_update_cubit.dart';
import '../../router/route_access_guard.dart';
import '../../theme/app_theme.dart';

class _SettingsTile {
  const _SettingsTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.route,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final String route;
}

class SystemSettingsHubScreen extends StatelessWidget {
  const SystemSettingsHubScreen({super.key});

  static const List<_SettingsTile> _tiles = [
    _SettingsTile(
      title: 'تذكيرات AnswerMachine',
      subtitle: 'إعداد القناة (واتساب / تيليجرام)، القوالب العربية، وخيارات الإرسال',
      icon: Icons.mark_chat_read_outlined,
      color: AppTheme.primaryIndigo,
      route: AppRoutes.settingsAnswerMachine,
    ),
    _SettingsTile(
      title: 'النسخ الاحتياطي والاستعادة والأرشفة',
      subtitle: 'نسخ ساخن مشفر مع المرفقات واستعادة محمية بمفتاح الاسترداد',
      icon: Icons.backup_outlined,
      color: Color(0xFF0284C7),
      route: AppRoutes.settingsBackup,
    ),
    _SettingsTile(
      title: 'شبكة العيادة المحلية (LAN Sync)',
      subtitle: 'ربط أجهزة الاستقبال والكاشير والطبيب محلياً في < 100 مللي ثانية',
      icon: Icons.lan_outlined,
      color: Color(0xFF7C3AED),
      route: AppRoutes.settingsLan,
    ),
    _SettingsTile(
      title: 'المستخدمون والخزائن والصلاحيات',
      subtitle: 'إدارة حسابات الأطباء والاستقبال والكاشير وتخصيص الخزائن',
      icon: Icons.manage_accounts_outlined,
      color: AppTheme.warningAmber,
      route: AppRoutes.settingsUsers,
    ),
    _SettingsTile(
      title: 'الطابعات والفواتير',
      subtitle: 'طابعات الإيصالات الحرارية (80/58 مم) وروشتات وخطط A4/A5',
      icon: Icons.print_outlined,
      color: Color(0xFF4338CA),
      route: AppRoutes.settingsPrinters,
    ),
    _SettingsTile(
      title: 'الربط السحابي (SBS-Clinic)',
      subtitle: 'بوابة Edge الموحدة ومراجعة الطابور المتعثر وتعارضات المزامنة',
      icon: Icons.cloud_sync_outlined,
      color: AppTheme.accentCyan,
      route: AppRoutes.cloud,
    ),
    _SettingsTile(
      title: 'الترخيص والأمان ومفتاح الاسترداد',
      subtitle: 'حالة ترخيص S-Clinic، التفعيل أوفلاين، واستعراض مفاتيح التشفير',
      icon: Icons.verified_user_outlined,
      color: AppTheme.successGreen,
      route: AppRoutes.settingsLicense,
    ),
    _SettingsTile(
      title: 'هيكل العيادات وأقسام المستشفى (HIS)',
      subtitle: 'تحديد نمط المنشأة والتخصصات الطبية والأقسام المساندة المفعّلة',
      icon: Icons.local_hospital_outlined,
      color: Color(0xFF0F766E),
      route: AppRoutes.settingsHospitalConfig,
    ),
    _SettingsTile(
      title: 'معالج التهيئة السريعة للعيادة',
      subtitle: 'تحديث اسم العيادة، الكراسي المبدئية، والطبيب الرئيسي',
      icon: Icons.auto_fix_high_outlined,
      color: Color(0xFF64748B),
      route: AppRoutes.onboarding,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final updateState = context.watch<AppUpdateCubit?>()?.state;

    return Padding(
      padding: const EdgeInsets.all(20),
      child: ListView(
        children: [
          Row(
            children: [
              const Icon(
                Icons.settings_suggest_outlined,
                size: 28,
                color: AppTheme.primaryIndigo,
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'إعدادات النظام والأمان',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'إدارة البنية التحتية، الشبكة المحلية، النسخ الاحتياطي المشفر، وتكامل AnswerMachine',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (updateState != null)
                OutlinedButton.icon(
                  onPressed: updateState.isBusy
                      ? null
                      : () => context.read<AppUpdateCubit>().checkAndStage(),
                  icon: const Icon(Icons.system_update_alt),
                  label: Text(
                    updateState.hasStagedUpdate
                        ? 'تحديث مجهّز (${updateState.stagedUpdate?.version})'
                        : 'فحص التحديثات (${updateState.currentVersion.version})',
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 980
                  ? 3
                  : (constraints.maxWidth >= 640 ? 2 : 1);
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 2.25,
                ),
                itemCount: _tiles.length,
                itemBuilder: (_, i) {
                  final tile = _tiles[i];
                  return Card(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => context.go(tile.route),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 22,
                              backgroundColor:
                                  tile.color.withValues(alpha: 0.12),
                              child: Icon(tile.icon, color: tile.color),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tile.title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14.5,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    tile.subtitle,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.arrow_forward_ios_rounded,
                              size: 14,
                              color: AppTheme.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }
}
