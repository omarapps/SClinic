import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../../core/utils/app_storage_dir.dart';
import '../../../core/utils/arabic_labels.dart';
import '../../../data/local/daos/booking_dao.dart';
import '../../../data/local/daos/clinic_setup_dao.dart';
import '../../../data/local/daos/clinical_dao.dart';
import '../../../data/local/daos/treasury_dao.dart';
import '../../../data/local/database.dart';
import '../../../domain/enums/sclinic_enums.dart';
import '../../../domain/services/dental_consent_catalog.dart';
import '../../../domain/usecases/chart_tooth_usecase.dart';
import '../../../domain/usecases/clinical_records_usecases.dart';
import '../../../domain/usecases/treatment_plan_usecases.dart';
import '../../../domain/usecases/upsert_medical_history_usecase.dart';
import '../../widgets/medical_alert_banner.dart';
import '../../widgets/odontogram_widget.dart';
import '../../widgets/signature_pad_dialog.dart';

class PatientProfileScreen extends StatefulWidget {
  const PatientProfileScreen({
    super.key,
    required this.patientId,
    required this.clinicalDao,
    required this.bookingDao,
    required this.setupDao,
    required this.treasuryDao,
    required this.upsertMedicalHistory,
    required this.chartTooth,
    required this.createPlan,
    required this.approvePlan,
    required this.revisePlan,
    required this.completeLine,
    required this.signProgressNote,
    required this.issuePrescription,
    required this.signConsent,
    required this.attachFile,
    this.actorUserId,
    this.canViewClinicalNotes = true,
    this.canEditClinical = true,
  });

  final int patientId;
  final ClinicalDao clinicalDao;
  final BookingDao bookingDao;
  final ClinicSetupDao setupDao;
  final TreasuryDao treasuryDao;
  final UpsertMedicalHistoryUseCase upsertMedicalHistory;
  final ChartToothUseCase chartTooth;
  final CreateTreatmentPlanUseCase createPlan;
  final ApproveTreatmentPlanUseCase approvePlan;
  final ReviseTreatmentPlanUseCase revisePlan;
  final CompleteTreatmentLineUseCase completeLine;
  final SignProgressNoteUseCase signProgressNote;
  final IssuePrescriptionUseCase issuePrescription;
  final SignConsentUseCase signConsent;
  final AttachClinicalFileUseCase attachFile;
  final int? actorUserId;
  final bool canViewClinicalNotes;
  final bool canEditClinical;

  @override
  State<PatientProfileScreen> createState() => _PatientProfileScreenState();
}

class _PatientProfileScreenState extends State<PatientProfileScreen> {
  Patient? _patient;
  MedicalHistory? _history;
  List<ToothRecord> _teeth = const [];
  List<TreatmentPlan> _plans = const [];
  final Map<int, List<TreatmentLine>> _planLines = {};
  List<Visit> _visits = const [];
  List<ProgressNote> _notes = const [];
  List<Prescription> _prescriptions = const [];
  List<Consent> _consents = const [];
  List<ClinicalAttachment> _attachments = const [];
  List<ClinicTransaction> _transactions = const [];
  List<Service> _services = const [];
  List<Provider> _providers = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final pat = await widget.clinicalDao.getPatientById(widget.patientId);
    final hist = await widget.clinicalDao.getMedicalHistory(widget.patientId);
    final teeth = await widget.clinicalDao.listToothRecords(widget.patientId);
    final plans = await widget.clinicalDao.listTreatmentPlans(widget.patientId);
    final linesMap = <int, List<TreatmentLine>>{};
    for (final p in plans) {
      linesMap[p.id] = await widget.clinicalDao.listTreatmentLines(p.id);
    }
    final visits = await widget.bookingDao.listVisitsForPatient(
      widget.patientId,
    );
    final notes = await widget.clinicalDao.listProgressNotes(widget.patientId);
    final rxs = await widget.clinicalDao.listPrescriptions(widget.patientId);
    final consents = await widget.clinicalDao.listConsents(widget.patientId);
    final attachs = await widget.clinicalDao.listAttachments(widget.patientId);
    final txs = await widget.treasuryDao.listTransactionsForPatient(
      widget.patientId,
    );
    final services = await widget.setupDao.listActiveServices();
    final providers = await widget.setupDao.listActiveProviders();

