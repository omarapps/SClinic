import '../../data/local/daos/booking_dao.dart';
import '../../data/local/daos/clinic_setup_dao.dart';
import '../../data/local/daos/clinical_dao.dart';
import '../../domain/enums/sclinic_enums.dart';

enum ConflictKind {
  providerOverlap,
  chairOverlap,
  patientOverlap,
  patientSameDayDuplicate,
  providerOffDuty,
  chairInactive,
  outsideSchedule,
  invalidTimeRange,
}

class BookingConflict {
  const BookingConflict({
    required this.kind,
    required this.messageAr,
    required this.messageEn,
    this.conflictingAppointmentId,
  });

  final ConflictKind kind;
  final String messageAr;
  final String messageEn;
  final int? conflictingAppointmentId;
}

class AppointmentConflictException implements Exception {
  const AppointmentConflictException(this.conflicts);

  final List<BookingConflict> conflicts;

  String get primaryMessageAr =>
      conflicts.isEmpty ? 'تعارض في الموعد' : conflicts.first.messageAr;

  @override
  String toString() =>
      'AppointmentConflictException: ${conflicts.map((c) => c.messageAr).join(' | ')}';
}

/// Validates booking slots against provider, chair, patient, and working-hour
/// schedules (`ADR-SCL-06` / `RFC-SCL-002`).
class AppointmentConflictEngine {
  const AppointmentConflictEngine({
    required this._bookingDao,
    required this._setupDao,
    required this._clinicalDao,
  });

  final BookingDao _bookingDao;
  final ClinicSetupDao _setupDao;
  final ClinicalDao _clinicalDao;

  Future<List<BookingConflict>> check({
    required int patientId,
    required int providerId,
    int? chairId,
    required DateTime startAt,
    required DateTime endAt,
    int? excludeAppointmentId,
    bool enforceWorkingHours = true,
    bool preventSameDayDuplicate = true,
  }) async {
    final conflicts = <BookingConflict>[];

    if (!endAt.isAfter(startAt)) {
      conflicts.add(
        const BookingConflict(
          kind: ConflictKind.invalidTimeRange,
          messageAr: 'وقت نهاية الموعد يجب أن يكون بعد وقت البداية.',
          messageEn: 'End time must be after start time.',
        ),
      );
      return conflicts;
    }

    // 1. Check chair active status if selected
    if (chairId != null) {
      final chair = await _setupDao.getChairById(chairId);
      if (chair == null || !chair.isActive || chair.deletedAt != null) {
        conflicts.add(
          const BookingConflict(
            kind: ConflictKind.chairInactive,
            messageAr: 'الكرسي المختار غير متاح أو غير نشط حالياً.',
            messageEn: 'Selected chair is inactive or unavailable.',
          ),
        );
      }
    }

    // 2. Check provider schedule & exceptions on that calendar day
    if (enforceWorkingHours) {
      final scheduleConflict = await _checkScheduleHours(
        providerId: providerId,
        startAt: startAt,
        endAt: endAt,
      );
      if (scheduleConflict != null) {
        conflicts.add(scheduleConflict);
      }
    }

    // 3. Check overlapping active appointments (provider, chair, patient)
    final overlapping = await _bookingDao.findOverlappingActive(
      startAt: startAt,
      endAt: endAt,
      excludeAppointmentId: excludeAppointmentId,
    );

    for (final existing in overlapping) {
      final timeLabel =
          '${_hhmm(existing.startAt)} - ${_hhmm(existing.endAt)}';
      if (existing.providerId == providerId) {
        final doc = await _setupDao.getProviderById(providerId);
        conflicts.add(
          BookingConflict(
            kind: ConflictKind.providerOverlap,
            conflictingAppointmentId: existing.id,
            messageAr:
                'الطبيب "${doc?.nameAr ?? '#$providerId'}" لديه موعد متداخل ($timeLabel).',
            messageEn: 'Provider has an overlapping appointment ($timeLabel).',
          ),
        );
      }
      if (chairId != null && existing.chairId == chairId) {
        final chair = await _setupDao.getChairById(chairId);
        conflicts.add(
          BookingConflict(
            kind: ConflictKind.chairOverlap,
            conflictingAppointmentId: existing.id,
            messageAr:
                'الكرسي "${chair?.nameAr ?? '#$chairId'}" محجوز في نفس الوقت ($timeLabel).',
            messageEn: 'Chair has an overlapping appointment ($timeLabel).',
          ),
        );
      }
      if (existing.patientId == patientId) {
        final pat = await _clinicalDao.getPatientById(patientId);
        conflicts.add(
          BookingConflict(
            kind: ConflictKind.patientOverlap,
            conflictingAppointmentId: existing.id,
            messageAr:
                'المريض "${pat?.nameAr ?? '#$patientId'}" لديه موعد آخر متداخل ($timeLabel).',
            messageEn: 'Patient has an overlapping appointment ($timeLabel).',
          ),
        );
      }
    }

    // 4. Prevent duplicate active booking for the same patient on the same calendar day
    if (preventSameDayDuplicate &&
        !conflicts.any((c) => c.kind == ConflictKind.patientOverlap)) {
      final dayStart = DateTime(startAt.year, startAt.month, startAt.day);
      final dayEnd = dayStart.add(const Duration(days: 1));
      final sameDay = await _bookingDao.listAppointmentsBetween(
        from: dayStart,
        to: dayEnd,
        patientId: patientId,
        includeCancelled: false,
      );
      for (final existing in sameDay) {
        if (existing.id == excludeAppointmentId) continue;
        final pat = await _clinicalDao.getPatientById(patientId);
        final timeLabel = '${_hhmm(existing.startAt)} - ${_hhmm(existing.endAt)}';
        conflicts.add(
          BookingConflict(
            kind: ConflictKind.patientSameDayDuplicate,
            conflictingAppointmentId: existing.id,
            messageAr:
                'المريض "${pat?.nameAr ?? '#$patientId'}" لديه حجز مسجل بالفعل في نفس اليوم ($timeLabel). لا يمكن تكرار الحجز لنفس المريض في نفس اليوم.',
            messageEn:
                'Patient already has an appointment on this day ($timeLabel).',
          ),
        );
        break;
      }
    }

    return conflicts;
  }

