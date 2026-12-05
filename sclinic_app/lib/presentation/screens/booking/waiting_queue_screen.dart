import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';

import '../../../core/utils/arabic_labels.dart';
import '../../../data/local/daos/booking_dao.dart';
import '../../../data/local/daos/clinic_setup_dao.dart';
import '../../../data/local/daos/clinical_dao.dart';
import '../../../data/local/database.dart';
import '../../../domain/enums/sclinic_enums.dart';
import '../../../domain/usecases/check_in_walk_in_usecase.dart';

class WaitingQueueScreen extends StatefulWidget {
  const WaitingQueueScreen({
    super.key,
    required this.bookingDao,
    required this.clinicalDao,
    required this.setupDao,
    required this.checkInWalkIn,
    this.actorUserId,
    this.onOpenPatientProfile,
  });

  final BookingDao bookingDao;
  final ClinicalDao clinicalDao;
  final ClinicSetupDao setupDao;
  final CheckInWalkInUseCase checkInWalkIn;
  final int? actorUserId;
  final void Function(int patientId)? onOpenPatientProfile;

  @override
  State<WaitingQueueScreen> createState() => _WaitingQueueScreenState();
}

class _WaitingQueueScreenState extends State<WaitingQueueScreen> {
  List<Visit> _visits = const [];
  Map<int, Patient> _patients = const {};
  Map<int, Provider> _providers = const {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final visits = await widget.bookingDao.listVisitsForDate(DateTime.now());
    final pats = await widget.clinicalDao.listPatients();
    final provs = await widget.setupDao.listActiveProviders();
    if (!mounted) return;
    setState(() {
      _visits = visits;
      _patients = {for (final p in pats) p.id: p};
      _providers = {for (final d in provs) d.id: d};
      _loading = false;
    });
  }

  Future<void> _walkInDialog() async {
    final patients = _patients.values.toList();
    final providers = _providers.values.toList();
    if (patients.isEmpty) return;

    int? patientId = patients.first.id;
    int? providerId = providers.firstOrNull?.id;
    final complaintCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('تسجيل حضور بدون موعد (Walk-in)'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int?>(
                  initialValue: patientId,
                  decoration: const InputDecoration(labelText: 'المريض'),
                  items: patients
                      .map(
                        (p) => DropdownMenuItem<int?>(
                          value: p.id,
                          child: Text('${p.nameAr} — ${p.phone}'),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setDlg(() => patientId = v),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int?>(
                  initialValue: providerId,
                  decoration: const InputDecoration(labelText: 'الطبيب'),
                  items: providers
                      .map(
                        (d) => DropdownMenuItem<int?>(
                          value: d.id,
                          child: Text(d.nameAr),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setDlg(() => providerId = v),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: complaintCtrl,
                  decoration: const InputDecoration(labelText: 'الشكوى الرئيسية'),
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
              child: const Text('إصدار رقم دور'),
            ),
          ],
        ),
      ),
    );

    if (ok == true && patientId != null) {
      await widget.checkInWalkIn(
        patientId: patientId!,
        providerId: providerId,
        chiefComplaint: complaintCtrl.text.trim().isEmpty
            ? null
            : complaintCtrl.text.trim(),
        actorUserId: widget.actorUserId,
      );
      await _load();
    }
  }

  Future<void> _setVisitStatus(Visit v, VisitStatus status) async {
    await widget.bookingDao.updateVisit(
      v.id,
      VisitsCompanion(
        status: Value(status.dbValue),
        startedAt: status == VisitStatus.inTreatment
            ? Value(DateTime.now())
            : const Value.absent(),
        endedAt: status == VisitStatus.finished
            ? Value(DateTime.now())
            : const Value.absent(),
        updatedAt: Value(DateTime.now()),
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('طابور الانتظار والزيارات اليومية'),
        actions: [
          FilledButton.icon(
            onPressed: _walkInDialog,
            icon: const Icon(Icons.person_add_alt_1),
            label: const Text('حضور مباشر (Walk-in)'),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _visits.isEmpty
              ? const Center(child: Text('لا توجد زيارات مسجلة اليوم'))
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: _visits.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (ctx, i) {
                    final v = _visits[i];
                    final pat = _patients[v.patientId];
                    final doc = v.providerId != null
                        ? _providers[v.providerId!]
                        : null;
                    return Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: Colors.teal.shade700,
                          child: Text(
                            '#${v.queueNumber}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        title: Text(pat?.nameAr ?? 'مريض #${v.patientId}'),
                        subtitle: Text(
                          '${doc?.nameAr ?? 'بدون طبيب'} • ${ArabicLabels.visitStatus(v.status)}${v.chiefComplaint != null ? ' • ${v.chiefComplaint}' : ''}',
                        ),
                        trailing: Wrap(
                          spacing: 8,
                          children: [
                            if (v.status == VisitStatus.waiting.dbValue)
                              FilledButton(
                                onPressed: () =>
                                    _setVisitStatus(v, VisitStatus.inTreatment),
                                child: const Text('دخول للطبيب'),
                              ),
                            if (v.status == VisitStatus.inTreatment.dbValue)
                              FilledButton(
                                onPressed: () =>
                                    _setVisitStatus(v, VisitStatus.finished),
                                child: const Text('إنهاء الزيارة'),
                              ),
                            if (widget.onOpenPatientProfile != null)
                              OutlinedButton(
                                onPressed: () =>
                                    widget.onOpenPatientProfile!(v.patientId),
                                child: const Text('الملف الطبي'),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
