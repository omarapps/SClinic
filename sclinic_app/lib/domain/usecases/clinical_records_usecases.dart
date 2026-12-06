import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../core/security/audit_logger.dart';
import '../../core/services/outbox_enqueuer.dart';
import '../../core/utils/app_storage_dir.dart';
import '../../core/utils/auto_code_generator.dart';
import '../../data/local/daos/clinic_setup_dao.dart';
import '../../data/local/daos/clinical_dao.dart';
import '../../data/local/database.dart';
import '../enums/sclinic_enums.dart';

class SignedNoteImmutableException implements Exception {
  const SignedNoteImmutableException();

  @override
  String toString() =>
      'SignedNoteImmutableException: الملاحظة السريرية موقّعة ولا يمكن تعديلها';
}

/// Creates or signs a SOAP [ProgressNote] (`ADR-SCL-08`: immutable once signed).
class SignProgressNoteUseCase {
  const SignProgressNoteUseCase({
    required this._db,
    required this._clinicalDao,
    required this._setupDao,
    required this._outboxEnqueuer,
    required this._auditLogger,
  });

  final AppDatabase _db;
  final ClinicalDao _clinicalDao;
  final ClinicSetupDao _setupDao;
  final OutboxEnqueuer _outboxEnqueuer;
  final AuditLogger _auditLogger;

  static const _uuid = Uuid();

  Future<ProgressNote> saveAndSign({
    int? existingNoteId,
    required int patientId,
    int? visitId,
    int? planId,
    required int providerId,
    String? subjective,
    String? objective,
    String? assessment,
    String? planText,
    String? proceduresDone,
    DateTime? nextVisitDate,
    bool signNow = true,
    int? actorUserId,
  }) async {
    if (existingNoteId != null) {
      final existing = await _clinicalDao.getProgressNoteById(existingNoteId);
      if (existing != null && existing.isSigned) {
        throw const SignedNoteImmutableException();
      }
    }

    final patient = await _clinicalDao.getPatientById(patientId);
    final provider = await _setupDao.getProviderById(providerId);
    final now = DateTime.now();
    final uuid = _uuid.v4();

    final noteId = await _db.transaction(() async {
      late int id;
      String effectiveUuid = uuid;
      if (existingNoteId != null) {
        final existing = await _clinicalDao.getProgressNoteById(existingNoteId);
        effectiveUuid = existing?.uuid ?? uuid;
        id = existingNoteId;
        await _clinicalDao.updateProgressNote(
          existingNoteId,
          ProgressNotesCompanion(
            subjective: Value(subjective),
            objective: Value(objective),
            assessment: Value(assessment),
            planText: Value(planText),
            proceduresDone: Value(proceduresDone),
            nextVisitDate: Value(nextVisitDate),
            isSigned: Value(signNow),
            signedAt: Value(signNow ? now : null),
            updatedAt: Value(now),
          ),
        );
      } else {
        id = await _clinicalDao.insertProgressNote(
          ProgressNotesCompanion.insert(
            uuid: uuid,
            patientId: patientId,
            visitId: Value(visitId),
            planId: Value(planId),
            providerId: providerId,
            subjective: Value(subjective),
            objective: Value(objective),
            assessment: Value(assessment),
            planText: Value(planText),
            proceduresDone: Value(proceduresDone),
            nextVisitDate: Value(nextVisitDate),
            isSigned: Value(signNow),
            signedAt: Value(signNow ? now : null),
          ),
        );
      }

      if (signNow) {
        await _outboxEnqueuer.enqueueIfLinked(
          entityType: 'clinic.progress_note_signed',
          entityUuid: effectiveUuid,
          payload: {
            'client_uuid': effectiveUuid,
            'event_type': 'clinic.progress_note_signed',
            'occurred_at': now.toUtc().toIso8601String(),
            'data': {
              'note_uuid': effectiveUuid,
              'patient_uuid': patient?.uuid,
              'provider_remote_id': provider?.remoteId,
              'subjective': subjective,
              'objective': objective,
              'assessment': assessment,
              'plan_text': planText,
              'procedures_done': proceduresDone,
              'next_visit_date': nextVisitDate
                  ?.toIso8601String()
                  .split('T')
                  .first,
              'signed_at': now.toUtc().toIso8601String(),
            },
          },
        );
        if (actorUserId != null) {
          await _auditLogger.log(
            userId: actorUserId,
            action: 'progress_note.signed',
            entityType: 'progress_note',
            entityId: id,
          );
        }
      }
      return id;
    });

    return (await _clinicalDao.getProgressNoteById(noteId))!;
  }
}

