import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/security/secret_hasher.dart';
import '../../domain/enums/sclinic_enums.dart';
import 'database.dart';

/// Seeds default admin/cashier accounts, chairs, dentist, schedules,
/// AnswerMachine reminder templates, and 40 dental services (`RFC-SCL-001`).
class DatabaseSeeder {
  DatabaseSeeder(this._db);

  final AppDatabase _db;
  static const Uuid _uuid = Uuid();

  /// Production first-launch bootstrap: seeds ONLY the default `admin` owner
  /// account + main cashbox CB-01 + default AnswerMachine templates.
  Future<void> seedDefaultAdminOnly() async {
    final existingUsers = await (_db.select(_db.users)..limit(1)).get();
    if (existingUsers.isNotEmpty) return;

    await _db.transaction(() async {
      final adminId = await _db.into(_db.users).insert(
            UsersCompanion.insert(
              uuid: _uuid.v4(),
              username: 'admin',
              fullName: 'مدير العيادة',
              passwordHash: SecretHasher.hashSecret('admin'),
              pinHash: SecretHasher.hashSecret('1234'),
              role: UserRole.owner.dbValue,
              mustChangePassword: const Value(true),
            ),
          );

      final mainCashboxId = await _db.into(_db.cashboxes).insert(
            CashboxesCompanion.insert(
              uuid: _uuid.v4(),
              code: 'CB-01',
              name: 'الخزينة الرئيسية',
              assignedUserId: Value(adminId),
            ),
          );

      await (_db.update(_db.users)..where((u) => u.id.equals(adminId))).write(
        UsersCompanion(assignedCashboxId: Value(mainCashboxId)),
      );

      await _seedDefaultSettings();
    });
  }

  /// Full dev/initial clinic seed (idempotent).
  Future<void> seedIfEmpty() async {
    final existingUsers = await (_db.select(_db.users)..limit(1)).get();
    if (existingUsers.isNotEmpty) return;

    await _db.transaction(() async {
      // 1. Users + Cashboxes
      final adminId = await _db.into(_db.users).insert(
            UsersCompanion.insert(
              uuid: _uuid.v4(),
              username: 'admin',
              fullName: 'مدير العيادة',
              passwordHash: SecretHasher.hashSecret('admin'),
              pinHash: SecretHasher.hashSecret('1234'),
              role: UserRole.owner.dbValue,
              mustChangePassword: const Value(true),
            ),
          );

      final mainCashboxId = await _db.into(_db.cashboxes).insert(
            CashboxesCompanion.insert(
              uuid: _uuid.v4(),
              code: 'CB-01',
              name: 'الخزينة الرئيسية',
              assignedUserId: Value(adminId),
            ),
          );

      await (_db.update(_db.users)..where((u) => u.id.equals(adminId))).write(
        UsersCompanion(assignedCashboxId: Value(mainCashboxId)),
      );

      final cashierId = await _db.into(_db.users).insert(
            UsersCompanion.insert(
              uuid: _uuid.v4(),
              username: 'reception1',
              fullName: 'موظف الاستقبال 1',
              passwordHash: SecretHasher.hashSecret('1234'),
              pinHash: SecretHasher.hashSecret('2222'),
              role: UserRole.receptionist.dbValue,
            ),
          );

      final receptionCashboxId = await _db.into(_db.cashboxes).insert(
            CashboxesCompanion.insert(
              uuid: _uuid.v4(),
              code: 'CB-02',
              name: 'خزينة الاستقبال',
              assignedUserId: Value(cashierId),
            ),
          );

      await (_db.update(_db.users)..where((u) => u.id.equals(cashierId)))
          .write(
        UsersCompanion(assignedCashboxId: Value(receptionCashboxId)),
      );

      // 2. Chairs
      final chair1Id = await _db.into(_db.chairs).insert(
            ChairsCompanion.insert(
              uuid: _uuid.v4(),
              code: 'CHR-01',
              nameAr: 'كرسي الأسنان 1',
              nameEn: const Value('Dental Chair 1'),
            ),
          );
      await _db.into(_db.chairs).insert(
            ChairsCompanion.insert(
              uuid: _uuid.v4(),
              code: 'CHR-02',
              nameAr: 'كرسي الأسنان 2',
              nameEn: const Value('Dental Chair 2'),
            ),
          );

      // 3. Default Dentist + Sat-Thu 10:00-22:00 Schedule
      final providerId = await _db.into(_db.providers).insert(
            ProvidersCompanion.insert(
              uuid: _uuid.v4(),
              code: 'DR-001',
              nameAr: 'د. أحمد محمود',
              nameEn: const Value('Dr. Ahmed Mahmoud'),
              titleAr: const Value('أخصائي طب وجراحة الفم والأسنان'),
              specialty: Value(DentalSpecialty.generalDentistry.dbValue),
              colorHex: const Value('#0D9488'),
              consultationFeeMinor: const Value(30000), // 300 EGP
              defaultChairId: Value(chair1Id),
              commissionType: Value(CommissionType.percentage.dbValue),
              commissionValue: const Value(4000), // 40%
            ),
          );

      // ISO weekdays: 6=Sat, 7=Sun, 1=Mon, 2=Tue, 3=Wed, 4=Thu
      for (final day in [6, 7, 1, 2, 3, 4]) {
        await _db.into(_db.providerSchedules).insert(
              ProviderSchedulesCompanion.insert(
                uuid: _uuid.v4(),
                providerId: providerId,
                chairId: Value(chair1Id),
                dayOfWeek: day,
                startTimeMinutes: 10 * 60,
                endTimeMinutes: 22 * 60,
              ),
            );
      }

      // 4. 40 Dental Services (whole-pound fees => * 100 minor)
      await _seedDentalServices();

      // 5. Default Settings & AnswerMachine Templates
      await _seedDefaultSettings();
    });
  }

