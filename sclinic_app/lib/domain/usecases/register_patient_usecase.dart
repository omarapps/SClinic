import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/security/audit_logger.dart';
import '../../core/services/outbox_enqueuer.dart';
import '../../core/utils/auto_code_generator.dart';
import '../../core/utils/contact_validators.dart';
import '../../data/local/daos/clinical_dao.dart';
import '../../data/local/database.dart';
import '../enums/sclinic_enums.dart';

class RegisterPatientInput {
  const RegisterPatientInput({
    required this.nameAr,
    this.nameEn,
    required this.phone,
    this.phoneAlt,
    this.email,
    this.nationalId,
    this.address,
    this.dateOfBirth,
    this.gender = Gender.male,
    this.bloodType = BloodType.none,
    this.source = PatientSource.walkIn,
    this.actorUserId,
    this.allowDuplicatePhoneOrId = false,
  });

  final String nameAr;
  final String? nameEn;
  final String phone;
  final String? phoneAlt;
  final String? email;
  final String? nationalId;
  final String? address;
  final DateTime? dateOfBirth;
  final Gender gender;
  final BloodType bloodType;
  final PatientSource source;
  final int? actorUserId;
  final bool allowDuplicatePhoneOrId;
}

class DuplicatePatientWarningException implements Exception {
  const DuplicatePatientWarningException(this.candidates);
  final List<Patient> candidates;

  @override
  String toString() =>
      'DuplicatePatientWarningException: يوجد مريض مسجل بنفس الهاتف أو الرقم القومي (${candidates.first.nameAr})';
}

class RegisterPatientUseCase {
  const RegisterPatientUseCase({
    required this._db,
    required this._clinicalDao,
    required this._outboxEnqueuer,
    required this._auditLogger,
  });

  final AppDatabase _db;
  final ClinicalDao _clinicalDao;
  final OutboxEnqueuer _outboxEnqueuer;
  final AuditLogger _auditLogger;

  static const _uuid = Uuid();

  Future<Patient> call(RegisterPatientInput input) async {
    final nameAr = input.nameAr.trim();
    if (nameAr.isEmpty) {
      throw ArgumentError('اسم المريض مطلوب');
    }
    final phoneErr = ContactValidators.validatePhone(input.phone);
    if (phoneErr != null) {
      throw ArgumentError(phoneErr);
    }

    if (!input.allowDuplicatePhoneOrId) {
      final dups = await _clinicalDao.findDuplicateCandidates(
        phone: input.phone.trim(),
        nationalId: input.nationalId,
      );
      if (dups.isNotEmpty) {
        throw DuplicatePatientWarningException(dups);
      }
    }

    final uuid = _uuid.v4();
    final code = AutoCodeGenerator.patientCode();

    final patientId = await _db.transaction(() async {
      final id = await _clinicalDao.insertPatient(
        PatientsCompanion.insert(
          uuid: uuid,
          patientCode: code,
          nameAr: nameAr,
          nameEn: Value(input.nameEn?.trim().isEmpty == true
              ? null
              : input.nameEn?.trim()),
          gender: Value(input.gender.dbValue),
          dateOfBirth: Value(input.dateOfBirth),
          phone: input.phone.trim(),
          phoneAlt: Value(input.phoneAlt?.trim()),
          email: Value(input.email?.trim()),
          nationalId: Value(input.nationalId?.trim()),
          address: Value(input.address?.trim()),
          bloodType: Value(input.bloodType.dbValue),
          source: Value(input.source.dbValue),
        ),
      );

      await _outboxEnqueuer.enqueueIfLinked(
        entityType: 'clinic.patient_upsert',
        entityUuid: uuid,
        payload: {
          'client_uuid': uuid,
          'event_type': 'clinic.patient_upsert',
          'occurred_at': DateTime.now().toUtc().toIso8601String(),
          'data': {
            'patient_uuid': uuid,
            'patient_code': code,
            'name_ar': nameAr,
            'name_en': input.nameEn?.trim(),
            'gender': input.gender.dbValue,
            'date_of_birth': input.dateOfBirth?.toIso8601String().split('T').first,
            'phone': input.phone.trim(),
            'phone_alt': input.phoneAlt?.trim(),
            'email': input.email?.trim(),
            'national_id': input.nationalId?.trim(),
            'address': input.address?.trim(),
            'blood_type': input.bloodType.dbValue,
            'source': input.source.dbValue,
            'status': 'active',
          },
        },
      );

      if (input.actorUserId != null) {
        await _auditLogger.log(
          userId: input.actorUserId!,
          action: 'patient.registered',
          entityType: 'patient',
          entityId: id,
          details: {'code': code, 'name_ar': nameAr},
        );
      }
      return id;
    });

    return (await _clinicalDao.getPatientById(patientId))!;
  }
}
