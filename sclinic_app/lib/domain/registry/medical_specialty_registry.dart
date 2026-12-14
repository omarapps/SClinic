import 'dart:convert';

import '../enums/sclinic_enums.dart';

class SpecialtyDescriptor {
  const SpecialtyDescriptor({
    required this.key,
    required this.group,
    required this.labelAr,
    required this.labelEn,
    required this.isDeep,
    required this.route,
  });

  final String key;
  final String group;
  final String labelAr;
  final String labelEn;
  final bool isDeep;
  final String route;
}

class SubModuleDescriptor {
  const SubModuleDescriptor({
    required this.key,
    required this.labelAr,
    required this.labelEn,
    required this.route,
  });

  final String key;
  final String labelAr;
  final String labelEn;
  final String route;
}

class FacilityConfig {
  const FacilityConfig({
    this.profile = FacilityProfile.singleClinic,
    this.enabledSpecialties = const {'dental'},
    this.enabledSubModules = const {},
    this.defaultSpecialty = 'dental',
  });

  final FacilityProfile profile;
  final Set<String> enabledSpecialties;
  final Set<String> enabledSubModules;
  final String defaultSpecialty;

  factory FacilityConfig.fromSettingsMap(Map<String, String> settings) {
    final profile = FacilityProfile.fromDbValue(
      settings['facility_profile'] ?? 'single_clinic',
    );
    final rawSpecs = MedicalSpecialtyRegistry.parseStringSet(
      settings['enabled_specialties'],
    );
    final enabledSpecs = rawSpecs.isNotEmpty
        ? MedicalSpecialtyRegistry.normalizeSpecialties(rawSpecs)
        : <String>{'dental'};

    final rawSubs = settings.containsKey('enabled_submodules')
        ? MedicalSpecialtyRegistry.parseStringSet(settings['enabled_submodules'])
        : profile.defaultSubModules.map((e) => e.dbValue).toSet();

    final defSpec = settings['default_specialty']?.trim();
    final resolvedDef =
        defSpec != null && defSpec.isNotEmpty ? defSpec : enabledSpecs.first;

    return FacilityConfig(
      profile: profile,
      enabledSpecialties: enabledSpecs,
      enabledSubModules: MedicalSpecialtyRegistry.normalizeSubModules(rawSubs),
      defaultSpecialty: resolvedDef,
    );
  }
}

/// Canonical registry matching `SBusinessSuite/.../MedicalSpecialtyRegistry.php`
/// so SBS and SClinic share identical specialty & hospital sub-module keys.
abstract final class MedicalSpecialtyRegistry {
  static const List<SpecialtyDescriptor> specialties = [
    SpecialtyDescriptor(
      key: 'dental',
      group: 'core',
      labelAr: 'طب الأسنان',
      labelEn: 'Dental Clinic',
      isDeep: true,
      route: '/patients',
    ),
    SpecialtyDescriptor(
      key: 'ophthalmology',
      group: 'core',
      labelAr: 'طب وجراحة العيون',
      labelEn: 'Ophthalmology',
      isDeep: true,
      route: '/specialties/ophthalmology',
    ),
    SpecialtyDescriptor(
      key: 'general',
      group: 'core',
      labelAr: 'الطب العام',
      labelEn: 'General Practice',
      isDeep: false,
      route: '/specialties/general',
    ),
    SpecialtyDescriptor(
      key: 'internal_medicine',
      group: 'other',
      labelAr: 'الباطنة',
      labelEn: 'Internal Medicine',
      isDeep: false,
      route: '/specialties/internal_medicine',
    ),
    SpecialtyDescriptor(
      key: 'cardiology',
      group: 'other',
      labelAr: 'القلب والأوعية الدموية',
      labelEn: 'Cardiology',
      isDeep: false,
      route: '/specialties/cardiology',
    ),
    SpecialtyDescriptor(
      key: 'pediatrics',
      group: 'other',
      labelAr: 'الأطفال وحديثي الولادة',
      labelEn: 'Pediatrics',
      isDeep: false,
      route: '/specialties/pediatrics',
    ),
    SpecialtyDescriptor(
      key: 'obgyn',
      group: 'other',
      labelAr: 'النساء والتوليد',
      labelEn: 'Obstetrics & Gynecology',
      isDeep: false,
      route: '/specialties/obgyn',
    ),
    SpecialtyDescriptor(
      key: 'orthopedics',
      group: 'other',
      labelAr: 'العظام والمفاصل',
      labelEn: 'Orthopedics',
      isDeep: false,
      route: '/specialties/orthopedics',
    ),
    SpecialtyDescriptor(
      key: 'general_surgery',
      group: 'other',
      labelAr: 'الجراحة العامة',
      labelEn: 'General Surgery',
      isDeep: false,
      route: '/specialties/general_surgery',
    ),
    SpecialtyDescriptor(
      key: 'ent',
      group: 'other',
      labelAr: 'الأنف والأذن والحنجرة',
      labelEn: 'ENT',
      isDeep: false,
      route: '/specialties/ent',
    ),
    SpecialtyDescriptor(
      key: 'dermatology',
      group: 'other',
      labelAr: 'الجلدية والتجميل',
      labelEn: 'Dermatology',
      isDeep: false,
      route: '/specialties/dermatology',
    ),
    SpecialtyDescriptor(
      key: 'neurology',
      group: 'other',
      labelAr: 'المخ والأعصاب',
      labelEn: 'Neurology',
      isDeep: false,
      route: '/specialties/neurology',
    ),
    SpecialtyDescriptor(
      key: 'urology',
      group: 'other',
      labelAr: 'المسالك البولية',
      labelEn: 'Urology',
      isDeep: false,
      route: '/specialties/urology',
    ),
  ];

