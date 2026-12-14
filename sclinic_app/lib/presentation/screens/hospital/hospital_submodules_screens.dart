import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../data/local/daos/hospital_dao.dart';
import '../../../data/local/database.dart';
import '../../theme/app_theme.dart';

/// Worklist screen shared by Lab, Radiology, and OR sub-modules.
class HospitalOrderWorklistScreen extends StatefulWidget {
  const HospitalOrderWorklistScreen({
    super.key,
    required this.orderType,
    required this.titleAr,
    required this.subtitleAr,
    required this.icon,
    required this.hospitalDao,
  });

  final String orderType;
  final String titleAr;
  final String subtitleAr;
  final IconData icon;
  final HospitalDao hospitalDao;

  @override
  State<HospitalOrderWorklistScreen> createState() =>
      _HospitalOrderWorklistScreenState();
}

class _HospitalOrderWorklistScreenState
    extends State<HospitalOrderWorklistScreen> {
  static const _uuid = Uuid();
  List<ClinicalOrder> _orders = const [];
  List<Patient> _patients = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant HospitalOrderWorklistScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orderType != widget.orderType) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final orders = await widget.hospitalDao.listOrdersByType(widget.orderType);
    final patients = await widget.hospitalDao.listActivePatients();
    if (!mounted) return;
    setState(() {
      _orders = orders;
      _patients = patients;
      _loading = false;
    });
  }

  Future<void> _showNewOrderDialog() async {
    int? patientId = _patients.isNotEmpty ? _patients.first.id : null;
    final nameCtrl = TextEditingController();
    final indicationCtrl = TextEditingController();
    var priority = 'normal';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text('إضافة طلب — ${widget.titleAr}'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int?>(
                  initialValue: patientId,
                  decoration: const InputDecoration(labelText: 'المريض'),
                  items: [
                    for (final p in _patients)
                      DropdownMenuItem(
                        value: p.id,
                        child: Text('${p.nameAr} (${p.patientCode})'),
                      ),
                  ],
                  onChanged: (v) => setDlg(() => patientId = v),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'اسم الفحص / الإجراء'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: priority,
                  decoration: const InputDecoration(labelText: 'الأولوية'),
                  items: const [
                    DropdownMenuItem(value: 'normal', child: Text('عادي')),
                    DropdownMenuItem(value: 'urgent', child: Text('عاجل')),
                  ],
                  onChanged: (v) => setDlg(() => priority = v ?? 'normal'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: indicationCtrl,
                  decoration: const InputDecoration(labelText: 'المبرر السريري'),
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
                if (patientId == null || nameCtrl.text.trim().isEmpty) return;
                final seq = DateTime.now().millisecondsSinceEpoch % 100000;
                await widget.hospitalDao.insertClinicalOrder(
                  ClinicalOrdersCompanion.insert(
                    uuid: _uuid.v4(),
                    orderCode: '${widget.orderType.toUpperCase()}-$seq',
                    patientId: patientId!,
                    orderType: widget.orderType,
                    itemCode: 'ORD-$seq',
                    itemName: nameCtrl.text.trim(),
                    priority: Value(priority),
                    clinicalIndication: Value(
                      indicationCtrl.text.trim().isEmpty
                          ? null
                          : indicationCtrl.text.trim(),
                    ),
                  ),
                );
                if (ctx.mounted) Navigator.of(ctx).pop();
                await _load();
              },
              child: const Text('إضافة'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                Row(
                  children: [
                    Icon(widget.icon, size: 28, color: AppTheme.primaryIndigo),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.titleAr,
                            style: const TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            widget.subtitleAr,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: _patients.isEmpty ? null : _showNewOrderDialog,
                      icon: const Icon(Icons.add),
                      label: const Text('طلب جديد'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (_orders.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(28),
                      child: Center(child: Text('لا توجد طلبات مسجلة في قائمة العمل.')),
                    ),
                  )
                else
                  for (final order in _orders)
                    Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        title: Text('${order.orderCode} — ${order.itemName}'),
                        subtitle: Text(
                          order.findingsText ??
                              order.clinicalIndication ??
                              'الحالة: ${order.status}',
                        ),
                        trailing: Wrap(
                          spacing: 8,
                          children: [
                            Chip(label: Text(order.status)),
                            if (order.status != 'completed')
                              OutlinedButton(
                                onPressed: () async {
                                  await widget.hospitalDao.updateClinicalOrder(
                                    order.id,
                                    ClinicalOrdersCompanion(
                                      status: const Value('completed'),
                                      performedAt: Value(DateTime.now()),
                                      updatedAt: Value(DateTime.now()),
                                    ),
                                  );
                                  await _load();
                                },
                                child: const Text('اعتماد النتيجة'),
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

class PharmacyDispensingScreen extends StatefulWidget {
  const PharmacyDispensingScreen({super.key, required this.hospitalDao});

  final HospitalDao hospitalDao;

  @override
  State<PharmacyDispensingScreen> createState() =>
      _PharmacyDispensingScreenState();
}

class _PharmacyDispensingScreenState extends State<PharmacyDispensingScreen> {
  List<Prescription> _rows = const [];
  List<ClinicalOrder> _pharmacyOrders = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final rows = await widget.hospitalDao.listPrescriptionsWorklist();
    final orders = await widget.hospitalDao.listOrdersByType('pharmacy');
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _pharmacyOrders = orders;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                const Row(
                  children: [
                    Icon(Icons.local_pharmacy_outlined,
                        size: 28, color: AppTheme.primaryIndigo),
                    SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'الصيدلية السريرية',
                            style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            'مراجعة وصرف الوصفات الطبية الصادرة من العيادات',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (_rows.isEmpty && _pharmacyOrders.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(28),
                      child: Center(child: Text('لا توجد روشتات للصرف حالياً.')),
                    ),
                  )
                else ...[
                  for (final ord in _pharmacyOrders)
                    Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        title: Text('${ord.orderCode} — ${ord.itemName}'),
                        subtitle: Text(ord.clinicalIndication ?? 'الحالة: ${ord.status}'),
                        trailing: Wrap(
                          spacing: 8,
                          children: [
                            Chip(label: Text(ord.status)),
                            if (ord.status != 'completed')
                              FilledButton(
                                onPressed: () async {
                                  await widget.hospitalDao.updateClinicalOrder(
                                    ord.id,
                                    ClinicalOrdersCompanion(
                                      status: const Value('completed'),
                                      performedAt: Value(DateTime.now()),
                                      updatedAt: Value(DateTime.now()),
                                    ),
                                  );
                                  await _load();
                                },
                                child: const Text('صرف'),
                              ),
                          ],
                        ),
                      ),
                    ),
                  for (final rx in _rows)
                    Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        title: Text(rx.rxNumber),
                        subtitle: Text(rx.notes ?? 'صادرة بتاريخ ${rx.issuedAt.toLocal().toString().split(' ').first}'),
                        trailing: const Chip(label: Text('E-Rx')),
                      ),
                    ),
                ],
              ],
            ),
    );
  }
}

class InpatientBoardScreen extends StatefulWidget {
  const InpatientBoardScreen({super.key, required this.hospitalDao});

  final HospitalDao hospitalDao;

  @override
  State<InpatientBoardScreen> createState() => _InpatientBoardScreenState();
}

class _InpatientBoardScreenState extends State<InpatientBoardScreen> {
  static const _uuid = Uuid();
  List<HospitalWard> _wards = const [];
  List<HospitalAdmission> _admissions = const [];
  List<Patient> _patients = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final wards = await widget.hospitalDao.listWards();
    final admissions = await widget.hospitalDao.listAdmissions();
    final patients = await widget.hospitalDao.listActivePatients();
    if (!mounted) return;
    setState(() {
      _wards = wards;
      _admissions = admissions;
      _patients = patients;
      _loading = false;
    });
  }

  Future<void> _showAddWardDialog() async {
    final codeCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إضافة جناح'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: codeCtrl,
              decoration: const InputDecoration(labelText: 'الكود (مثلاً ICU-1)'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'اسم الجناح'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () async {
              if (codeCtrl.text.trim().isEmpty || nameCtrl.text.trim().isEmpty) {
                return;
              }
              await widget.hospitalDao.insertWard(
                HospitalWardsCompanion.insert(
                  uuid: _uuid.v4(),
                  code: codeCtrl.text.trim(),
                  nameAr: nameCtrl.text.trim(),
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

  Future<void> _showAdmitDialog() async {
    if (_wards.isEmpty || _patients.isEmpty) return;
    var wardId = _wards.first.id;
    var patientId = _patients.first.id;
    final bedCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('تسكين مريض'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                initialValue: patientId,
                decoration: const InputDecoration(labelText: 'المريض'),
                items: [
                  for (final p in _patients)
                    DropdownMenuItem(value: p.id, child: Text(p.nameAr)),
                ],
                onChanged: (v) => setDlg(() => patientId = v ?? patientId),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                initialValue: wardId,
                decoration: const InputDecoration(labelText: 'الجناح'),
                items: [
                  for (final w in _wards)
                    DropdownMenuItem(value: w.id, child: Text(w.nameAr)),
                ],
                onChanged: (v) => setDlg(() => wardId = v ?? wardId),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: bedCtrl,
                decoration: const InputDecoration(labelText: 'رقم السرير'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                final seq = DateTime.now().millisecondsSinceEpoch % 100000;
                await widget.hospitalDao.insertAdmission(
                  HospitalAdmissionsCompanion.insert(
                    uuid: _uuid.v4(),
                    admissionCode: 'ADM-$seq',
                    patientId: patientId,
                    wardId: wardId,
                    bedLabel: Value(
                      bedCtrl.text.trim().isEmpty ? null : bedCtrl.text.trim(),
                    ),
                  ),
                );
                if (ctx.mounted) Navigator.of(ctx).pop();
                await _load();
              },
              child: const Text('تسكين'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                Row(
                  children: [
                    const Icon(Icons.bed_outlined,
                        size: 28, color: AppTheme.primaryIndigo),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'الإقامة الداخلية والأسرّة',
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _showAddWardDialog,
                      icon: const Icon(Icons.add_home_work_outlined),
                      label: const Text('إضافة جناح'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: (_wards.isNotEmpty && _patients.isNotEmpty)
                          ? _showAdmitDialog
                          : null,
                      icon: const Icon(Icons.person_add_alt_1),
                      label: const Text('تسكين مريض'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final w in _wards)
                      SizedBox(
                        width: 220,
                        child: Card(
                          child: ListTile(
                            title: Text(w.nameAr),
                            subtitle: Text('${w.code} • سعة ${w.bedCapacity} سرير'),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                for (final adm in _admissions)
                  Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: ListTile(
                      title: Text('${adm.admissionCode} — مريض #${adm.patientId}'),
                      subtitle: Text('جناح #${adm.wardId} ${adm.bedLabel ?? ''}'),
                      trailing: Wrap(
                        spacing: 8,
                        children: [
                          Chip(label: Text(adm.status)),
                          if (adm.status == 'admitted')
                            OutlinedButton(
                              onPressed: () async {
                                await widget.hospitalDao.updateAdmission(
                                  adm.id,
                                  HospitalAdmissionsCompanion(
                                    status: const Value('discharged'),
                                    dischargedAt: Value(DateTime.now()),
                                    updatedAt: Value(DateTime.now()),
                                  ),
                                );
                                await _load();
                              },
                              child: const Text('خروج'),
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

class EmergencyBoardScreen extends StatefulWidget {
  const EmergencyBoardScreen({super.key, required this.hospitalDao});

  final HospitalDao hospitalDao;

  @override
  State<EmergencyBoardScreen> createState() => _EmergencyBoardScreenState();
}

class _EmergencyBoardScreenState extends State<EmergencyBoardScreen> {
  static const _uuid = Uuid();
  List<EmergencyVisit> _visits = const [];
  List<Patient> _patients = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final visits = await widget.hospitalDao.listEmergencyVisits();
    final patients = await widget.hospitalDao.listActivePatients();
    if (!mounted) return;
    setState(() {
      _visits = visits;
      _patients = patients;
      _loading = false;
    });
  }

  Future<void> _showRegisterErDialog() async {
    if (_patients.isEmpty) return;
    var patientId = _patients.first.id;
    var triageLevel = 3;
    final complaintCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('تسجيل حالة طوارئ'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                initialValue: patientId,
                decoration: const InputDecoration(labelText: 'المريض'),
                items: [
                  for (final p in _patients)
                    DropdownMenuItem(value: p.id, child: Text(p.nameAr)),
                ],
                onChanged: (v) => setDlg(() => patientId = v ?? patientId),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                initialValue: triageLevel,
                decoration: const InputDecoration(labelText: 'درجة الفرز'),
                items: const [
                  DropdownMenuItem(value: 1, child: Text('1 — إنعاش فوري')),
                  DropdownMenuItem(value: 2, child: Text('2 — حرج')),
                  DropdownMenuItem(value: 3, child: Text('3 — عاجل')),
                  DropdownMenuItem(value: 4, child: Text('4 — متوسط')),
                  DropdownMenuItem(value: 5, child: Text('5 — غير عاجل')),
                ],
                onChanged: (v) => setDlg(() => triageLevel = v ?? 3),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: complaintCtrl,
                decoration: const InputDecoration(labelText: 'الشكوى الرئيسية'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                if (complaintCtrl.text.trim().isEmpty) return;
                final seq = DateTime.now().millisecondsSinceEpoch % 100000;
                await widget.hospitalDao.insertEmergencyVisit(
                  EmergencyVisitsCompanion.insert(
                    uuid: _uuid.v4(),
                    erCode: 'ER-$seq',
                    patientId: patientId,
                    triageLevel: Value(triageLevel),
                    chiefComplaint: complaintCtrl.text.trim(),
                  ),
                );
                if (ctx.mounted) Navigator.of(ctx).pop();
                await _load();
              },
              child: const Text('تسجيل'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                Row(
                  children: [
                    const Icon(Icons.emergency_outlined,
                        size: 28, color: AppTheme.dangerRed),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'الطوارئ والفرز',
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: _patients.isEmpty ? null : _showRegisterErDialog,
                      icon: const Icon(Icons.add_alert_outlined),
                      label: const Text('تسجيل حالة طوارئ'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (_visits.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(28),
                      child: Center(child: Text('لا توجد حالات طوارئ مفتوحة.')),
                    ),
                  )
                else
                  for (final er in _visits)
                    Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        title: Text('${er.erCode} — ${er.chiefComplaint}'),
                        subtitle: Text('فرز: ${er.triageLevel} • الحالة: ${er.disposition}'),
                        trailing: Wrap(
                          spacing: 8,
                          children: [
                            Chip(label: Text('Triage ${er.triageLevel}')),
                            if (er.disposition == 'waiting')
                              OutlinedButton(
                                onPressed: () async {
                                  await widget.hospitalDao.updateEmergencyVisit(
                                    er.id,
                                    EmergencyVisitsCompanion(
                                      disposition: const Value('discharged'),
                                      closedAt: Value(DateTime.now()),
                                      updatedAt: Value(DateTime.now()),
                                    ),
                                  );
                                  await _load();
                                },
                                child: const Text('إنهاء / خروج'),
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