    if (!mounted) return;
    setState(() {
      _patient = pat;
      _history = hist;
      _teeth = teeth;
      _plans = plans;
      _planLines
        ..clear()
        ..addAll(linesMap);
      _visits = visits;
      _notes = notes;
      _prescriptions = rxs;
      _consents = consents;
      _attachments = attachs;
      _transactions = txs;
      _services = services;
      _providers = providers;
      _loading = false;
    });
  }

  Future<void> _editMedicalHistory() async {
    var onAnticoagulants = _history?.onAnticoagulants ?? false;
    var pregnancy = _history?.pregnancy ?? false;
    var diabetes = DiabetesStatus.fromDbValue(
      _history?.diabetesStatus ?? DiabetesStatus.none.dbValue,
    );
    var asa = AsaStatus.fromDbValue(_history?.asaStatus ?? AsaStatus.i.dbValue);
    final allergiesCtrl = TextEditingController(
      text: _decodeList(_history?.allergiesJson).join(', '),
    );
    final chronicCtrl = TextEditingController(
      text: _decodeList(_history?.chronicDiseasesJson).join(', '),
    );
    final precautionsCtrl = TextEditingController(
      text: _history?.precautions ?? '',
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('تحديث التاريخ الطبي والتنبيهات'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: allergiesCtrl,
                    decoration: const InputDecoration(
                      labelText:
                          'الحساسية (افصل بفاصلة: Penicillin, Lidocaine)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: chronicCtrl,
                    decoration: const InputDecoration(
                      labelText: 'الأمراض المزمنة (افصل بفاصلة)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<DiabetesStatus>(
                    initialValue: diabetes,
                    decoration: const InputDecoration(labelText: 'حالة السكري'),
                    items: DiabetesStatus.values
                        .map(
                          (d) => DropdownMenuItem(
                            value: d,
                            child: Text(d.dbValue),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setDlg(() => diabetes = v ?? diabetes),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<AsaStatus>(
                    initialValue: asa,
                    decoration: const InputDecoration(labelText: 'تصنيف ASA'),
                    items: AsaStatus.values
                        .map(
                          (a) => DropdownMenuItem(
                            value: a,
                            child: Text('ASA ${a.dbValue}'),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setDlg(() => asa = v ?? asa),
                  ),
                  SwitchListTile(
                    title: const Text('يتناول مسيلات للدم (Anticoagulants)'),
                    value: onAnticoagulants,
                    onChanged: (v) => setDlg(() => onAnticoagulants = v),
                  ),
                  SwitchListTile(
                    title: const Text('حمل'),
                    value: pregnancy,
                    onChanged: (v) => setDlg(() => pregnancy = v),
                  ),
                  TextField(
                    controller: precautionsCtrl,
                    decoration: const InputDecoration(
                      labelText: 'احتياطات إضافية',
                    ),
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
    await widget.upsertMedicalHistory(
      UpsertMedicalHistoryInput(
        patientId: widget.patientId,
        allergies: allergiesCtrl.text
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
        chronicDiseases: chronicCtrl.text
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
        diabetesStatus: diabetes,
        asaStatus: asa,
        onAnticoagulants: onAnticoagulants,
        pregnancy: pregnancy,
        precautions: precautionsCtrl.text.trim().isEmpty
            ? null
            : precautionsCtrl.text.trim(),
        actorUserId: widget.actorUserId,
      ),
    );
    await _load();
  }

  Future<void> _openPlanBuilderDialog({TreatmentPlan? reviseFrom}) async {
    if (_services.isEmpty || _providers.isEmpty) return;
    int providerId = reviseFrom?.providerId ?? _providers.first.id;
    int selectedServiceId = _services.first.id;
    final toothKeyCtrl = TextEditingController();
    final titleCtrl = TextEditingController(
      text: reviseFrom?.title ?? 'خطة علاج أسنان',
    );
    final drafts = <PlanLineDraft>[];

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(
            reviseFrom == null
                ? 'إنشاء خطة علاج جديدة'
                : 'نسخة معدّلة من الخطة (Rev ${reviseFrom.revision + 1})',
          ),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(labelText: 'عنوان الخطة'),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int>(
                    initialValue: providerId,
                    decoration: const InputDecoration(
                      labelText: 'الطبيب المعالج',
                    ),
                    items: _providers
                        .map(
                          (d) => DropdownMenuItem(
                            value: d.id,
                            child: Text(d.nameAr),
                          ),
                        )
                        .toList(),
                    onChanged: (v) =>
                        setDlg(() => providerId = v ?? providerId),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: DropdownButtonFormField<int>(
                          initialValue: selectedServiceId,
                          decoration: const InputDecoration(
                            labelText: 'الإجراء',
                          ),
                          items: _services
                              .map(
                                (s) => DropdownMenuItem(
                                  value: s.id,
                                  child: Text(
                                    '${s.nameAr} (${ArabicLabels.egp(s.defaultFeeMinor)})',
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) => setDlg(
                            () => selectedServiceId = v ?? selectedServiceId,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: toothKeyCtrl,
                          decoration: const InputDecoration(
                            labelText: 'السن (مثلاً 36MO)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () {
                          final srv = _services.firstWhere(
                            (s) => s.id == selectedServiceId,
                          );
                          setDlg(() {
                            drafts.add(
                              PlanLineDraft(
                                serviceId: srv.id,
                                toothUniversalKey:
                                    toothKeyCtrl.text.trim().isEmpty
                                    ? null
                                    : toothKeyCtrl.text.trim(),
                                description: srv.nameAr,
                                unitFeeMinor: srv.defaultFeeMinor,
                                labFeeMinor: srv.defaultLabFeeMinor,
                              ),
                            );
                            toothKeyCtrl.clear();
                          });
                        },
                        child: const Text('إضافة'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ...drafts.asMap().entries.map(
                    (e) => ListTile(
                      dense: true,
                      title: Text(e.value.description ?? ''),
                      subtitle: Text(
                        'السن: ${e.value.toothUniversalKey ?? 'عام'} • ${ArabicLabels.egp(e.value.unitFeeMinor)}',
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => setDlg(() => drafts.removeAt(e.key)),
                      ),
                    ),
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
              onPressed: drafts.isEmpty ? null : () => Navigator.pop(ctx, true),
              child: const Text('حفظ الخطة'),
            ),
          ],
        ),
      ),
    );

    if (ok != true || drafts.isEmpty) return;
    if (reviseFrom == null) {
      await widget.createPlan(
        CreateTreatmentPlanInput(
          patientId: widget.patientId,
          providerId: providerId,
          title: titleCtrl.text.trim(),
          lines: drafts,
          actorUserId: widget.actorUserId,
        ),
      );
    } else {
      await widget.revisePlan(
        existingPlanId: reviseFrom.id,
        newLines: drafts,
        title: titleCtrl.text.trim(),
        actorUserId: widget.actorUserId,
      );
    }
    await _load();
  }

  Future<void> _openSoapNoteDialog() async {
    if (_providers.isEmpty) return;
    final sCtrl = TextEditingController();
    final oCtrl = TextEditingController();
    final aCtrl = TextEditingController();
    final pCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ملاحظة سريرية (SOAP) وتوقيع'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: sCtrl,
                  decoration: const InputDecoration(
                    labelText: 'S: شكوى المريض',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: oCtrl,
                  decoration: const InputDecoration(
                    labelText: 'O: الفحص السريري',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: aCtrl,
                  decoration: const InputDecoration(labelText: 'A: التشخيص'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: pCtrl,
                  decoration: const InputDecoration(
                    labelText: 'P: الخطة والخطوة التالية',
                  ),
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
            child: const Text('توقيع وحفظ نهائي'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await widget.signProgressNote.saveAndSign(
      patientId: widget.patientId,
      providerId: _providers.first.id,
      subjective: sCtrl.text.trim(),
      objective: oCtrl.text.trim(),
      assessment: aCtrl.text.trim(),
      planText: pCtrl.text.trim(),
      signNow: true,
      actorUserId: widget.actorUserId,
    );
    await _load();
  }

  Future<void> _openRxDialog() async {
    if (_providers.isEmpty) return;
    final selected = <DentalDrugPreset>[
      DentalConsentCatalog.commonDentalDrugs.first,
    ];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('إصدار روشتة طبية'),
          content: SizedBox(
            width: 480,
            child: ListView(
              shrinkWrap: true,
              children: DentalConsentCatalog.commonDentalDrugs.map((drug) {
                final checked = selected.contains(drug);
                return CheckboxListTile(
                  value: checked,
                  title: Text('${drug.name} (${drug.strength})'),
                  subtitle: Text(
                    '${drug.defaultFrequency} • ${drug.defaultDurationDays}',
                  ),
                  onChanged: (v) {
                    setDlg(() {
                      if (v == true) {
                        selected.add(drug);
                      } else {
                        selected.remove(drug);
                      }
                    });
                  },
                );
              }).toList(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: selected.isEmpty
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text('إصدار الروشتة'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || selected.isEmpty) return;
    await widget.issuePrescription(
      patientId: widget.patientId,
      providerId: _providers.first.id,
      items: selected
          .map(
            (d) => RxItemDraft(
              drugName: d.name,
              dosageForm: DosageForm.fromDbValue(d.dosageForm),
              strength: d.strength,
              frequency: d.defaultFrequency,
              durationDays: d.defaultDurationDays,
              instructions: d.instructions,
            ),
          )
          .toList(),
    );
    await _load();
  }

  Future<void> _openConsentDialog() async {
    final tpl = DentalConsentCatalog.templates.first;
    final bytes = await showDialog<List<int>>(
      context: context,
      builder: (_) => SignaturePadDialog(title: tpl.titleAr),
    );
    if (bytes == null || _patient == null) return;
    await widget.signConsent(
      patientId: widget.patientId,
      providerId: _providers.firstOrNull?.id,
      templateKey: tpl.key,
      titleAr: tpl.titleAr,
      bodyText: tpl.bodyAr,
      signerName: _patient!.nameAr,
      signaturePngBytes: bytes,
    );
    await _load();
  }

  static const List<(String, String, IconData)> _attachmentCategories = [
    ('xray', 'أشعة', Icons.medical_services),
    ('opg', 'بانوراما', Icons.panorama),
    ('cbct', 'مقطعية', Icons.view_in_ar),
    ('photo', 'صورة سريرية', Icons.camera_alt),
    ('doc', 'مستند', Icons.description),
    ('id_card', 'صورة الكارنيه', Icons.badge),
    ('insurance_card', 'صورة البطاقة', Icons.credit_card),
  ];

  Future<void> _attachFile() async {
    final category = await _pickAttachmentCategory();
    if (category == null || !mounted) return;
    // file_picker 13.x: static pickFile() → PlatformFile? (single pick).
    final picked = await FilePicker.pickFile();
    if (picked == null || picked.path == null) return;
    try {
      await widget.attachFile(
        patientId: widget.patientId,
        category: category,
        title: picked.name,
        sourceFile: File(picked.path!),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString()),
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
      return;
    }
    await _load();
  }

  Future<String?> _pickAttachmentCategory() {
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إرفاق ملف للمريض'),
        content: SizedBox(
          width: 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (value, label, icon) in _attachmentCategories)
                ListTile(
                  leading: Icon(icon, color: Color(0xFF4338CA)),
                  title: Text(label),
                  onTap: () => Navigator.pop(ctx, value),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
        ],
      ),
    );
  }

  Future<void> _openAttachmentViewer(ClinicalAttachment a) async {
    final dir = await resolveWritableAppDir('Attachments');
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: SafeArea(
          child: Stack(
            children: [
              InteractiveViewer(
                maxScale: 8,
                child: Center(
                  child: Image.file(
                    File(p.join(dir.path, a.relativePath)),
                    errorBuilder: (_, _, _) => const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'تعذر تحميل الصورة',
                        style: TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.topLeft,
                child: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes بايت';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} ك.ب';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} م.ب';
  }

  List<String> _decodeList(String? jsonStr) {
    if (jsonStr == null || jsonStr.isEmpty) return const [];
    try {
      final d = jsonDecode(jsonStr);
      if (d is List) return d.map((e) => e.toString()).toList();
    } catch (_) {}
    return const [];
  }

  @override
  Widget build(BuildContext context) {
    final p = _patient;
    if (_loading || p == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final tabs = <Tab>[
      const Tab(text: 'نظرة عامة'),
      const Tab(text: 'مخطط الأسنان'),
      const Tab(text: 'خطط العلاج'),
      const Tab(text: 'الزيارات'),
      if (widget.canViewClinicalNotes) const Tab(text: 'ملاحظات SOAP'),
      if (widget.canViewClinicalNotes) const Tab(text: 'الروشتات'),
      const Tab(text: 'الإقرارات والمرفقات'),
      const Tab(text: 'الحساب المالي'),
    ];

    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text('${p.nameAr} (${p.patientCode})'),
          bottom: TabBar(isScrollable: true, tabs: tabs),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: MedicalAlertBanner(history: _history),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _buildOverviewTab(p),
                  _buildOdontogramTab(),
                  _buildPlansTab(),
                  _buildVisitsTab(),
                  if (widget.canViewClinicalNotes) _buildNotesTab(),
                  if (widget.canViewClinicalNotes) _buildRxTab(),
                  _buildConsentsAndAttachTab(),
                  _buildFinancialTab(p),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOverviewTab(Patient p) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('الهاتف: ${p.phone}'),
                Text(
                  'السن: ${ArabicLabels.ageLabel(p.dateOfBirth) ?? 'غير محدد'}',
                ),
                Text(
                  'النوع: ${ArabicLabels.gender(p.gender)} • فصيلة الدم: ${p.bloodType}',
                ),
                Text('الرصيد المستحق: ${ArabicLabels.egp(p.balanceMinor)}'),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _editMedicalHistory,
                  icon: const Icon(Icons.medical_information),
                  label: const Text('تحديث التاريخ المرضي والتنبيهات'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildOdontogramTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: OdontogramWidget(
        records: _teeth,
        readOnly: !widget.canEditClinical,
        onToothUpdated: (tooth, status, surfaces, notes) async {
          await widget.chartTooth(
            patientId: widget.patientId,
            toothNumber: tooth,
            toothStatus: status,
            surfaces: surfaces,
            notes: notes,
          );
          await _load();
        },
      ),
    );
  }

  Widget _buildPlansTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (widget.canEditClinical)
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: () => _openPlanBuilderDialog(),
              icon: const Icon(Icons.add),
              label: const Text('خطة علاج جديدة'),
            ),
          ),
        const SizedBox(height: 12),
        ..._plans.map((plan) {
          final lines = _planLines[plan.id] ?? const [];
          return Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${plan.title ?? plan.planCode} (Rev ${plan.revision}) — ${plan.status}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      if (plan.status == TreatmentPlanStatus.draft.dbValue &&
                          widget.canEditClinical)
                        FilledButton(
                          onPressed: () async {
                            await widget.approvePlan(
                              planId: plan.id,
                              actorUserId: widget.actorUserId,
                            );
                            await _load();
                          },
                          child: const Text('اعتماد الخطة'),
                        ),
                      if (widget.canEditClinical) ...[
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: () =>
                              _openPlanBuilderDialog(reviseFrom: plan),
                          child: const Text('تعديل (نسخة جديدة)'),
                        ),
                      ],
                    ],
                  ),
                  const Divider(),
                  ...lines.map(
                    (l) => ListTile(
                      dense: true,
                      title: Text(
                        '${l.description ?? ''} ${l.toothUniversalKey != null ? '(${l.toothUniversalKey})' : ''}',
                      ),
                      subtitle: Text(
                        '${ArabicLabels.egp(l.totalFeeMinor)} • ${l.status}',
                      ),
                      trailing:
                          l.status != TreatmentLineStatus.completed.dbValue &&
                              widget.canEditClinical
                          ? OutlinedButton(
                              onPressed: () async {
                                await widget.completeLine(
                                  lineId: l.id,
                                  visitId: _visits.firstOrNull?.id,
                                  actorUserId: widget.actorUserId,
                                );
                                await _load();
                              },
                              child: const Text('إتمام'),
                            )
                          : const Icon(Icons.check_circle, color: Colors.green),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildVisitsTab() {
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _visits.length,
      itemBuilder: (ctx, i) {
        final v = _visits[i];
        return Card(
          child: ListTile(
            title: Text(
              'زيارة #${v.queueNumber} — ${ArabicLabels.visitStatus(v.status)}',
            ),
            subtitle: Text(v.chiefComplaint ?? ''),
          ),
        );
      },
    );
  }

  Widget _buildNotesTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (widget.canEditClinical)
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: _openSoapNoteDialog,
              icon: const Icon(Icons.note_add),
              label: const Text('إضافة وتوقيع ملاحظة SOAP'),
            ),
          ),
        const SizedBox(height: 12),
        ..._notes.map(
          (n) => Card(
            child: ListTile(
              title: Text(
                'S: ${n.subjective ?? ''} | A: ${n.assessment ?? ''}',
              ),
              subtitle: Text(
                'O: ${n.objective ?? ''} | P: ${n.planText ?? ''}',
              ),
              trailing: Chip(
                label: Text(n.isSigned ? 'موقّعة (مقفلة)' : 'مسودة'),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRxTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (widget.canEditClinical)
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: _openRxDialog,
              icon: const Icon(Icons.medication),
              label: const Text('إصدار روشتة جديدة'),
            ),
          ),
        const SizedBox(height: 12),
        ..._prescriptions.map(
          (rx) => Card(
            child: ListTile(
              title: Text('روشتة ${rx.rxNumber}'),
              subtitle: Text(rx.issuedAt.toString()),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildConsentsAndAttachTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: _openConsentDialog,
            icon: const Icon(Icons.draw),
            label: const Text('توقيع إقرار موافقة مستنيرة'),
          ),
        ),
        const SizedBox(height: 12),
        ..._consents.map(
          (c) => Card(
            child: ListTile(
              leading: const Icon(Icons.verified_user, color: Color(0xFF4338CA)),
              title: Text(c.titleAr),
              subtitle: Text(
                'الموقّع: ${c.signerName} • SHA256: ${c.signatureSha256.substring(0, 12)}...',
              ),
            ),
          ),
        ),
        const Divider(),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: _attachFile,
            icon: const Icon(Icons.attach_file),
            label: const Text('إرفاق ملف'),
          ),
        ),
        const SizedBox(height: 8),
        Text('المرفقات والأشعة (${_attachments.length})'),
        ..._attachments.map((a) {
          final isImage = a.mimeType.startsWith('image/');
          return ListTile(
            leading: Icon(
              isImage ? Icons.image : Icons.description,
              color: Color(0xFF4338CA),
            ),
            title: Text(a.title),
            subtitle: Text(
              '${ArabicLabels.attachmentCategory(a.category)} • ${_formatBytes(a.sizeBytes)}',
            ),
            trailing: Chip(
              label: Text(a.isSynced ? 'مُزامن' : 'محلي'),
              backgroundColor: a.isSynced
                  ? Colors.green.shade50
                  : Colors.orange.shade50,
            ),
            onTap: isImage ? () => _openAttachmentViewer(a) : null,
          );
        }),
      ],
    );
  }

  Widget _buildFinancialTab(Patient p) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: ListTile(
            title: const Text('الرصيد المستحق الحالي'),
            trailing: Text(
              ArabicLabels.egp(p.balanceMinor),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
        ),
        const SizedBox(height: 10),
        ..._transactions.map(
          (t) => Card(
            child: ListTile(
              title: Text(
                '${t.receiptNumber} — ${ArabicLabels.transactionCategory(t.category)}',
              ),
              subtitle: Text(ArabicLabels.paymentMethod(t.paymentMethod)),
              trailing: Text(ArabicLabels.egp(t.netAmountMinor)),
            ),
          ),
        ),
      ],
    );
  }
}