  static const List<SubModuleDescriptor> subModules = [
    SubModuleDescriptor(
      key: 'lab',
      labelAr: 'المعمل والتحاليل',
      labelEn: 'Laboratory (LIS)',
      route: '/hospital/lab',
    ),
    SubModuleDescriptor(
      key: 'radiology',
      labelAr: 'الأشعة والتصوير',
      labelEn: 'Radiology (RIS)',
      route: '/hospital/radiology',
    ),
    SubModuleDescriptor(
      key: 'pharmacy',
      labelAr: 'الصيدلية السريرية',
      labelEn: 'Clinical Pharmacy',
      route: '/hospital/pharmacy',
    ),
    SubModuleDescriptor(
      key: 'or_surgery',
      labelAr: 'العمليات الجراحية',
      labelEn: 'Operating Room (OR)',
      route: '/hospital/or',
    ),
    SubModuleDescriptor(
      key: 'inpatient',
      labelAr: 'الإقامة الداخلية والأسرّة',
      labelEn: 'Inpatient & Wards',
      route: '/hospital/inpatient',
    ),
    SubModuleDescriptor(
      key: 'emergency',
      labelAr: 'الطوارئ والفرز',
      labelEn: 'Emergency & Triage',
      route: '/hospital/emergency',
    ),
  ];

  static final Set<String> allSpecialtyKeys =
      specialties.map((s) => s.key).toSet();

  static final Set<String> allSubModuleKeys =
      subModules.map((s) => s.key).toSet();

  static SpecialtyDescriptor? findSpecialty(String key) {
    for (final s in specialties) {
      if (s.key == key) return s;
    }
    return null;
  }

  static SubModuleDescriptor? findSubModule(String key) {
    for (final s in subModules) {
      if (s.key == key) return s;
    }
    return null;
  }

  static Set<String> parseStringSet(String? raw) {
    if (raw == null || raw.trim().isEmpty) return <String>{};
    final trimmed = raw.trim();
    if (trimmed.startsWith('[')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is List) {
          return decoded
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toSet();
        }
      } catch (_) {}
    }
    return trimmed
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
  }

  static Set<String>? parseNullableScopeSet(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final trimmed = raw.trim();
    if (trimmed == 'null') return null;
    return parseStringSet(trimmed);
  }

  static Set<String> normalizeSpecialties(Set<String> raw) {
    final out = <String>{};
    for (final item in raw) {
      if (item.startsWith('oph_')) {
        out.add('ophthalmology');
      } else if (item == 'general_dentistry' ||
          item == 'oral_surgery' ||
          item == 'orthodontics' ||
          item == 'endodontics' ||
          item == 'periodontics' ||
          item == 'prosthodontics' ||
          item == 'pediatric_dentistry' ||
          item == 'cosmetic_dentistry' ||
          item == 'dental_radiology' ||
          item == 'dental_implantology') {
        out.add('dental');
      } else if (allSpecialtyKeys.contains(item)) {
        out.add(item);
      }
    }
    if (out.isEmpty) {
      out.add('dental');
    }
    return out;
  }

  static Set<String> normalizeSubModules(Set<String> raw) {
    return raw.where(allSubModuleKeys.contains).toSet();
  }

  /// Double-gate: Facility Enabled ∩ User Allowed (null = unrestricted).
  static bool isSpecialtyVisible({
    required String key,
    required Set<String> facilityEnabled,
    Set<String>? userAllowed,
  }) {
    final normalizedFacility = normalizeSpecialties(facilityEnabled);
    if (!normalizedFacility.contains(key)) return false;
    if (userAllowed == null) return true;
    final normalizedUser = userAllowed.expand((s) {
      if (s.startsWith('oph_')) return ['ophthalmology', s];
      if (s == 'general_dentistry') return ['dental', s];
      return [s];
    }).toSet();
    return normalizedUser.contains(key);
  }

  /// Double-gate: Facility Enabled ∩ User Allowed (null = unrestricted).
  static bool isSubModuleVisible({
    required String key,
    required Set<String> facilityEnabled,
    Set<String>? userAllowed,
  }) {
    if (!facilityEnabled.contains(key)) return false;
    if (userAllowed == null) return true;
    return userAllowed.contains(key);
  }
}
