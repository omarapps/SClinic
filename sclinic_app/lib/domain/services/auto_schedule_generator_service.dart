import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../data/local/daos/clinic_setup_dao.dart';
import '../../data/local/database.dart';
import '../enums/sclinic_enums.dart';
import '../usecases/book_appointment_usecase.dart';
import 'appointment_conflict_engine.dart';
import 'slot_generator_service.dart';

enum RecurrencePattern { daily, weekly, biweekly, monthly, customDays }

enum GeneratedSlotStatus { exact, shifted, unavailable }

class AutoSeriesRequest {
  const AutoSeriesRequest({
    required this.patientId,
    required this.providerId,
    this.chairId,
    this.serviceId,
    required this.startDate,
    required this.preferredMinutesOfDay,
    this.durationMin = 30,
    required this.sessionCount,
    this.recurrence = RecurrencePattern.weekly,
    this.customIntervalDays = 7,
    this.bufferMin = 0,
    this.autoShiftOnConflict = true,
    this.searchWindowDays = 7,
    this.visitType = VisitType.followUp,
    this.priority = AppointmentPriority.normal,
    this.notes,
    this.actorUserId,
    this.scheduleReminders = true,
  });

  final int patientId;
  final int providerId;
  final int? chairId;
  final int? serviceId;
  final DateTime startDate;
  final int preferredMinutesOfDay;
  final int durationMin;
  final int sessionCount;
  final RecurrencePattern recurrence;
  final int customIntervalDays;
  final int bufferMin;
  final bool autoShiftOnConflict;
  final int searchWindowDays;
  final VisitType visitType;
  final AppointmentPriority priority;
  final String? notes;
  final int? actorUserId;
  final bool scheduleReminders;
}

class GeneratedSlotPreview {
  const GeneratedSlotPreview({
    required this.sessionIndex,
    required this.requestedDate,
    this.scheduledStartAt,
    this.scheduledEndAt,
    this.chairId,
    required this.status,
    required this.noteAr,
    this.selected = true,
  });

  final int sessionIndex;
  final DateTime requestedDate;
  final DateTime? scheduledStartAt;
  final DateTime? scheduledEndAt;
  final int? chairId;
  final GeneratedSlotStatus status;
  final String noteAr;
  final bool selected;

  bool get isAvailable =>
      scheduledStartAt != null && status != GeneratedSlotStatus.unavailable;

  GeneratedSlotPreview copyWith({bool? selected}) {
    return GeneratedSlotPreview(
      sessionIndex: sessionIndex,
      requestedDate: requestedDate,
      scheduledStartAt: scheduledStartAt,
      scheduledEndAt: scheduledEndAt,
      chairId: chairId,
      status: status,
      noteAr: noteAr,
      selected: selected ?? this.selected,
    );
  }
}

class AutoSeriesCommitResult {
  const AutoSeriesCommitResult({
    required this.bookedCount,
    required this.skippedCount,
    required this.bookedAppointments,
    this.errors = const [],
  });

  final int bookedCount;
  final int skippedCount;
  final List<Appointment> bookedAppointments;
  final List<String> errors;
}

class ShiftTemplateRequest {
  const ShiftTemplateRequest({
    required this.providerId,
    this.chairId,
    required this.daysOfWeek,
    required this.startTimeMinutes,
    required this.endTimeMinutes,
    this.breakStartMinutes,
    this.breakEndMinutes,
    this.replaceExisting = true,
  });

  final int providerId;
  final int? chairId;
  final List<int> daysOfWeek;
  final int startTimeMinutes;
  final int endTimeMinutes;
  final int? breakStartMinutes;
  final int? breakEndMinutes;
  final bool replaceExisting;
}

class ShiftTemplateResult {
  const ShiftTemplateResult({
    required this.createdWindows,
    required this.estimatedWeeklySlots,
  });

  final int createdWindows;
  final int estimatedWeeklySlots;
}

/// Generates conflict-free recurring appointment series and weekly doctor
/// shift templates from `SlotGeneratorService` and `ClinicSetupDao`.
class AutoScheduleGeneratorService {
  const AutoScheduleGeneratorService({
    required this._slotGenerator,
    required this._bookAppointment,
    required this._setupDao,
  });

  final SlotGeneratorService _slotGenerator;
  final BookAppointmentUseCase _bookAppointment;
  final ClinicSetupDao _setupDao;

  static const Uuid _uuid = Uuid();

