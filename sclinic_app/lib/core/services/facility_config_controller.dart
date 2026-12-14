import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../data/local/daos/clinic_setup_dao.dart';
import '../../domain/enums/sclinic_enums.dart';
import '../../domain/registry/medical_specialty_registry.dart';

/// Holds the active facility scale, enabled specialties, and hospital sub-modules
/// loaded from `ClinicSettings`, notifying `AppShell` & `AppRouter` reactively.
class FacilityConfigController extends ValueNotifier<FacilityConfig> {
  FacilityConfigController(this._setupDao) : super(const FacilityConfig());

  final ClinicSetupDao _setupDao;

  Future<void> reload() async {
    final map = await _setupDao.getAllSettings();
    value = FacilityConfig.fromSettingsMap(map);
  }

  Future<void> saveConfig({
    required FacilityProfile profile,
    required Set<String> enabledSpecialties,
    required Set<String> enabledSubModules,
    String? defaultSpecialty,
  }) async {
    final normalizedSpecs =
        MedicalSpecialtyRegistry.normalizeSpecialties(enabledSpecialties);
    final normalizedSubs =
        MedicalSpecialtyRegistry.normalizeSubModules(enabledSubModules);
    final resolvedDefault = (defaultSpecialty != null &&
            normalizedSpecs.contains(defaultSpecialty))
        ? defaultSpecialty
        : normalizedSpecs.first;

    await _setupDao.setSetting('facility_profile', profile.dbValue);
    await _setupDao.setSetting(
      'enabled_specialties',
      jsonEncode(normalizedSpecs.toList()),
    );
    await _setupDao.setSetting(
      'enabled_submodules',
      jsonEncode(normalizedSubs.toList()),
    );
    await _setupDao.setSetting('default_specialty', resolvedDefault);

    value = FacilityConfig(
      profile: profile,
      enabledSpecialties: normalizedSpecs,
      enabledSubModules: normalizedSubs,
      defaultSpecialty: resolvedDefault,
    );
  }
}
