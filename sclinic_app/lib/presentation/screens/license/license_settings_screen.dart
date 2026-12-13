import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/security/database_key_vault.dart';
import '../../blocs/license/license_cubit.dart';
import '../../router/route_access_guard.dart';
import '../../theme/app_theme.dart';

class LicenseSettingsScreen extends StatefulWidget {
  const LicenseSettingsScreen({
    super.key,
    required this.keyVault,
    required this.dataDirPath,
  });

  final DatabaseKeyVault keyVault;
  final String dataDirPath;

  @override
  State<LicenseSettingsScreen> createState() => _LicenseSettingsScreenState();
}

class _LicenseSettingsScreenState extends State<LicenseSettingsScreen> {
  String _recoveryKeyStatus = 'جارٍ التحقق...';

  @override
  void initState() {
    super.initState();
    _loadKeyInfo();
  }

  Future<void> _loadKeyInfo() async {
    final ksFile = widget.keyVault.keystoreFileIn(widget.dataDirPath);
    final exists = await ksFile.exists();
    if (!mounted) return;
    setState(() {
      _recoveryKeyStatus = exists
          ? 'خزنة SQLCipher 4 مفعّلة (${ksFile.path})'
          : 'خزنة التشفير قيد التهيئة';
    });
  }

  @override
  Widget build(BuildContext context) {
    final licenseState = context.watch<LicenseCubit>().state;
    final eval = licenseState.evaluation;
    final payload = eval.payload;
    final usage = eval.usage;

    return Padding(
      padding: const EdgeInsets.all(20),
      child: ListView(
        children: [
          Row(
            children: [
              const Icon(Icons.verified_user_outlined,
                  size: 26, color: AppTheme.primaryIndigo),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'حالة الترخيص والأمان ومفاتيح التشفير',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
              ),
              FilledButton.icon(
                onPressed: () => context.go(AppRoutes.license),
                icon: const Icon(Icons.key),
                label: const Text('تجديد / تغيير الترخيص'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'النسخة: ${payload?.edition.labelAr ?? 'غير مفعّل'}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text('العميل: ${payload?.customerName ?? '-'}'),
                  Text(
                    'الحالة: ${eval.messageAr ?? eval.status.name}'
                    '${eval.daysRemaining != null ? ' • متبقي ${eval.daysRemaining} يوماً' : ''}',
                  ),
                  Text(
                    'حد أجهزة LAN: ${payload?.maxLanNodes ?? 0} • مزامنة سحابية: ${(payload?.allowCloudSync ?? false) ? 'متاحة' : 'غير متاحة'}',
                  ),
                  if (usage != null) ...[
                    const Divider(height: 20),
                    Text(
                      'الاستهلاك الحالي: '
                      '${usage.patientsCount} مريض'
                      '${payload?.maxPatients != null ? ' / ${payload!.maxPatients}' : ''} · '
                      '${usage.appointmentsCount} موعد'
                      '${payload?.maxAppointments != null ? ' / ${payload!.maxAppointments}' : ''} · '
                      '${usage.transactionsCount} حركة مالية'
                      '${payload?.maxTransactions != null ? ' / ${payload!.maxTransactions}' : ''}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.qr_code_2, color: AppTheme.primaryIndigo),
              title: const Text('كود الطلب اليدوي (للدعم الفني وتفعيل أوفلاين)'),
              subtitle: Text(
                licenseState.manualRequestCode ?? 'غير متوفر',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: IconButton(
                icon: const Icon(Icons.copy),
                onPressed: licenseState.manualRequestCode == null
                    ? null
                    : () {
                        Clipboard.setData(
                          ClipboardData(text: licenseState.manualRequestCode!),
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('تم نسخ كود الطلب')),
                        );
                      },
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: const Icon(
                Icons.enhanced_encryption_outlined,
                color: AppTheme.successGreen,
              ),
              title: const Text('تشفير قاعدة البيانات (SQLCipher 4 + DPAPI)'),
              subtitle: Text(_recoveryKeyStatus),
            ),
          ),
        ],
      ),
    );
  }
}