  Future<void> _seedDefaultSettings() async {
    final defaults = <String, String>{
      'clinic_name_ar': 'عيادة سويزات لطب الأسنان',
      'clinic_name_en': 'Suezat Dental Clinic',
      'slot_granularity_min': '15',
      'slot_buffer_min': '0',
      'default_recall_months': '6',
      'am_enabled': 'true',
      'am_channel_kind': 'whatsapp',
      'am_templates_json': jsonEncode(_defaultAnswerMachineTemplates),
    };

    for (final entry in defaults.entries) {
      await _db.into(_db.clinicSettings).insertOnConflictUpdate(
            ClinicSettingsCompanion.insert(
              key: entry.key,
              value: entry.value,
            ),
          );
    }
  }

  Future<void> _seedDentalServices() async {
    const services = <_SeedService>[
      // Diagnostic & Radiology (5)
      _SeedService('DNT-001', 'كشف وفحص مبدئي', 'Initial Oral Exam', 'general_dentistry', 'diagnostic', 20, 300, false, false, true),
      _SeedService('DNT-002', 'استشارة متابعة', 'Follow-up Consultation', 'general_dentistry', 'diagnostic', 15, 150, false, false, false),
      _SeedService('DNT-003', 'أشعة سينية ذروية (Periapical)', 'Periapical X-Ray', 'dental_radiology', 'radiology', 10, 150, false, false, false),
      _SeedService('DNT-004', 'أشعة بانوراما (OPG)', 'Panoramic X-Ray (OPG)', 'dental_radiology', 'radiology', 15, 450, false, false, false),
      _SeedService('DNT-005', 'أشعة مقطعية ثلاثية الأبعاد (CBCT)', 'CBCT 3D Scan', 'dental_radiology', 'radiology', 20, 1200, false, false, false),
      // Preventive & Periodontics (5)
      _SeedService('DNT-006', 'تنظيف جير وتلميع (Scaling & Polishing)', 'Scaling & Polishing', 'periodontics', 'preventive', 30, 600, false, false, true),
      _SeedService('DNT-007', 'كحت عميق للجيوب اللثوية (ربع فك)', 'Deep Scaling / Root Planing (Quadrant)', 'periodontics', 'periodontics', 45, 900, false, false, true),
      _SeedService('DNT-008', 'تطبيق فلورايد موضعي', 'Topical Fluoride Application', 'pediatric_dentistry', 'preventive', 15, 300, false, false, true),
      _SeedService('DNT-009', 'سد شقوق الضروس (Fissure Sealant)', 'Pit & Fissure Sealant', 'pediatric_dentistry', 'preventive', 20, 400, false, false, false),
      _SeedService('DNT-010', 'استطالة التاج الجراحية', 'Crown Lengthening', 'periodontics', 'periodontics', 45, 2500, true, true, false),
      // Restorative (6)
      _SeedService('DNT-011', 'حشو ضوئي سطح واحد (Simple Composite)', 'Simple Composite Filling (1 Surface)', 'general_dentistry', 'restorative', 30, 800, false, false, false),
      _SeedService('DNT-012', 'حشو ضوئي سطحين (Compound Composite)', 'Compound Composite (2 Surfaces)', 'general_dentistry', 'restorative', 40, 1100, false, false, false),
      _SeedService('DNT-013', 'حشو ضوئي مركب (Complex MOD)', 'Complex Composite (3+ Surfaces)', 'general_dentistry', 'restorative', 45, 1400, false, false, false),
      _SeedService('DNT-014', 'حشو زجاجي أيونومر (GIC)', 'Glass Ionomer Filling', 'general_dentistry', 'restorative', 25, 600, false, false, false),
      _SeedService('DNT-015', 'تغطية عصب مباشر/غير مباشر', 'Pulp Capping (Direct/Indirect)', 'general_dentistry', 'restorative', 25, 500, false, false, false),
      _SeedService('DNT-016', 'بناء قلب للضرس (Core Build-up)', 'Core Build-up', 'prosthodontics', 'restorative', 30, 1000, false, false, false),
      // Endodontics (6)
      _SeedService('DNT-017', 'علاج جذور سن أمامي', 'Root Canal — Anterior', 'endodontics', 'endodontics', 45, 1800, false, true, false),
      _SeedService('DNT-018', 'علاج جذور ضاحك', 'Root Canal — Premolar', 'endodontics', 'endodontics', 60, 2300, false, true, false),
      _SeedService('DNT-019', 'علاج جذور ضرس خلفي', 'Root Canal — Molar', 'endodontics', 'endodontics', 75, 3200, false, true, false),
      _SeedService('DNT-020', 'إعادة علاج جذور ضرس', 'Endodontic Retreatment', 'endodontics', 'endodontics', 90, 4000, false, true, false),
      _SeedService('DNT-021', 'فتح طارئ وتخفيف ألم العصب', 'Emergency Pulpotomy / Access', 'endodontics', 'endodontics', 25, 600, false, false, false),
      _SeedService('DNT-022', 'وتد فايبر بوست (Fiber Post)', 'Fiber Post Placement', 'endodontics', 'endodontics', 30, 900, false, false, false),
      // Oral Surgery (5)
      _SeedService('DNT-023', 'خلع بسيط لسن أو ضرس', 'Simple Extraction', 'oral_surgery', 'oral_surgery', 25, 600, true, true, false),
      _SeedService('DNT-024', 'خلع جراحي لضرس مكسور', 'Surgical Extraction', 'oral_surgery', 'oral_surgery', 45, 1500, true, true, false),
      _SeedService('DNT-025', 'خلع ضرس عقل مدفون جراحياً', 'Impacted Wisdom Tooth Extraction', 'oral_surgery', 'oral_surgery', 60, 3000, true, true, false),
      _SeedService('DNT-026', 'فتح وتصريف خراج سني', 'Abscess Incision & Drainage', 'oral_surgery', 'oral_surgery', 25, 700, true, true, false),
      _SeedService('DNT-027', 'فك غرز جراحية ومتابعة التئام', 'Suture Removal & Post-Op Review', 'oral_surgery', 'oral_surgery', 15, 200, false, false, false),
      // Prosthodontics (5)
      _SeedService('DNT-028', 'طربوش بورسلين على معدن (PFM Crown)', 'PFM Crown', 'prosthodontics', 'prosthodontics', 45, 3000, false, true, false, labFeeEgp: 900),
      _SeedService('DNT-029', 'طربوش زيركونيا كامل (Zirconia Crown)', 'Zirconia Crown', 'prosthodontics', 'prosthodontics', 45, 5000, false, true, false, labFeeEgp: 1600),
      _SeedService('DNT-030', 'طربوش إيماكس تجميلي (E-Max)', 'E-Max Crown / Onlay', 'prosthodontics', 'prosthodontics', 45, 6000, false, true, false, labFeeEgp: 2000),
      _SeedService('DNT-031', 'تركيب جسر ثابت (للوحدة)', 'Fixed Bridge (Per Unit)', 'prosthodontics', 'prosthodontics', 60, 4500, false, true, false, labFeeEgp: 1400),
      _SeedService('DNT-032', 'طقم أسنان كامل / جزئي مرن', 'Complete / Flexible Partial Denture', 'prosthodontics', 'prosthodontics', 45, 7000, false, true, false, labFeeEgp: 2500),
      // Implantology (3)
      _SeedService('DNT-033', 'غرسة أسنان جراحية (المرحلة الأولى)', 'Dental Implant Fixture Placement', 'dental_implantology', 'implantology', 60, 12000, true, true, false, labFeeEgp: 3500),
      _SeedService('DNT-034', 'تركيب التاج النهائي فوق الغرسة', 'Implant Crown Restoration', 'dental_implantology', 'implantology', 45, 6000, false, true, false, labFeeEgp: 2200),
      _SeedService('DNT-035', 'زراعة عظم / رفع جيب أنفي', 'Bone Graft / Sinus Lift', 'dental_implantology', 'implantology', 60, 5500, true, true, false, labFeeEgp: 2000),
      // Cosmetic, Orthodontics & Pediatric (5)
      _SeedService('DNT-036', 'تبييض الأسنان بالليزر (عيادة)', 'In-Office Laser Whitening', 'cosmetic_dentistry', 'cosmetic', 60, 3500, false, false, false),
      _SeedService('DNT-037', 'عدسات تجميلية فينير (للسنة)', 'Porcelain Veneer (Per Tooth)', 'cosmetic_dentistry', 'cosmetic', 45, 7000, false, true, false, labFeeEgp: 2400),
      _SeedService('DNT-038', 'فحص وتركيب تقويم أسنان معدني', 'Orthodontic Braces Setup', 'orthodontics', 'orthodontics', 60, 15000, false, true, false),
      _SeedService('DNT-039', 'جلسة شد ومتابعة تقويم شهرية', 'Monthly Orthodontic Adjustment', 'orthodontics', 'orthodontics', 25, 800, false, false, false),
      _SeedService('DNT-040', 'علاج عصب وحشو سن لبني (Pulpotomy)', 'Pediatric Pulpotomy + SSC', 'pediatric_dentistry', 'pediatric', 35, 1200, false, true, false),
    ];

    await _db.batch((batch) {
      batch.insertAll(
        _db.services,
        services
            .map(
              (s) => ServicesCompanion.insert(
                uuid: _uuid.v4(),
                code: s.code,
                nameAr: s.nameAr,
                nameEn: Value(s.nameEn),
                specialty: Value(s.specialty),
                category: Value(s.category),
                defaultDurationMin: Value(s.durationMin),
                defaultFeeMinor: Value(s.feeEgp * 100),
                defaultLabFeeMinor: Value(s.labFeeEgp * 100),
                isSurgical: Value(s.isSurgical),
                requiresConsent: Value(s.requiresConsent),
                triggersRecall: Value(s.triggersRecall),
              ),
            )
            .toList(),
      );
    });
  }