class RxItemDraft {
  const RxItemDraft({
    required this.drugName,
    this.dosageForm = DosageForm.tablet,
    this.strength,
    required this.frequency,
    required this.durationDays,
    this.instructions,
  });

  final String drugName;
  final DosageForm dosageForm;
  final String? strength;
  final String frequency;
  final String durationDays;
  final String? instructions;
}

class IssuePrescriptionUseCase {
  const IssuePrescriptionUseCase({
    required this._db,
    required this._clinicalDao,
    required this._outboxEnqueuer,
  });

  final AppDatabase _db;
  final ClinicalDao _clinicalDao;
  final OutboxEnqueuer _outboxEnqueuer;

  static const _uuid = Uuid();

  Future<Prescription> call({
    required int patientId,
    int? visitId,
    required int providerId,
    required List<RxItemDraft> items,
    String? notes,
  }) async {
    if (items.isEmpty) {
      throw ArgumentError('يجب إضافة صنف دوائي واحد على الأقل للروشتة');
    }
    final patient = await _clinicalDao.getPatientById(patientId);
    final rxUuid = _uuid.v4();
    final rxNum = AutoCodeGenerator.rxNumber();
    final now = DateTime.now();

    final rxId = await _db.transaction(() async {
      final id = await _clinicalDao.insertPrescription(
        PrescriptionsCompanion.insert(
          uuid: rxUuid,
          rxNumber: rxNum,
          patientId: patientId,
          visitId: Value(visitId),
          providerId: providerId,
          issuedAt: Value(now),
          notes: Value(notes),
        ),
      );
      for (final item in items) {
        await _clinicalDao.insertPrescriptionItem(
          PrescriptionItemsCompanion.insert(
            uuid: _uuid.v4(),
            prescriptionId: id,
            drugName: item.drugName,
            dosageForm: Value(item.dosageForm.dbValue),
            strength: Value(item.strength),
            frequency: item.frequency,
            durationDays: item.durationDays,
            instructions: Value(item.instructions),
          ),
        );
      }

      await _outboxEnqueuer.enqueueIfLinked(
        entityType: 'clinic.prescription_issued',
        entityUuid: rxUuid,
        payload: {
          'client_uuid': rxUuid,
          'event_type': 'clinic.prescription_issued',
          'occurred_at': now.toUtc().toIso8601String(),
          'data': {
            'rx_uuid': rxUuid,
            'rx_number': rxNum,
            'patient_uuid': patient?.uuid,
            'items': items
                .map(
                  (i) => {
                    'drug_name': i.drugName,
                    'dosage_form': i.dosageForm.dbValue,
                    'strength': i.strength,
                    'frequency': i.frequency,
                    'duration_days': i.durationDays,
                    'instructions': i.instructions,
                  },
                )
                .toList(),
          },
        },
      );
      return id;
    });

    return (await _clinicalDao.listPrescriptions(
      patientId,
    )).firstWhere((r) => r.id == rxId);
  }
}

class SignConsentUseCase {
  const SignConsentUseCase({
    required this._db,
    required this._clinicalDao,
    required this._outboxEnqueuer,
  });

  final AppDatabase _db;
  final ClinicalDao _clinicalDao;
  final OutboxEnqueuer _outboxEnqueuer;

  static const _uuid = Uuid();

  Future<Consent> call({
    required int patientId,
    int? visitId,
    int? planId,
    int? providerId,
    required String templateKey,
    required String titleAr,
    required String bodyText,
    required String signerName,
    required List<int> signaturePngBytes,
  }) async {
    final patient = await _clinicalDao.getPatientById(patientId);
    final uuid = _uuid.v4();
    final sigHash = sha256.convert(signaturePngBytes).toString();

    final attachDir = await resolveWritableAppDir('Attachments');
    final relPath = p.join('consents', '$uuid.png');
    final outFile = File(p.join(attachDir.path, relPath));
    outFile.parent.createSync(recursive: true);
    await outFile.writeAsBytes(signaturePngBytes, flush: true);

    final now = DateTime.now();
    await _db.transaction(() async {
      await _clinicalDao.insertConsent(
        ConsentsCompanion.insert(
          uuid: uuid,
          patientId: patientId,
          visitId: Value(visitId),
          planId: Value(planId),
          providerId: Value(providerId),
          templateKey: templateKey,
          titleAr: titleAr,
          bodyText: bodyText,
          signerName: signerName,
          signatureImagePath: relPath,
          signatureSha256: sigHash,
          signedAt: Value(now),
        ),
      );

      await _outboxEnqueuer.enqueueIfLinked(
        entityType: 'clinic.consent_signed',
        entityUuid: uuid,
        payload: {
          'client_uuid': uuid,
          'event_type': 'clinic.consent_signed',
          'occurred_at': now.toUtc().toIso8601String(),
          'data': {
            'consent_uuid': uuid,
            'patient_uuid': patient?.uuid,
            'template_key': templateKey,
            'signer_name': signerName,
            'signature_sha256': sigHash,
            'signed_at': now.toUtc().toIso8601String(),
          },
        },
      );
    });

    return (await _clinicalDao.listConsents(
      patientId,
    )).firstWhere((c) => c.uuid == uuid);
  }
}

