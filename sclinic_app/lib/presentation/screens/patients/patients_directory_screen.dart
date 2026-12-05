import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/arabic_labels.dart';
import '../../../data/local/daos/clinical_dao.dart';
import '../../../data/local/database.dart';
import '../../../domain/enums/sclinic_enums.dart';
import '../../../domain/usecases/register_patient_usecase.dart';

class PatientsDirectoryScreen extends StatefulWidget {
  const PatientsDirectoryScreen({
    super.key,
    required this.clinicalDao,
    required this.registerPatient,
    this.actorUserId,
    required this.onOpenProfile,
  });

  final ClinicalDao clinicalDao;
  final RegisterPatientUseCase registerPatient;
  final int? actorUserId;
  final void Function(int patientId) onOpenProfile;

  @override
  State<PatientsDirectoryScreen> createState() =>
      _PatientsDirectoryScreenState();
}

class _PatientsDirectoryScreenState extends State<PatientsDirectoryScreen> {
  List<Patient> _patients = const [];
  String _search = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final rows = await widget.clinicalDao.listPatients(search: _search);
    if (!mounted) return;
    setState(() {
      _patients = rows;
      _loading = false;
    });
  }

  Future<void> _openRegisterDialog() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final nationalIdCtrl = TextEditingController();
    final addressCtrl = TextEditingController();
    final ageCtrl = TextEditingController();
    DateTime? selectedDob;
    var gender = Gender.male;
    var source = PatientSource.walkIn;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('تسجيل مريض جديد'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'الاسم الكامل *'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: phoneCtrl,
                    decoration:
                        const InputDecoration(labelText: 'رقم الموبايل / الواتساب *'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('patient_age_field'),
                          controller: ageCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(3),
                          ],
                          onChanged: (v) {
                            selectedDob = ArabicLabels.dateOfBirthFromAge(
                              int.tryParse(v.trim()),
                            );
                          },
                          decoration: const InputDecoration(
                            labelText: 'السن (بالسنوات)',
                            hintText: 'مثال: 28',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.cake_outlined, size: 17),
                          label: Text(
                            selectedDob == null
                                ? 'تاريخ الميلاد (اختياري)'
                                : '${selectedDob!.year}-${selectedDob!.month.toString().padLeft(2, '0')}-${selectedDob!.day.toString().padLeft(2, '0')}',
                          ),
                          onPressed: () async {
                            final now = DateTime.now();
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: selectedDob ??
                                  DateTime(now.year - 25, now.month, now.day),
                              firstDate: DateTime(1900),
                              lastDate: now,
                            );
                            if (picked != null) {
                              setDlg(() {
                                selectedDob = picked;
                                final calcAge =
                                    ArabicLabels.ageFromDateOfBirth(picked);
                                ageCtrl.text =
                                    calcAge != null ? '$calcAge' : '';
                              });
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: nationalIdCtrl,
                    decoration: const InputDecoration(labelText: 'الرقم القومي (اختياري)'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<Gender>(
                          initialValue: gender,
                          decoration: const InputDecoration(labelText: 'النوع'),
                          items: const [
                            DropdownMenuItem(value: Gender.male, child: Text('ذكر')),
                            DropdownMenuItem(value: Gender.female, child: Text('أنثى')),
                          ],
                          onChanged: (v) => setDlg(() => gender = v ?? gender),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<PatientSource>(
                          initialValue: source,
                          decoration: const InputDecoration(labelText: 'مصدر القدوم'),
                          items: const [
                            DropdownMenuItem(
                                value: PatientSource.walkIn, child: Text('حضور مباشر')),
                            DropdownMenuItem(
                                value: PatientSource.phone, child: Text('هاتف')),
                            DropdownMenuItem(
                                value: PatientSource.online, child: Text('أونلاين')),
                            DropdownMenuItem(
                                value: PatientSource.referral, child: Text('تحويل')),
                          ],
                          onChanged: (v) => setDlg(() => source = v ?? source),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: addressCtrl,
                    decoration: const InputDecoration(labelText: 'العنوان'),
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

    if (ok != true || !mounted) return;
    final ageRaw = ageCtrl.text.trim();
    if (ageRaw.isNotEmpty) {
      final parsedAge = int.tryParse(ageRaw);
      if (parsedAge == null || parsedAge < 0 || parsedAge > 120) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('يرجى إدخال سن صحيح بين 0 و 120 سنة'),
            backgroundColor: Colors.red.shade700,
          ),
        );
        return;
      }
    }
    final dob = selectedDob ??
        ArabicLabels.dateOfBirthFromAge(int.tryParse(ageRaw));
    try {
      final created = await widget.registerPatient(
        RegisterPatientInput(
          nameAr: nameCtrl.text,
          phone: phoneCtrl.text,
          dateOfBirth: dob,
          nationalId: nationalIdCtrl.text.trim().isEmpty
              ? null
              : nationalIdCtrl.text.trim(),
          address: addressCtrl.text.trim().isEmpty
              ? null
              : addressCtrl.text.trim(),
          gender: gender,
          source: source,
          actorUserId: widget.actorUserId,
        ),
      );
      await _load();
      if (mounted) widget.onOpenProfile(created.id);
    } on DuplicatePatientWarningException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.amber.shade800),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red.shade700),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('سجل المرضى'),
        actions: [
          FilledButton.icon(
            onPressed: _openRegisterDialog,
            icon: const Icon(Icons.person_add),
            label: const Text('مريض جديد'),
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
                hintText: 'بحث بالاسم أو الهاتف أو كود المريض أو الرقم القومي...',
              ),
              onChanged: (v) {
                _search = v;
                _load();
              },
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _patients.isEmpty
                    ? const Center(child: Text('لا يوجد مرضى مطابقين'))
                    : ListView.separated(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: _patients.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (ctx, i) {
                          final p = _patients[i];
                          final ageText = ArabicLabels.ageLabel(p.dateOfBirth);
                          return Card(
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: Colors.teal.shade700,
                                child: Text(
                                  p.nameAr.characters.first,
                                  style: const TextStyle(color: Colors.white),
                                ),
                              ),
                              title: Text('${p.nameAr} (${p.patientCode})'),
                              subtitle: Text(
                                '${ageText != null ? 'السن: $ageText • ' : ''}هاتف: ${p.phone} • الرصيد المتبقي: ${ArabicLabels.egp(p.balanceMinor)}',
                              ),
                              trailing: FilledButton.tonal(
                                onPressed: () => widget.onOpenProfile(p.id),
                                child: const Text('فتح الملف'),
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
