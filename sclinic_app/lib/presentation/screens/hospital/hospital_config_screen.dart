import 'package:flutter/material.dart';

import '../../../core/services/facility_config_controller.dart';
import '../../../domain/enums/sclinic_enums.dart';
import '../../../domain/registry/medical_specialty_registry.dart';
import '../../theme/app_theme.dart';

class HospitalConfigScreen extends StatefulWidget {
  const HospitalConfigScreen({
    super.key,
    required this.facilityConfigController,
  });

  final FacilityConfigController facilityConfigController;

  @override
  State<HospitalConfigScreen> createState() => _HospitalConfigScreenState();
}

class _HospitalConfigScreenState extends State<HospitalConfigScreen> {
  late FacilityProfile _profile;
  late Set<String> _specialties;
  late Set<String> _subModules;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final cfg = widget.facilityConfigController.value;
    _profile = cfg.profile;
    _specialties = {...cfg.enabledSpecialties};
    _subModules = {...cfg.enabledSubModules};
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    await widget.facilityConfigController.saveConfig(
      profile: _profile,
      enabledSpecialties: _specialties,
      enabledSubModules: _subModules,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم حفظ هيكل التخصصات والأقسام بنجاح')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: ListView(
        children: [
          Row(
            children: [
              const Icon(Icons.local_hospital_outlined,
                  size: 28, color: AppTheme.primaryIndigo),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'هيكل العيادات وأقسام المستشفى (HIS)',
                      style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'تحديد نمط المنشأة والتخصصات الطبية والأقسام المساندة المفعّلة',
                      style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save_outlined),
                label: Text(_saving ? 'جاري الحفظ...' : 'حفظ الهيكل'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: DropdownButtonFormField<FacilityProfile>(
                initialValue: _profile,
                decoration: const InputDecoration(labelText: 'نمط المنشأة'),
                items: [
                  for (final p in FacilityProfile.values)
                    DropdownMenuItem(value: p, child: Text(p.labelAr)),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  setState(() {
                    _profile = v;
                    _subModules = v.defaultSubModules.map((e) => e.dbValue).toSet();
                  });
                },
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
                  const Text(
                    'التخصصات والعيادات الخارجية',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final sp in MedicalSpecialtyRegistry.specialties)
                        FilterChip(
                          label: Text(sp.labelAr),
                          selected: _specialties.contains(sp.key),
                          onSelected: (selected) {
                            setState(() {
                              if (selected) {
                                _specialties.add(sp.key);
                              } else if (_specialties.length > 1) {
                                _specialties.remove(sp.key);
                              }
                            });
                          },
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
                  const Text(
                    'أقسام المستشفى المساندة',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final sub in MedicalSpecialtyRegistry.subModules)
                        FilterChip(
                          label: Text(sub.labelAr),
                          selected: _subModules.contains(sub.key),
                          onSelected: (selected) {
                            setState(() {
                              if (selected) {
                                _subModules.add(sub.key);
                              } else {
                                _subModules.remove(sub.key);
                              }
                            });
                          },
                        ),
                    ],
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
