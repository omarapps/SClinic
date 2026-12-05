import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/security/audit_logger.dart';
import '../../core/services/answer_machine_reminder_service.dart';
import '../../core/services/outbox_enqueuer.dart';
import '../../core/services/reminder_template_engine.dart';
import '../../core/utils/contact_validators.dart';
import '../../data/local/daos/booking_dao.dart';
import '../../data/local/daos/clinic_setup_dao.dart';
import '../../data/local/daos/clinical_dao.dart';
import '../../data/local/database.dart';
import '../enums/sclinic_enums.dart';
import '../services/appointment_conflict_engine.dart';
import 'transition_appointment_usecase.dart';

class CancelAppointmentUseCase {
  const CancelAppointmentUseCase({
    required this._db,
    required this._bookingDao,
    required this._setupDao,
    required this._clinicalDao,
    required this._templateEngine,
    required this._reminderService,
    required this._outboxEnqueuer,
    required this._auditLogger,
  });

  final AppDatabase _db;
  final BookingDao _bookingDao;
  final ClinicSetupDao _setupDao;
  final ClinicalDao _clinicalDao;
  final ReminderTemplateEngine _templateEngine;
  final AnswerMachineReminderService _reminderService;
  final OutboxEnqueuer _outboxEnqueuer;
  final AuditLogger _auditLogger;

  static const Uuid _uuid = Uuid();

  Future<Appointment> call({
    required int appointmentId,
    required String cancelReason,
    int? actorUserId,
    bool notifyPatient = false,
  }) async {
    final cleanReason = cancelReason.trim();
    if (cleanReason.isEmpty) {
      throw ArgumentError('سبب الإلغاء مطلوب (cancelReason cannot be empty)');
    }

    final appt = await _bookingDao.getAppointmentById(appointmentId);
    if (appt == null) {
      throw StateError('Appointment #$appointmentId not found');
    }

    final from = AppointmentStatus.fromDbValue(appt.status);
    if (!AppointmentConflictEngine.isValidStatusTransition(
      from,
      AppointmentStatus.cancelled,
    )) {
      throw InvalidAppointmentTransitionException(
        'لا يمكن إلغاء موعد بحالة "${from.dbValue}".',
      );
    }

    final patient = await _clinicalDao.getPatientById(appt.patientId);
    final provider = await _setupDao.getProviderById(appt.providerId);
    AppointmentReminder? cancelNotice;

    await _db.transaction(() async {
      await _bookingDao.updateAppointment(
        appt.id,
        AppointmentsCompanion(
          status: Value(AppointmentStatus.cancelled.dbValue),
          cancelReason: Value(cleanReason),
          cancelledByUserId: Value(actorUserId),
          isSynced: const Value(false),
          updatedAt: Value(DateTime.now()),
        ),
      );

      await _bookingDao.cancelPendingRemindersForAppointment(appt.id);

      if (notifyPatient &&
          patient != null &&
          provider != null &&
          patient.phone.trim().isNotEmpty) {
        final channelKind =
            (await _setupDao.getSetting('am_channel_kind')) ?? 'whatsapp';
        final recipient = ContactValidators.normalizeToE164(patient.phone);
        final text = await _templateEngine.render(
          templateCode: 'appointment_cancelled',
          patientName: patient.nameAr,
          doctorName: provider.nameAr,
          dateTime: appt.startAt,
        );
        final remUuid = _uuid.v4();
        await _bookingDao.insertReminder(
          AppointmentRemindersCompanion.insert(
            uuid: remUuid,
            appointmentId: Value(appt.id),
            patientId: patient.id,
            channelKind: Value(channelKind),
            templateCode: 'appointment_cancelled',
            recipient: recipient.isNotEmpty ? recipient : patient.phone,
            messageText: text,
            scheduledAt: DateTime.now(),
            status: const Value('pending'),
          ),
        );
        cancelNotice = await _bookingDao.getReminderByUuid(remUuid);
      }

      await _outboxEnqueuer.enqueueIfLinked(
        entityType: 'clinic.appointment_upsert',
        entityUuid: appt.uuid,
        payload: {
          'client_uuid': appt.uuid,
          'event_type': 'clinic.appointment_upsert',
          'occurred_at': DateTime.now().toUtc().toIso8601String(),
          'data': {
            'appointment_uuid': appt.uuid,
            'patient_uuid': patient?.uuid,
            'status': AppointmentStatus.cancelled.dbValue,
            'cancel_reason': cleanReason,
          },
        },
      );

      if (actorUserId != null) {
        await _auditLogger.log(
          userId: actorUserId,
          action: 'appointment.cancelled',
          entityType: 'appointment',
          entityId: appt.id,
          reason: cleanReason,
        );
      }
    });

    if (cancelNotice != null) {
      await _reminderService.dispatchReminder(cancelNotice!);
    }

    return (await _bookingDao.getAppointmentById(appt.id))!;
  }
}