class AttachClinicalFileUseCase {
  const AttachClinicalFileUseCase({
    required this._db,
    required this._clinicalDao,
    required this._outboxEnqueuer,
  });

  final AppDatabase _db;
  final ClinicalDao _clinicalDao;
  final OutboxEnqueuer _outboxEnqueuer;

  static const _uuid = Uuid();

  /// Files at or below this size travel inline (`data_base64`) in the outbox
  /// payload; larger files sync by reference (metadata + `relative_path`).
  static const int maxInlineBytes = 5 * 1024 * 1024;

  Future<ClinicalAttachment> call({
    required int patientId,
    int? visitId,
    int? toothNumber,
    required String category,
    required String title,
    required File sourceFile,
    String? mimeType,
  }) async {
    final bytes = await sourceFile.readAsBytes();
    final digest = sha256.convert(bytes).toString();
    final uuid = _uuid.v4();
    final ext = p.extension(sourceFile.path).isEmpty
        ? '.png'
        : p.extension(sourceFile.path);
    final relPath = p.join('patients', '$patientId', '$uuid$ext');
    final attachDir = await resolveWritableAppDir('Attachments');
    final destFile = File(p.join(attachDir.path, relPath));
    destFile.parent.createSync(recursive: true);
    await destFile.writeAsBytes(bytes, flush: true);

    final patient = await _clinicalDao.getPatientById(patientId);
    final effectiveMime = mimeType ?? _mimeTypeForExtension(ext);
    final now = DateTime.now();
    final includeBytes = bytes.length <= maxInlineBytes;

    await _db.transaction(() async {
      await _clinicalDao.insertAttachment(
        ClinicalAttachmentsCompanion.insert(
          uuid: uuid,
          patientId: patientId,
          visitId: Value(visitId),
          toothNumber: Value(toothNumber),
          category: Value(category),
          title: title,
          relativePath: relPath,
          mimeType: Value(effectiveMime),
          sizeBytes: bytes.length,
          sha256: digest,
        ),
      );

      await _outboxEnqueuer.enqueueIfLinked(
        entityType: 'clinic.attachment_created',
        entityUuid: uuid,
        payload: {
          'client_uuid': uuid,
          'event_type': 'clinic.attachment_created',
          'occurred_at': now.toUtc().toIso8601String(),
          'data': {
            'attachment_uuid': uuid,
            'patient_uuid': patient?.uuid,
            'category': category,
            'title': title,
            'mime_type': effectiveMime,
            'size_bytes': bytes.length,
            'sha256': digest,
            'relative_path': relPath,
            'captured_at': now.toUtc().toIso8601String(),
            if (includeBytes) 'data_base64': base64Encode(bytes),
            'bytes_included': includeBytes,
          },
        },
      );
    });

    return (await _clinicalDao.listAttachments(
      patientId,
    )).firstWhere((a) => a.uuid == uuid);
  }

  static String _mimeTypeForExtension(String ext) => switch (ext
      .toLowerCase()) {
    '.png' => 'image/png',
    '.jpg' || '.jpeg' => 'image/jpeg',
    '.gif' => 'image/gif',
    '.webp' => 'image/webp',
    '.bmp' => 'image/bmp',
    '.pdf' => 'application/pdf',
    '.doc' => 'application/msword',
    '.docx' =>
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    '.xls' => 'application/vnd.ms-excel',
    '.txt' => 'text/plain',
    '.csv' => 'text/csv',
    _ => 'application/octet-stream',
  };
}
