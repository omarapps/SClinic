import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/utils/auto_code_generator.dart';
import '../../../data/local/daos/clinic_setup_dao.dart';
import '../../../data/local/database.dart';

class QuickSetupWizardScreen extends StatefulWidget {
  const QuickSetupWizardScreen({
    super.key,
    required this.setupDao,
    required this.onFinished,
  });

  final ClinicSetupDao setupDao;
  final VoidCallback onFinished;

  @override
  State<QuickSetupWizardScreen> createState() =>
      _QuickSetupWizardScreenState();
}

class _QuickSetupWizardScreenState extends State<QuickSetupWizardScreen> {
  final _clinicNameCtrl =
      TextEditingController(text: 'عيادة سويزات لطب الأسنان');
  final _doctorNameCtrl = TextEditingController(text: 'د. أحمد محمود');
  final _chairCountCtrl = TextEditingController(text: '2');
  static const _uuid = Uuid();
  bool _saving = false;

  @override
  void dispose() {
    _clinicNameCtrl.dispose();
    _doctorNameCtrl.dispose();
    _chairCountCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveWizard() async {
    setState(() => _saving = true);
    try {
      await widget.setupDao.setSetting(
        'clinic_name_ar',
        _clinicNameCtrl.text.trim(),
      );

      final existingChairs = await widget.setupDao.listActiveChairs();
      final desiredChairs = int.tryParse(_chairCountCtrl.text.trim()) ?? 2;
      for (var i = existingChairs.length; i < desiredChairs; i++) {
        await widget.setupDao.insertChair(
          ChairsCompanion.insert(
            uuid: _uuid.v4(),
            code: AutoCodeGenerator.chairCode(),
            nameAr: 'كرسي الأسنان ${i + 1}',
          ),
        );
      }

      final docName = _doctorNameCtrl.text.trim();
      final existingDocs = await widget.setupDao.listActiveProviders();
      if (docName.isNotEmpty &&
          !existingDocs.any((d) => d.nameAr == docName)) {
        final docId = await widget.setupDao.insertProvider(
          ProvidersCompanion.insert(
            uuid: _uuid.v4(),
            code: AutoCodeGenerator.providerCode(),
            nameAr: docName,
          ),
        );
        for (final day in [6, 7, 1, 2, 3, 4]) {
          await widget.setupDao.insertSchedule(
            ProviderSchedulesCompanion.insert(
              uuid: _uuid.v4(),
              providerId: docId,
              dayOfWeek: day,
              startTimeMinutes: 10 * 60,
              endTimeMinutes: 22 * 60,
            ),
          );
        }
      }
      await widget.setupDao.setSetting('setup_wizard_done', 'true');
      widget.onFinished();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('معالج التهيئة السريعة للعيادة')),
      body: Center(
        child: SizedBox(
          width: 520,
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: _clinicNameCtrl,
                    decoration: const InputDecoration(labelText: 'اسم العيادة *'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _doctorNameCtrl,
                    decoration:
                        const InputDecoration(labelText: 'اسم الطبيب الرئيسي'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _chairCountCtrl,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(labelText: 'عدد كراسي الأسنان'),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _saving ? null : _saveWizard,
                      child: const Text('حفظ وبدء التشغيل'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
