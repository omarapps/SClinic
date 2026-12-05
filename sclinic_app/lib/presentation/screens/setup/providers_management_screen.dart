import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/utils/arabic_labels.dart';
import '../../../core/utils/auto_code_generator.dart';
import '../../../data/local/daos/clinic_setup_dao.dart';
import '../../../data/local/database.dart';
import '../../../domain/enums/sclinic_enums.dart';

class ProvidersManagementScreen extends StatefulWidget {
  const ProvidersManagementScreen({
    super.key,
    required this.setupDao,
  });

  final ClinicSetupDao setupDao;

  @override
  State<ProvidersManagementScreen> createState() =>
      _ProvidersManagementScreenState();
}

class _ProvidersManagementScreenState extends State<ProvidersManagementScreen> {
  List<Provider> _providers = const [];
  List<Chair> _chairs = const [];
  bool _loading = true;

  static const _uuid = Uuid();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final providers = await widget.setupDao.listAllProviders();
    final chairs = await widget.setupDao.listActiveChairs();
    if (!mounted) return;
    setState(() {
      _providers = providers;
      _chairs = chairs;
      _loading = false;
    });
  }

  Future<void> _openEditor([Provider? existing]) async {
    final nameArCtrl = TextEditingController(text: existing?.nameAr ?? '');
    final nameEnCtrl = TextEditingController(text: existing?.nameEn ?? '');
    final titleArCtrl = TextEditingController(text: existing?.titleAr ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final feeCtrl = TextEditingController(
      text: ((existing?.consultationFeeMinor ?? 30000) ~/ 100).toString(),
    );
    var specialty =
        existing?.specialty ?? DentalSpecialty.generalDentistry.dbValue;
    var commType =
        existing?.commissionType ?? CommissionType.percentage.dbValue;
    final commValCtrl = TextEditingController(
      text: existing == null
          ? '40'
          : (commType == CommissionType.fixedPerProcedure.dbValue
              ? (existing.commissionValue ~/ 100).toString()
              : (existing.commissionValue / 100).toStringAsFixed(0)),
    );
    var labDeducted = existing?.labFeeDeductedFirst ?? true;
    int? chairId = existing?.defaultChairId ?? _chairs.firstOrNull?.id;
    var colorHex = existing?.colorHex ?? '#0D9488';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(existing == null ? 'إضافة طبيب جديد' : 'تعديل بيانات الطبيب'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameArCtrl,
                    decoration: const InputDecoration(labelText: 'الاسم بالعربية *'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameEnCtrl,
                    decoration: const InputDecoration(labelText: 'الاسم بالإنجليزية'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: titleArCtrl,
                    decoration: const InputDecoration(labelText: 'اللقب العلمي / المسمى'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: specialty,
                    decoration: const InputDecoration(labelText: 'التخصص'),
                    items: DentalSpecialty.values
                        .map(
                          (s) => DropdownMenuItem(
                            value: s.dbValue,
                            child: Text(ArabicLabels.specialty(s.dbValue)),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setDlg(() => specialty = v ?? specialty),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: phoneCtrl,
                          decoration: const InputDecoration(labelText: 'الهاتف'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: feeCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'سعر الكشف (ج.م)',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int?>(
                    initialValue: chairId,
                    decoration: const InputDecoration(labelText: 'الكرسي الافتراضي'),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('بدون تخصيص'),
                      ),
                      ..._chairs.map(
                        (c) => DropdownMenuItem<int?>(
                          value: c.id,
                          child: Text(c.nameAr),
                        ),
                      ),
                    ],
                    onChanged: (v) => setDlg(() => chairId = v),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: commType,
                          decoration:
                              const InputDecoration(labelText: 'نظام نسبة الطبيب'),
                          items: CommissionType.values
                              .map(
                                (c) => DropdownMenuItem(
                                  value: c.dbValue,
                                  child: Text(
                                    ArabicLabels.commissionType(c.dbValue),
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) =>
                              setDlg(() => commType = v ?? commType),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: commValCtrl,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText:
                                commType == CommissionType.fixedPerProcedure.dbValue
                                    ? 'قيمة ثابتة (ج.م)'
                                    : 'نسبة الطبيب (%)',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    title: const Text('خصم تكلفة المعمل قبل احتساب النسبة'),
                    value: labDeducted,
                    onChanged: (v) => setDlg(() => labDeducted = v),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      '#0D9488',
                      '#0284C7',
                      '#7C3AED',
                      '#D97706',
                      '#DC2626',
                    ].map((hex) {
                      final color =
                          Color(int.parse(hex.replaceFirst('#', '0xFF')));
                      return InkWell(
                        onTap: () => setDlg(() => colorHex = hex),
                        child: CircleAvatar(
                          radius: 14,
                          backgroundColor: color,
                          child: colorHex == hex
                              ? const Icon(Icons.check,
                                  size: 16, color: Colors.white)
                              : null,
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );

    if (ok != true) return;
    final nameAr = nameArCtrl.text.trim();
    if (nameAr.isEmpty) return;
    final feeEgp = int.tryParse(feeCtrl.text.trim()) ?? 0;
    final commNum = int.tryParse(commValCtrl.text.trim()) ?? 40;
    final commStored = commType == CommissionType.fixedPerProcedure.dbValue
        ? commNum * 100
        : commNum * 100; // 40% -> 4000 bps

    if (existing == null) {
      final newId = await widget.setupDao.insertProvider(
        ProvidersCompanion.insert(
          uuid: _uuid.v4(),
          code: AutoCodeGenerator.providerCode(),
          nameAr: nameAr,
          nameEn: Value(nameEnCtrl.text.trim().isEmpty
              ? null
              : nameEnCtrl.text.trim()),
          titleAr: Value(titleArCtrl.text.trim().isEmpty
              ? null
              : titleArCtrl.text.trim()),
          specialty: Value(specialty),
          phone: Value(
              phoneCtrl.text.trim().isEmpty ? null : phoneCtrl.text.trim()),
          consultationFeeMinor: Value(feeEgp * 100),
          defaultChairId: Value(chairId),
          commissionType: Value(commType),
          commissionValue: Value(commStored),
          labFeeDeductedFirst: Value(labDeducted),
          colorHex: Value(colorHex),
        ),
      );
      // Seed Sat-Thu default schedule 10:00-22:00
      for (final day in [6, 7, 1, 2, 3, 4]) {
        await widget.setupDao.insertSchedule(
          ProviderSchedulesCompanion.insert(
            uuid: _uuid.v4(),
            providerId: newId,
            chairId: Value(chairId),
            dayOfWeek: day,
            startTimeMinutes: 10 * 60,
            endTimeMinutes: 22 * 60,
          ),
        );
      }
    } else {
      await widget.setupDao.updateProvider(
        existing.id,
        ProvidersCompanion(
          nameAr: Value(nameAr),
          nameEn: Value(nameEnCtrl.text.trim().isEmpty
              ? null
              : nameEnCtrl.text.trim()),
          titleAr: Value(titleArCtrl.text.trim().isEmpty
              ? null
              : titleArCtrl.text.trim()),
          specialty: Value(specialty),
          phone: Value(
              phoneCtrl.text.trim().isEmpty ? null : phoneCtrl.text.trim()),
          consultationFeeMinor: Value(feeEgp * 100),
          defaultChairId: Value(chairId),
          commissionType: Value(commType),
          commissionValue: Value(commStored),
          labFeeDeductedFirst: Value(labDeducted),
          colorHex: Value(colorHex),
          isSynced: const Value(false),
          updatedAt: Value(DateTime.now()),
        ),
      );
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('إدارة الأطباء وجداول العمل'),
        actions: [
          FilledButton.icon(
            onPressed: () => _openEditor(),
            icon: const Icon(Icons.add),
            label: const Text('إضافة طبيب'),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _providers.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (ctx, i) {
                final doc = _providers[i];
                final color = Color(
                  int.parse(doc.colorHex.replaceFirst('#', '0xFF')),
                );
                return Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: color,
                      child: const Icon(Icons.medical_services,
                          color: Colors.white),
                    ),
                    title: Text('${doc.nameAr} (${doc.code})'),
                    subtitle: Text(
                      '${ArabicLabels.specialty(doc.specialty)} • كشف: ${ArabicLabels.egp(doc.consultationFeeMinor)} • ${ArabicLabels.commissionType(doc.commissionType)}',
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _openEditor(doc),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
