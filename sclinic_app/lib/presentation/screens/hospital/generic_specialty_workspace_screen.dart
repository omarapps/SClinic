import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../data/local/daos/clinic_setup_dao.dart';
import '../../../data/local/daos/hospital_dao.dart';
import '../../../data/local/database.dart';
import '../../../domain/registry/medical_specialty_registry.dart';
import '../../theme/app_theme.dart';

class GenericSpecialtyWorkspaceScreen extends StatefulWidget {
  const GenericSpecialtyWorkspaceScreen({
    super.key,
    required this.specialtyKey,
    required this.hospitalDao,
    required this.setupDao,
    this.actorUserId,
    this.onOpenPatientProfile,
  });

  final String specialtyKey;
  final HospitalDao hospitalDao;
  final ClinicSetupDao setupDao;
  final int? actorUserId;
  final ValueChanged<int>? onOpenPatientProfile;

  @override
  State<GenericSpecialtyWorkspaceScreen> createState() =>
      _GenericSpecialtyWorkspaceScreenState();
}

class _GenericSpecialtyWorkspaceScreenState
    extends State<GenericSpecialtyWorkspaceScreen> {
  static const _uuid = Uuid();
  List<Patient> _patients = const [];
  List<Provider> _providers = const [];
  List<SpecialtyEncounter> _encounters = const [];
  List<PatientVital> _vitals = const [];
  int? _selectedPatientId;
  int? _selectedProviderId;
  bool _loading = true;

  final _complaintCtrl = TextEditingController();
  final _assessmentCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant GenericSpecialtyWorkspaceScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.specialtyKey != widget.specialtyKey) {
      _load();
    }
  }

  @override
  void dispose() {
    _complaintCtrl.dispose();
    _assessmentCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final patients = await widget.hospitalDao.listActivePatients();
    final providers = await widget.setupDao.listActiveProviders();
    final encounters = await widget.hospitalDao.listSpecialtyEncounters(
      widget.specialtyKey,
      patientId: _selectedPatientId,
    );
    final vitals = _selectedPatientId != null
        ? await widget.hospitalDao.listPatientVitals(_selectedPatientId!)
        : const <PatientVital>[];

    if (!mounted) return;
    setState(() {
      _patients = patients;
      _providers = providers;
      _encounters = encounters;
      _vitals = vitals;
      _loading = false;
    });
  }

  Future<void> _saveEncounter({required String status}) async {
    final pid = _selectedPatientId;
    if (pid == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('اختر المريض أولاً')),
      );
      return;
    }

    await widget.hospitalDao.insertSpecialtyEncounter(
      SpecialtyEncountersCompanion.insert(
        uuid: _uuid.v4(),
        patientId: pid,
        providerId: Value(_selectedProviderId),
        specialtyKey: widget.specialtyKey,
        chiefComplaint: Value(
          _complaintCtrl.text.trim().isEmpty ? null : _complaintCtrl.text.trim(),
        ),
        assessmentSummary: Value(
          _assessmentCtrl.text.trim().isEmpty ? null : _assessmentCtrl.text.trim(),
        ),
        status: Value(status),
        signedAt: Value(status == 'signed' ? DateTime.now() : null),
        signedBy: Value(status == 'signed' ? widget.actorUserId : null),
      ),
    );
    _complaintCtrl.clear();
    _assessmentCtrl.clear();
    await _load();
  }

  Future<void> _showRecordVitalsDialog() async {
    final pid = _selectedPatientId;
    if (pid == null) return;
    final sysCtrl = TextEditingController();
    final diaCtrl = TextEditingController();
    final hrCtrl = TextEditingController();
    final tempCtrl = TextEditingController();
    final spo2Ctrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تسجيل العلامات الحيوية'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: sysCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'الضغط الانقباضي'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: diaCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'الضغط الانبساطي'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: hrCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'النبض'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: tempCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'الحرارة °C'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: spo2Ctrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'SpO2 %'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () async {
              await widget.hospitalDao.insertPatientVital(
                PatientVitalsCompanion.insert(
                  uuid: _uuid.v4(),
                  patientId: pid,
                  recordedBy: Value(widget.actorUserId),
                  systolicBp: Value(int.tryParse(sysCtrl.text.trim())),
                  diastolicBp: Value(int.tryParse(diaCtrl.text.trim())),
                  heartRate: Value(int.tryParse(hrCtrl.text.trim())),
                  temperatureC: Value(double.tryParse(tempCtrl.text.trim())),
                  spo2Pct: Value(int.tryParse(spo2Ctrl.text.trim())),
                ),
              );
              if (ctx.mounted) Navigator.of(ctx).pop();
              await _load();
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final desc = MedicalSpecialtyRegistry.findSpecialty(widget.specialtyKey);
    final title = desc?.labelAr ?? widget.specialtyKey;

    return Padding(
      padding: const EdgeInsets.all(20),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.medical_services_outlined,
                      size: 28,
                      color: AppTheme.primaryIndigo,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            '${desc?.labelEn ?? widget.specialtyKey} — مساحة العمل التخصصية',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_selectedPatientId != null)
                      OutlinedButton.icon(
                        onPressed: _showRecordVitalsDialog,
                        icon: const Icon(Icons.monitor_heart_outlined),
                        label: const Text('تسجيل علامات حيوية'),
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
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<int?>(
                                initialValue: _selectedPatientId,
                                decoration: const InputDecoration(
                                  labelText: 'المريض',
                                ),
                                items: [
                                  const DropdownMenuItem(
                                    value: null,
                                    child: Text('اختر المريض...'),
                                  ),
                                  for (final p in _patients)
                                    DropdownMenuItem(
                                      value: p.id,
                                      child: Text('${p.nameAr} (${p.patientCode})'),
                                    ),
                                ],
                                onChanged: (v) {
                                  _selectedPatientId = v;
                                  _load();
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: DropdownButtonFormField<int?>(
                                initialValue: _selectedProviderId,
                                decoration: const InputDecoration(
                                  labelText: 'الطبيب المعالج',
                                ),
                                items: [
                                  const DropdownMenuItem(
                                    value: null,
                                    child: Text('اختياري...'),
                                  ),
                                  for (final pr in _providers)
                                    DropdownMenuItem(
                                      value: pr.id,
                                      child: Text(pr.nameAr),
                                    ),
                                ],
                                onChanged: (v) =>
                                    setState(() => _selectedProviderId = v),
                              ),
                            ),
                            if (_selectedPatientId != null &&
                                widget.onOpenPatientProfile != null) ...[
                              const SizedBox(width: 12),
                              TextButton.icon(
                                onPressed: () => widget.onOpenPatientProfile!(
                                  _selectedPatientId!,
                                ),
                                icon: const Icon(Icons.folder_shared_outlined),
                                label: const Text('الملف الطبي'),
                              ),
                            ],
                          ],
                        ),
                        if (_vitals.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (_vitals.first.systolicBp != null &&
                                  _vitals.first.diastolicBp != null)
                                Chip(
                                  label: Text(
                                    'الضغط: ${_vitals.first.systolicBp}/${_vitals.first.diastolicBp}',
                                  ),
                                ),
                              if (_vitals.first.heartRate != null)
                                Chip(
                                  label: Text('النبض: ${_vitals.first.heartRate}'),
                                ),
                              if (_vitals.first.temperatureC != null)
                                Chip(
                                  label: Text('الحرارة: ${_vitals.first.temperatureC}°C'),
                                ),
                              if (_vitals.first.spo2Pct != null)
                                Chip(
                                  label: Text('SpO2: ${_vitals.first.spo2Pct}%'),
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 12),
                        TextField(
                          controller: _complaintCtrl,
                          decoration: const InputDecoration(
                            labelText: 'الشكوى الرئيسية',
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _assessmentCtrl,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            labelText: 'التقييم والخطة السريرية',
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            OutlinedButton(
                              onPressed: () => _saveEncounter(status: 'draft'),
                              child: const Text('حفظ مسودة'),
                            ),
                            const SizedBox(width: 8),
                            FilledButton.icon(
                              onPressed: () => _saveEncounter(status: 'signed'),
                              icon: const Icon(Icons.verified_outlined),
                              label: const Text('توقيع واعتماد'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'الكشوفات المسجلة (${_encounters.length})',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        if (_encounters.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 20),
                            child: Center(
                              child: Text('لا توجد كشوفات مسجلة في هذه العيادة بعد.'),
                            ),
                          )
                        else
                          for (final enc in _encounters)
                            ListTile(
                              title: Text(enc.chiefComplaint ?? 'كشف تخصصي'),
                              subtitle: Text(enc.assessmentSummary ?? ''),
                              trailing: Chip(label: Text(enc.status)),
                            ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