  Future<void> assertNoConflicts({
    required int patientId,
    required int providerId,
    int? chairId,
    required DateTime startAt,
    required DateTime endAt,
    int? excludeAppointmentId,
    bool enforceWorkingHours = true,
    bool preventSameDayDuplicate = true,
  }) async {
    final list = await check(
      patientId: patientId,
      providerId: providerId,
      chairId: chairId,
      startAt: startAt,
      endAt: endAt,
      excludeAppointmentId: excludeAppointmentId,
      enforceWorkingHours: enforceWorkingHours,
      preventSameDayDuplicate: preventSameDayDuplicate,
    );
    if (list.isNotEmpty) {
      throw AppointmentConflictException(list);
    }
  }

  Future<BookingConflict?> _checkScheduleHours({
    required int providerId,
    required DateTime startAt,
    required DateTime endAt,
  }) async {
    if (startAt.year != endAt.year ||
        startAt.month != endAt.month ||
        startAt.day != endAt.day) {
      return const BookingConflict(
        kind: ConflictKind.outsideSchedule,
        messageAr: 'يجب أن يبدأ الموعد وينتهي في نفس اليوم.',
        messageEn: 'Appointment must start and end on the same calendar day.',
      );
    }

    final exceptions =
        await _setupDao.getExceptionsForDate(startAt, providerId: providerId);
    final startMin = startAt.hour * 60 + startAt.minute;
    final endMin = endAt.hour * 60 + endAt.minute;

    // Provider-specific exception overrides clinic-wide exception if both exist
    final providerExcs =
        exceptions.where((e) => e.providerId == providerId).toList();
    final effectiveExcs = providerExcs.isNotEmpty ? providerExcs : exceptions;

    if (effectiveExcs.isNotEmpty) {
      final closed = effectiveExcs.any((e) => e.isClosed);
      if (closed) {
        final reason = effectiveExcs.first.reason;
        return BookingConflict(
          kind: ConflictKind.providerOffDuty,
          messageAr:
              'الطبيب أو العيادة في إجازة في هذا التاريخ${reason != null && reason.isNotEmpty ? ' ($reason)' : ''}.',
          messageEn: 'Provider or clinic is off-duty on this date.',
        );
      }
      final fitsException = effectiveExcs.any(
        (e) =>
            !e.isClosed &&
            e.startTimeMinutes != null &&
            e.endTimeMinutes != null &&
            startMin >= e.startTimeMinutes! &&
            endMin <= e.endTimeMinutes!,
      );
      if (!fitsException) {
        return const BookingConflict(
          kind: ConflictKind.outsideSchedule,
          messageAr: 'الوقت المختار خارج ساعات الاستثناء المتاحة في هذا اليوم.',
          messageEn: 'Selected time is outside exception working hours.',
        );
      }
      return null;
    }

    final schedules = await _setupDao.getSchedulesForProvider(
      providerId,
      dayOfWeek: startAt.weekday,
    );
    if (schedules.isEmpty) {
      return const BookingConflict(
        kind: ConflictKind.providerOffDuty,
        messageAr: 'لا يوجد جدول عمل للطبيب في هذا اليوم.',
        messageEn: 'Provider does not work on this weekday.',
      );
    }

    final fitsWeekly = schedules.any(
      (s) => startMin >= s.startTimeMinutes && endMin <= s.endTimeMinutes,
    );
    if (!fitsWeekly) {
      return const BookingConflict(
        kind: ConflictKind.outsideSchedule,
        messageAr: 'الوقت المختار خارج ساعات دوام الطبيب.',
        messageEn: 'Selected time is outside provider working hours.',
      );
    }
    return null;
  }

  static bool isValidStatusTransition(
    AppointmentStatus from,
    AppointmentStatus to,
  ) {
    if (from == to) return true;
    return switch (from) {
      AppointmentStatus.scheduled => {
          AppointmentStatus.confirmed,
          AppointmentStatus.checkedIn,
          AppointmentStatus.cancelled,
          AppointmentStatus.noShow,
        }.contains(to),
      AppointmentStatus.confirmed => {
          AppointmentStatus.checkedIn,
          AppointmentStatus.cancelled,
          AppointmentStatus.noShow,
        }.contains(to),
      AppointmentStatus.checkedIn => {
          AppointmentStatus.inProgress,
          AppointmentStatus.cancelled,
          AppointmentStatus.noShow,
        }.contains(to),
      AppointmentStatus.inProgress => {
          AppointmentStatus.completed,
          AppointmentStatus.cancelled,
        }.contains(to),
      AppointmentStatus.completed ||
      AppointmentStatus.cancelled ||
      AppointmentStatus.noShow =>
        false,
    };
  }

  static String _hhmm(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
}