  static const Map<String, String> _defaultAnswerMachineTemplates = {
    'appointment_confirmation':
        'أهلاً {patient_name}، تم تأكيد حجز موعدك في {clinic_name} مع {doctor_name} يوم {date} الساعة {time}. نسعد بخدمتك.',
    'appointment_reminder_24h':
        'تذكير من {clinic_name}: موعدك غداً {date} الساعة {time} مع {doctor_name} ({service_name}). في حال الرغبة في التعديل يرجى التواصل معنا.',
    'appointment_reminder_2h':
        'تذكير بموعدك اليوم في {clinic_name} الساعة {time} مع {doctor_name}. نرجو الحضور قبل الموعد بـ 10 دقائق.',
    'appointment_rescheduled':
        'أهلاً {patient_name}، تم تعديل موعدك في {clinic_name} ليصبح يوم {date} الساعة {time} مع {doctor_name}.',
    'appointment_cancelled':
        'أهلاً {patient_name}، تم إلغاء موعدك في {clinic_name} بتاريخ {date}. يمكنك الحجز مجدداً في أي وقت.',
    'recall_due':
        'أهلاً {patient_name}، حان موعد الفحص الدوري وتنظيف الأسنان في {clinic_name} للحفاظ على صحة ابتسامتك. تواصل معنا لتحديد الموعد.',
    'post_op_care':
        'تعليمات ما بعد الإجراء من {clinic_name}: يرجى العض على الشاش 45 دقيقة وتجنب المشروبات الساخنة والالتزام بالوصفة الطبية.',
  };
}

class _SeedService {
  const _SeedService(
    this.code,
    this.nameAr,
    this.nameEn,
    this.specialty,
    this.category,
    this.durationMin,
    this.feeEgp,
    this.isSurgical,
    this.requiresConsent,
    this.triggersRecall, {
    this.labFeeEgp = 0,
  });

  final String code;
  final String nameAr;
  final String nameEn;
  final String specialty;
  final String category;
  final int durationMin;
  final int feeEgp;
  final bool isSurgical;
  final bool requiresConsent;
  final bool triggersRecall;
  final int labFeeEgp;
}
