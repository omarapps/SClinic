import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/utils/arabic_labels.dart';
import '../../../core/utils/auto_code_generator.dart';
import '../../../data/local/daos/clinic_setup_dao.dart';
import '../../../data/local/database.dart';
import '../../../domain/enums/sclinic_enums.dart';

class ServicesCatalogScreen extends StatefulWidget {
  const ServicesCatalogScreen({super.key, required this.setupDao});

  final ClinicSetupDao setupDao;

  @override
  State<ServicesCatalogScreen> createState() => _ServicesCatalogScreenState();
}

class _ServicesCatalogScreenState extends State<ServicesCatalogScreen> {
  List<Service> _services = const [];
  String _search = '';
  bool _loading = true;
  static const _uuid = Uuid();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final rows = await widget.setupDao.listAllServices();
    if (!mounted) return;
    setState(() {
      _services = rows;
      _loading = false;
    });
  }

  Future<void> _openEditor([Service? existing]) async {
    final nameArCtrl = TextEditingController(text: existing?.nameAr ?? '');
    final nameEnCtrl = TextEditingController(text: existing?.nameEn ?? '');
    final feeCtrl = TextEditingController(
      text: ((existing?.defaultFeeMinor ?? 50000) ~/ 100).toString(),
    );
    final labCtrl = TextEditingController(
      text: ((existing?.defaultLabFeeMinor ?? 0) ~/ 100).toString(),
    );
    final durCtrl = TextEditingController(
      text: (existing?.defaultDurationMin ?? 30).toString(),
    );
    var specialty =
        existing?.specialty ?? DentalSpecialty.generalDentistry.dbValue;
    var requiresConsent = existing?.requiresConsent ?? false;
    var triggersRecall = existing?.triggersRecall ?? false;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(existing == null ? 'إضافة خدمة طبية' : 'تعديل الخدمة'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameArCtrl,
                    decoration: const InputDecoration(labelText: 'اسم الخدمة بالعربية *'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: nameEnCtrl,
                    decoration: const InputDecoration(labelText: 'الاسم بالإنجليزية'),
                  ),
                  const SizedBox(height: 10),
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
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: feeCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'السعر (ج.م صحيح)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: labCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'تكلفة المعمل (ج.م)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: durCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'المدة (دقيقة)',
                          ),
                        ),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    title: const Text('يتطلب إقرار موافقة مستنيرة'),
                    value: requiresConsent,
                    onChanged: (v) => setDlg(() => requiresConsent = v),
                  ),
                  SwitchListTile(
                    title: const Text('إنشاء متابعة دورية تلقائية بعد 6 أشهر'),
                    value: triggersRecall,
                    onChanged: (v) => setDlg(() => triggersRecall = v),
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

    if (ok != true || nameArCtrl.text.trim().isEmpty) return;
    final feeEgp = int.tryParse(feeCtrl.text.trim()) ?? 0;
    final labEgp = int.tryParse(labCtrl.text.trim()) ?? 0;
    final durMin = int.tryParse(durCtrl.text.trim()) ?? 30;

    if (existing == null) {
      await widget.setupDao.insertService(
        ServicesCompanion.insert(
          uuid: _uuid.v4(),
          code: AutoCodeGenerator.serviceCode(),
          nameAr: nameArCtrl.text.trim(),
          nameEn: Value(nameEnCtrl.text.trim().isEmpty
              ? null
              : nameEnCtrl.text.trim()),
          specialty: Value(specialty),
          defaultDurationMin: Value(durMin),
          defaultFeeMinor: Value(feeEgp * 100),
          defaultLabFeeMinor: Value(labEgp * 100),
          requiresConsent: Value(requiresConsent),
          triggersRecall: Value(triggersRecall),
        ),
      );
    } else {
      await widget.setupDao.updateService(
        existing.id,
        ServicesCompanion(
          nameAr: Value(nameArCtrl.text.trim()),
          nameEn: Value(nameEnCtrl.text.trim().isEmpty
              ? null
              : nameEnCtrl.text.trim()),
          specialty: Value(specialty),
          defaultDurationMin: Value(durMin),
          defaultFeeMinor: Value(feeEgp * 100),
          defaultLabFeeMinor: Value(labEgp * 100),
          requiresConsent: Value(requiresConsent),
          triggersRecall: Value(triggersRecall),
          isSynced: const Value(false),
          updatedAt: Value(DateTime.now()),
        ),
      );
    }
    await _load();
  }

  Future<void> _confirmDelete(Service s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف الخدمة'),
        content: Text(
          'سيتم تعطيل الخدمة "${s.nameAr}" وإخفاؤها من القوائم دون حذف سجلها '
          'الحفظي (لحماية الخطط والزيارات المرتبطة بها). هل تريد المتابعة؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await widget.setupDao.softDeleteService(s.id);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _services.where((s) {
      if (_search.isEmpty) return true;
      final q = _search.toLowerCase();
      return s.nameAr.toLowerCase().contains(q) ||
          (s.nameEn ?? '').toLowerCase().contains(q) ||
          s.code.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('دليل خدمات طب الأسنان'),
        actions: [
          FilledButton.icon(
            onPressed: () => _openEditor(),
            icon: const Icon(Icons.add),
            label: const Text('إضافة خدمة'),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'بحث باسم الخدمة أو الكود...',
              ),
              onChanged: (v) => setState(() => _search = v.trim()),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (ctx, i) {
                      final s = filtered[i];
                      final inactive = !s.isActive;
                      return Card(
                        color: inactive ? Theme.of(context).disabledColor.withValues(alpha: 0.08) : null,
                        child: ListTile(
                          title: Text(
                            '${s.nameAr} (${s.code})${inactive ? ' — معطلة' : ''}',
                            style: inactive
                                ? const TextStyle(color: Colors.grey)
                                : null,
                          ),
                          subtitle: Text(
                            '${ArabicLabels.specialty(s.specialty)} • ${s.defaultDurationMin} دقيقة • السعر: ${ArabicLabels.egp(s.defaultFeeMinor)}${s.defaultLabFeeMinor > 0 ? ' • معمل: ${ArabicLabels.egp(s.defaultLabFeeMinor)}' : ''}',
                          ),
                          trailing: Wrap(
                            spacing: 4,
                            children: [
                              IconButton(
                                tooltip: 'تعديل الخدمة',
                                icon: const Icon(Icons.edit_outlined),
                                onPressed: () => _openEditor(s),
                              ),
                              if (inactive)
                                IconButton(
                                  tooltip: 'إعادة تنشيط الخدمة',
                                  icon: const Icon(Icons.restore),
                                  onPressed: () async {
                                    await widget.setupDao.restoreService(s.id);
                                    await _load();
                                  },
                                )
                              else
                                IconButton(
                                  tooltip: 'حذف الخدمة',
                                  icon: Icon(
                                    Icons.delete_outline,
                                    color: Colors.red.shade700,
                                  ),
                                  onPressed: () => _confirmDelete(s),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