  Future<List<GeneratedSlotPreview>> previewRecurringSeries(
    AutoSeriesRequest req,
  ) async {
    if (req.sessionCount < 1) {
      throw ArgumentError('sessionCount must be >= 1');
    }
    if (req.durationMin <= 0) {
      throw ArgumentError('durationMin must be positive');
    }

    final baseDay =
        DateTime(req.startDate.year, req.startDate.month, req.startDate.day);
    final plannedSlots = <({DateTime startAt, DateTime endAt})>[];
    final previews = <GeneratedSlotPreview>[];

    for (var i = 0; i < req.sessionCount; i++) {
      final targetDate = _computeTargetDate(baseDay, i, req);
      final sameDaySlots = await _openSlotsForDay(
        date: targetDate,
        req: req,
        plannedSlots: plannedSlots,
      );

      final bestSameDay =
          _pickClosestSlot(sameDaySlots, req.preferredMinutesOfDay);

      if (bestSameDay != null) {
        final slotMinutes =
            bestSameDay.startAt.hour * 60 + bestSameDay.startAt.minute;
        final isExact =
            (slotMinutes - req.preferredMinutesOfDay).abs() <= 60;
        plannedSlots.add((
          startAt: bestSameDay.startAt,
          endAt: bestSameDay.endAt,
        ));
        previews.add(
          GeneratedSlotPreview(
            sessionIndex: i + 1,
            requestedDate: targetDate,
            scheduledStartAt: bestSameDay.startAt,
            scheduledEndAt: bestSameDay.endAt,
            chairId: bestSameDay.chairId ?? req.chairId,
            status: isExact
                ? GeneratedSlotStatus.exact
                : GeneratedSlotStatus.shifted,
            noteAr: isExact
                ? 'موعد مطابق تماماً'
                : 'تم التعديل لنفس اليوم لتفادي التعارض',
            selected: true,
          ),
        );
        continue;
      }

      AvailableSlot? shiftedSlot;
      if (req.autoShiftOnConflict) {
        for (var offset = 1; offset <= req.searchWindowDays; offset++) {
          final candidateDay = targetDate.add(Duration(days: offset));
          final candidateSlots = await _openSlotsForDay(
            date: candidateDay,
            req: req,
            plannedSlots: plannedSlots,
          );
          final picked =
              _pickClosestSlot(candidateSlots, req.preferredMinutesOfDay);
          if (picked != null) {
            shiftedSlot = picked;
            break;
          }
        }
      }

      if (shiftedSlot != null) {
        plannedSlots.add((
          startAt: shiftedSlot.startAt,
          endAt: shiftedSlot.endAt,
        ));
        previews.add(
          GeneratedSlotPreview(
            sessionIndex: i + 1,
            requestedDate: targetDate,
            scheduledStartAt: shiftedSlot.startAt,
            scheduledEndAt: shiftedSlot.endAt,
            chairId: shiftedSlot.chairId ?? req.chairId,
            status: GeneratedSlotStatus.shifted,
            noteAr: 'تم الترحيل تلقائياً لأقرب يوم متاح',
            selected: true,
          ),
        );
      } else {
        previews.add(
          GeneratedSlotPreview(
            sessionIndex: i + 1,
            requestedDate: targetDate,
            status: GeneratedSlotStatus.unavailable,
            noteAr: 'لا يوجد موعد متاح ضمن النطاق',
            selected: false,
          ),
        );
      }
    }

    return previews;
  }

  Future<AutoSeriesCommitResult> commitRecurringSeries(
    AutoSeriesRequest req,
    List<GeneratedSlotPreview> approvedSlots,
  ) async {
    final booked = <Appointment>[];
    final errors = <String>[];
    var skipped = 0;
    int? firstBookedId;

    final totalCount = approvedSlots.length;
    for (final slot in approvedSlots) {
      if (!slot.selected || slot.scheduledStartAt == null) {
        skipped++;
        continue;
      }

      final sessionLabel = 'جلسة ${slot.sessionIndex}/$totalCount';
      final baseNote = req.notes?.trim() ?? '';
      final fullNotes =
          baseNote.isEmpty ? sessionLabel : '$sessionLabel — $baseNote';

      try {
        final result = await _bookAppointment(
          BookAppointmentInput(
            patientId: req.patientId,
            providerId: req.providerId,
            chairId: slot.chairId ?? req.chairId,
            serviceId: req.serviceId,
            startAt: slot.scheduledStartAt!,
            durationMin: req.durationMin,
            visitType: slot.sessionIndex == 1 ? req.visitType : VisitType.followUp,
            priority: req.priority,
            followUpOfId: firstBookedId,
            notes: fullNotes,
            actorUserId: req.actorUserId,
            scheduleReminders: req.scheduleReminders,
          ),
        );
        firstBookedId ??= result.appointment.id;
        booked.add(result.appointment);
      } on AppointmentConflictException catch (e) {
        skipped++;
        errors.add('جلسة ${slot.sessionIndex}: ${e.primaryMessageAr}');
      } catch (e) {
        skipped++;
        errors.add('جلسة ${slot.sessionIndex}: $e');
      }
    }

    return AutoSeriesCommitResult(
      bookedCount: booked.length,
      skippedCount: skipped,
      bookedAppointments: booked,
      errors: errors,
    );
  }

