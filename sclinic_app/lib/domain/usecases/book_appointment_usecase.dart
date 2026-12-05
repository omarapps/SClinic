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

class BookAppointmentInput {
  const BookAppointmentInput({
    required this.patientId,
    required this.providerId,
    this.chairId,
    this.serviceId,
    required this.startAt,
    required this.durationMin,
    this.visitType = VisitType.firstVisit,
    this.priority = AppointmentPriority.normal,
    this.source = PatientSource.phone,
    this.followUpOfId,
    this.notes,
    this.actorUserId,
    this.enforceWorkingHours = true,
    this.scheduleReminders = true,
    this.recallIdToMarkBooked,
  });

  final int patientId;
  final int providerId;
  final int? chairId;
  final int? serviceId;
  final DateTime startAt;
  final int durationMin;
  final VisitType visitType;
  final AppointmentPriority priority;
  final PatientSource source;
  final int? followUpOfId;
  final String? notes;
  final int? actorUserId;
  final bool enforceWorkingHours;
  final bool scheduleReminders;
  final int? recallIdToMarkBooked;
}

class BookAppointmentResult {
  const BookAppointmentResult({
    required this.appointment,
    required this.reminderIds,
  });

  final Appointment appointment;
  final List<int> reminderIds;
}

/// Books an appointment after running [AppointmentConflictEngine], schedules
/// AnswerMachine confirmation + 24h + 2h reminders, and atomically enqueues
/// `clinic.appointment_upsert` into `SyncQueue` (`ADR-SCL-05`, `ADR-SCL-12`).
class BookAppointmentUseCase {
  const BookAppointmentUseCase({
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

  Future<BookAppointmentResult> call(BookAppointmentInput input) async {
    final endAt = input.startAt.add(Duration(minutes: input.durationMin));
    await _conflictEngine.assertNoConflicts(
      patientId: input.patientId,
      providerId: input.providerId,
      chairId: input.chairId,
      startAt: input.startAt,
      endAt: endAt,
      enforceWorkingHours: input.enforceWorkingHours,
    );

    final patient = await _clinicalDao.getPatientById(input.patientId);
    if (patient == null) {
      throw StateError('Patient #${input.patientId} not found');
    }
    final provider = await _setupDao.getProviderById(input.providerId);
    if (provider == null) {
      throw StateError('Provider #${input.providerId} not found');
    }
    final service = input.serviceId != null
        ? await _setupDao.getServiceById(input.serviceId!)
        : null;
    final chair = input.chairId != null
        ? await _setupDao.getChairById(input.chairId!)
        : null;

    final apptUuid = _uuid.v4();
    final reminderIds = <int>[];
    AppointmentReminder? immediateConfirmation;

    final apptId = await _db.transaction(() async {
      final id = await _bookingDao.insertAppointment(
        AppointmentsCompanion.insert(
          uuid: apptUuid,
          patientId: input.patientId,
          providerId: input.providerId,
          chairId: Value(input.chairId),
          serviceId: Value(input.serviceId),
          startAt: input.startAt,
          endAt: endAt,
          durationMin: input.durationMin,
          visitType: Value(input.visitType.dbValue),
          status: Value(AppointmentStatus.scheduled.dbValue),
          priority: Value(input.priority.dbValue),
          source: Value(input.source.dbValue),
          followUpOfId: Value(input.followUpOfId),
          notes: Value(input.notes),
          createdByUserId: Value(input.actorUserId),
        ),
      );

      if (input.recallIdToMarkBooked != null) {
        await _bookingDao.updateRecall(
          input.recallIdToMarkBooked!,
          RecallsCompanion(
            status: Value(RecallStatus.booked.dbValue),
            bookedAppointmentId: Value(id),
            updatedAt: Value(DateTime.now()),
          ),
        );
      }

      if (input.scheduleReminders && patient.phone.trim().isNotEmpty) {
        final channelKind =
            (await _setupDao.getSetting('am_channel_kind')) ?? 'whatsapp';
        final recipient = ContactValidators.normalizeToE164(patient.phone);
        final now = DateTime.now();

        // 1. Immediate booking confirmation
        final confirmText = await _templateEngine.render(
          templateCode: 'appointment_confirmation',
          patientName: patient.nameAr,
          doctorName: provider.nameAr,
          dateTime: input.startAt,
          serviceName: service?.nameAr ?? '',
        );
        final confirmUuid = _uuid.v4();
        final confirmId = await _bookingDao.insertReminder(
          AppointmentRemindersCompanion.insert(
            uuid: confirmUuid,
            appointmentId: Value(id),
            patientId: patient.id,
            channelKind: Value(channelKind),
            templateCode: 'appointment_confirmation',
            recipient: recipient.isNotEmpty ? recipient : patient.phone,
            messageText: confirmText,
            scheduledAt: now,
            status: const Value('pending'),
          ),
        );
        reminderIds.add(confirmId);
        immediateConfirmation =
            await _bookingDao.getReminderByUuid(confirmUuid);

        // 2. 24-hour reminder if appointment > 24h away
        final r24Time = input.startAt.subtract(const Duration(hours: 24));
        if (r24Time.isAfter(now)) {
          final text24 = await _templateEngine.render(
            templateCode: 'appointment_reminder_24h',
            patientName: patient.nameAr,
            doctorName: provider.nameAr,
            dateTime: input.startAt,
            serviceName: service?.nameAr ?? '',
          );
          reminderIds.add(
            await _bookingDao.insertReminder(
              AppointmentRemindersCompanion.insert(
                uuid: _uuid.v4(),
                appointmentId: Value(id),
                patientId: patient.id,
                channelKind: Value(channelKind),
                templateCode: 'appointment_reminder_24h',
                recipient: recipient.isNotEmpty ? recipient : patient.phone,
                messageText: text24,
                scheduledAt: r24Time,
                status: const Value('pending'),
              ),
            ),
          );
        }

        // 3. 2-hour reminder if appointment > 2h away
        final r2Time = input.startAt.subtract(const Duration(hours: 2));
        if (r2Time.isAfter(now)) {
          final text2 = await _templateEngine.render(
            templateCode: 'appointment_reminder_2h',
            patientName: patient.nameAr,
            doctorName: provider.nameAr,
            dateTime: input.startAt,
            serviceName: service?.nameAr ?? '',
          );
          reminderIds.add(
            await _bookingDao.insertReminder(
              AppointmentRemindersCompanion.insert(
                uuid: _uuid.v4(),
                appointmentId: Value(id),
                patientId: patient.id,
                channelKind: Value(channelKind),
                templateCode: 'appointment_reminder_2h',
                recipient: recipient.isNotEmpty ? recipient : patient.phone,
                messageText: text2,
                scheduledAt: r2Time,
                status: const Value('pending'),
              ),
            ),
          );
        }
      }

      await _outboxEnqueuer.enqueueIfLinked(
        entityType: 'clinic.appointment_upsert',
        entityUuid: apptUuid,
        payload: {
          'client_uuid': apptUuid,
          'event_type': 'clinic.appointment_upsert',
          'occurred_at': DateTime.now().toUtc().toIso8601String(),
          'data': {
            'appointment_uuid': apptUuid,
            'patient_uuid': patient.uuid,
            'provider_remote_id': provider.remoteId,
            'provider_uuid': provider.uuid,
            'service_remote_id': service?.remoteId,
            'chair_remote_id': chair?.remoteId,
            'start_at': input.startAt.toUtc().toIso8601String(),
            'end_at': endAt.toUtc().toIso8601String(),
            'duration_min': input.durationMin,
            'visit_type': input.visitType.dbValue,
            'status': AppointmentStatus.scheduled.dbValue,
            'priority': input.priority.dbValue,
            'source': input.source.dbValue,
            'notes': input.notes,
          },
        },
      );

      if (input.actorUserId != null) {
        await _auditLogger.log(
          userId: input.actorUserId!,
          action: 'appointment.booked',
          entityType: 'appointment',
          entityId: id,
          details: {
            'patient_id': input.patientId,
            'provider_id': input.providerId,
            'chair_id': input.chairId,
            'start_at': input.startAt.toIso8601String(),
          },
        );
      }
      return id;
    });

    if (immediateConfirmation != null) {
      await _reminderService.dispatchReminder(immediateConfirmation!);
    }

    final saved = await _bookingDao.getAppointmentById(apptId);
    return BookAppointmentResult(
      appointment: saved!,
      reminderIds: reminderIds,
    );
  }
}
