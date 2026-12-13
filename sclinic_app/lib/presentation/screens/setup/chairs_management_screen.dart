import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/utils/auto_code_generator.dart';
import '../../../data/local/daos/clinic_setup_dao.dart';
import '../../../data/local/database.dart';

class ChairsManagementScreen extends StatefulWidget {
  const ChairsManagementScreen({super.key, required this.setupDao});

  final ClinicSetupDao setupDao;

  @override
  State<ChairsManagementScreen> createState() => _ChairsManagementScreenState();
}

class _ChairsManagementScreenState extends State<ChairsManagementScreen> {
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
    final rows = await widget.setupDao.listAllChairs();
    if (!mounted) return;
    setState(() {
      _chairs = rows;
      _loading = false;
    });
  }

  Future<void> _openEditor([Chair? existing]) async {
    final nameArCtrl = TextEditingController(text: existing?.nameAr ?? '');
    final nameEnCtrl = TextEditingController(text: existing?.nameEn ?? '');
    var kind = existing?.kind ?? 'dental_chair';
    var isActive = existing?.isActive ?? true;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(existing == null ? 'إضافة كرسي / غرفة' : 'تعديل الكرسي'),
          content: SizedBox(
            width: 420,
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
                DropdownButtonFormField<String>(
                  initialValue: kind,
                  decoration: const InputDecoration(labelText: 'النوع'),
                  items: const [
                    DropdownMenuItem(value: 'dental_chair', child: Text('كرسي أسنان')),
                    DropdownMenuItem(value: 'room', child: Text('غرفة عمليات / فحص')),
                    DropdownMenuItem(value: 'xray', child: Text('غرفة أشعة')),
                  ],
                  onChanged: (v) => setDlg(() => kind = v ?? kind),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  title: const Text('نشط ومتاح للحجز'),
                  value: isActive,
                  onChanged: (v) => setDlg(() => isActive = v),
                ),
              ],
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

    if (existing == null) {
      await widget.setupDao.insertChair(
        ChairsCompanion.insert(
          uuid: _uuid.v4(),
          code: AutoCodeGenerator.chairCode(),
          nameAr: nameArCtrl.text.trim(),
          nameEn: Value(nameEnCtrl.text.trim().isEmpty
              ? null
              : nameEnCtrl.text.trim()),
          kind: Value(kind),
          isActive: Value(isActive),
        ),
      );
    } else {
      await widget.setupDao.updateChair(
        existing.id,
        ChairsCompanion(
          nameAr: Value(nameArCtrl.text.trim()),
          nameEn: Value(nameEnCtrl.text.trim().isEmpty
              ? null
              : nameEnCtrl.text.trim()),
          kind: Value(kind),
          isActive: Value(isActive),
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
        title: const Text('إدارة كراسي الأسنان والغرف'),
        actions: [
          FilledButton.icon(
            onPressed: () => _openEditor(),
            icon: const Icon(Icons.add),
            label: const Text('إضافة كرسي'),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _chairs.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (ctx, i) {
                final c = _chairs[i];
                return Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor:
                          c.isActive ? Color(0xFF4338CA) : Colors.grey.shade400,
                      child: const Icon(Icons.chair_alt, color: Colors.white),
                    ),
                    title: Text('${c.nameAr} (${c.code})'),
                    subtitle: Text(
                      c.isActive ? 'نشط للحجز' : 'غير متاح / صيانة',
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _openEditor(c),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