  Future<ShiftTemplateResult> applyWeeklyShiftTemplate(
    ShiftTemplateRequest req, {
    int previewSlotDurationMin = 30,
  }) async {
    if (req.endTimeMinutes <= req.startTimeMinutes) {
      throw ArgumentError('Shift endTimeMinutes must be after startTimeMinutes');
    }
    if (previewSlotDurationMin <= 0) {
      throw ArgumentError('previewSlotDurationMin must be positive');
    }

    final hasBreak = req.breakStartMinutes != null &&
        req.breakEndMinutes != null &&
        req.breakEndMinutes! > req.breakStartMinutes! &&
        req.breakStartMinutes! > req.startTimeMinutes &&
        req.breakEndMinutes! < req.endTimeMinutes;

    final windows = <({int startMin, int endMin})>[
      if (hasBreak) ...[
        (startMin: req.startTimeMinutes, endMin: req.breakStartMinutes!),
        (startMin: req.breakEndMinutes!, endMin: req.endTimeMinutes),
      ] else
        (startMin: req.startTimeMinutes, endMin: req.endTimeMinutes),
    ];

    var createdWindows = 0;
    var estimatedWeeklySlots = 0;

    for (final day in req.daysOfWeek.toSet()) {
      if (req.replaceExisting) {
        final existing = await _setupDao.getSchedulesForProvider(
          req.providerId,
          dayOfWeek: day,
        );
        for (final row in existing) {
          await _setupDao.deleteSchedule(row.id);
        }
      }

      for (final win in windows) {
        await _setupDao.insertSchedule(
          ProviderSchedulesCompanion.insert(
            uuid: _uuid.v4(),
            providerId: req.providerId,
            chairId: Value(req.chairId),
            dayOfWeek: day,
            startTimeMinutes: win.startMin,
            endTimeMinutes: win.endMin,
          ),
        );
        createdWindows++;
        estimatedWeeklySlots +=
            (win.endMin - win.startMin) ~/ previewSlotDurationMin;
      }
    }

    return ShiftTemplateResult(
      createdWindows: createdWindows,
      estimatedWeeklySlots: estimatedWeeklySlots,
    );
  }

  Future<List<AvailableSlot>> _openSlotsForDay({
    required DateTime date,
    required AutoSeriesRequest req,
    required List<({DateTime startAt, DateTime endAt})> plannedSlots,
  }) async {
    // Enforce single active booking per patient per calendar day
    final hasPlannedSameDay = plannedSlots.any(
      (p) =>
          p.startAt.year == date.year &&
          p.startAt.month == date.month &&
          p.startAt.day == date.day,
    );
    if (hasPlannedSameDay) return const [];

    final existingSameDay = await _slotGenerator.findPatientActiveBookingOnDay(
      patientId: req.patientId,
      date: date,
    );
    if (existingSameDay != null) return const [];

    final slots = await _slotGenerator.generateForDay(
      date: date,
      providerId: req.providerId,
      chairId: req.chairId,
      durationMin: req.durationMin,
      granularityMin: 15,
      bufferMin: req.bufferMin,
    );

    if (plannedSlots.isEmpty) return slots;

    return slots.where((slot) {
      final checkStart =
          slot.startAt.subtract(Duration(minutes: req.bufferMin));
      final checkEnd = slot.endAt.add(Duration(minutes: req.bufferMin));
      final collidesWithPlanned = plannedSlots.any(
        (p) => p.startAt.isBefore(checkEnd) && p.endAt.isAfter(checkStart),
      );
      return !collidesWithPlanned;
    }).toList();
  }

  AvailableSlot? _pickClosestSlot(
    List<AvailableSlot> slots,
    int preferredMinutes,
  ) {
    if (slots.isEmpty) return null;
    AvailableSlot best = slots.first;
    var bestDiff =
        ((best.startAt.hour * 60 + best.startAt.minute) - preferredMinutes)
            .abs();
    for (final s in slots.skip(1)) {
      final mins = s.startAt.hour * 60 + s.startAt.minute;
      final diff = (mins - preferredMinutes).abs();
      if (diff < bestDiff) {
        best = s;
        bestDiff = diff;
      }
    }
    return best;
  }

  DateTime _computeTargetDate(
    DateTime baseDay,
    int index,
    AutoSeriesRequest req,
  ) {
    if (index == 0) return baseDay;
    switch (req.recurrence) {
      case RecurrencePattern.daily:
        return baseDay.add(Duration(days: index));
      case RecurrencePattern.weekly:
        return baseDay.add(Duration(days: 7 * index));
      case RecurrencePattern.biweekly:
        return baseDay.add(Duration(days: 14 * index));
      case RecurrencePattern.customDays:
        final step = math.max(1, req.customIntervalDays);
        return baseDay.add(Duration(days: step * index));
      case RecurrencePattern.monthly:
        final totalMonths = (baseDay.month - 1) + index;
        final year = baseDay.year + (totalMonths ~/ 12);
        final month = (totalMonths % 12) + 1;
        final lastDayOfMonth = DateTime(year, month + 1, 0).day;
        final day = math.min(baseDay.day, lastDayOfMonth);
        return DateTime(year, month, day);
    }
  }
}
