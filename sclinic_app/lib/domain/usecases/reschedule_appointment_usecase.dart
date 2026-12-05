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
import '../services/appointment_conflict_engine.dart';

class RescheduleAppointmentInput {
  const RescheduleAppointmentInput({
    required this.appointmentId,
    required this.newStartAt,
    this.newDurationMin,
    this.newProviderId,
    this.newChairId,
    this.actorUserId,
    this.enforceWorkingHours = true,
  });

  final int appointmentId;
  final DateTime newStartAt;
  final int? newDurationMin;
  final int? newProviderId;
  final int? newChairId;
  final int? actorUserId;
  final bool enforceWorkingHours;
}

class RescheduleAppointmentUseCase {
  const RescheduleAppointmentUseCase({
    required this._db,
    required this._bookingDao,
    required this._setupDao,
    required this._clinicalDao,
    required this._conflictEngine,
    required this._templateEngine,
    required this._reminderService,
    required this._outboxEnqueuer,
    required this._auditLogger,
  });

  final AppDatabase _db;
  final BookingDao _bookingDao;
  final ClinicSetupDao _setupDao;
  final ClinicalDao _clinicalDao;
  final AppointmentConflictEngine _conflictEngine;
  final ReminderTemplateEngine _templateEngine;
  final AnswerMachineReminderService _reminderService;
  final OutboxEnqueuer _outboxEnqueuer;
  final AuditLogger _auditLogger;

  static const Uuid _uuid = Uuid();

  Future<Appointment> call(RescheduleAppointmentInput input) async {
    final existing = await _bookingDao.getAppointmentById(input.appointmentId);
    if (existing == null) {
      throw StateError('Appointment #${input.appointmentId} not found');
    }

    final durationMin = input.newDurationMin ?? existing.durationMin;
    final providerId = input.newProviderId ?? existing.providerId;
    final chairId = input.newChairId ?? existing.chairId;
    final newEndAt = input.newStartAt.add(Duration(minutes: durationMin));

    await _conflictEngine.assertNoConflicts(
      patientId: existing.patientId,
      providerId: providerId,
      chairId: chairId,
      startAt: input.newStartAt,
      endAt: newEndAt,
      excludeAppointmentId: existing.id,
      enforceWorkingHours: input.enforceWorkingHours,
    );

    final patient = await _clinicalDao.getPatientById(existing.patientId);
    final provider = await _setupDao.getProviderById(providerId);
    final service = existing.serviceId != null
        ? await _setupDao.getServiceById(existing.serviceId!)
        : null;

    AppointmentReminder? rescheduledReminder;

    await _db.transaction(() async {
      await _bookingDao.updateAppointment(
        existing.id,
        AppointmentsCompanion(
          providerId: Value(providerId),
          chairId: Value(chairId),
          startAt: Value(input.newStartAt),
          endAt: Value(newEndAt),
          durationMin: Value(durationMin),
          isSynced: const Value(false),
          updatedAt: Value(DateTime.now()),
        ),
      );

      await _bookingDao.cancelPendingRemindersForAppointment(existing.id);

      if (patient != null &&
          provider != null &&
          patient.phone.trim().isNotEmpty) {
        final channelKind =
            (await _setupDao.getSetting('am_channel_kind')) ?? 'whatsapp';
        final recipient = ContactValidators.normalizeToE164(patient.phone);
        final now = DateTime.now();

        final text = await _templateEngine.render(
          templateCode: 'appointment_rescheduled',
          patientName: patient.nameAr,
          doctorName: provider.nameAr,
          dateTime: input.newStartAt,
          serviceName: service?.nameAr ?? '',
        );
        final remUuid = _uuid.v4();
        await _bookingDao.insertReminder(
          AppointmentRemindersCompanion.insert(
            uuid: remUuid,
            appointmentId: Value(existing.id),
            patientId: patient.id,
            channelKind: Value(channelKind),
            templateCode: 'appointment_rescheduled',
            recipient: recipient.isNotEmpty ? recipient : patient.phone,
            messageText: text,
            scheduledAt: now,
            status: const Value('pending'),
          ),
        );
        rescheduledReminder = await _bookingDao.getReminderByUuid(remUuid);

        final r24 = input.newStartAt.subtract(const Duration(hours: 24));
        if (r24.isAfter(now)) {
          final t24 = await _templateEngine.render(
            templateCode: 'appointment_reminder_24h',
            patientName: patient.nameAr,
            doctorName: provider.nameAr,
            dateTime: input.newStartAt,
            serviceName: service?.nameAr ?? '',
          );
          await _bookingDao.insertReminder(
            AppointmentRemindersCompanion.insert(
              uuid: _uuid.v4(),
              appointmentId: Value(existing.id),
              patientId: patient.id,
              channelKind: Value(channelKind),
              templateCode: 'appointment_reminder_24h',
              recipient: recipient.isNotEmpty ? recipient : patient.phone,
              messageText: t24,
              scheduledAt: r24,
              status: const Value('pending'),
            ),
          );
        }
      }

      await _outboxEnqueuer.enqueueIfLinked(
        entityType: 'clinic.appointment_upsert',
        entityUuid: existing.uuid,
        payload: {
          'client_uuid': existing.uuid,
          'event_type': 'clinic.appointment_upsert',
          'occurred_at': DateTime.now().toUtc().toIso8601String(),
          'data': {
            'appointment_uuid': existing.uuid,
            'patient_uuid': patient?.uuid,
            'provider_uuid': provider?.uuid,
            'provider_remote_id': provider?.remoteId,
            'start_at': input.newStartAt.toUtc().toIso8601String(),
            'end_at': newEndAt.toUtc().toIso8601String(),
            'duration_min': durationMin,
            'status': existing.status,
          },
        },
      );

      if (input.actorUserId != null) {
        await _auditLogger.log(
          userId: input.actorUserId!,
          action: 'appointment.rescheduled',
          entityType: 'appointment',
          entityId: existing.id,
          details: {
            'old_start': existing.startAt.toIso8601String(),
            'new_start': input.newStartAt.toIso8601String(),
          },
        );
      }
    });

    if (rescheduledReminder != null) {
      await _reminderService.dispatchReminder(rescheduledReminder!);
    }

    return (await _bookingDao.getAppointmentById(existing.id))!;
  }
}
