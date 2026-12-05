import '../../data/local/daos/booking_dao.dart';
import '../../data/local/daos/clinic_setup_dao.dart';
import '../../data/local/database.dart';

class AvailableSlot {
  const AvailableSlot({
    required this.providerId,
    required this.chairId,
    required this.startAt,
    required this.endAt,
  });

  final int providerId;
  final int? chairId;
  final DateTime startAt;
  final DateTime endAt;
}

/// Computes open bookable intervals from `ProviderSchedules`, `ScheduleExceptions`,
/// chair availability, service duration, granularity, and active `Appointments`.
class SlotGeneratorService {
  const SlotGeneratorService({
    required this._setupDao,
    required this._bookingDao,
  });

  final ClinicSetupDao _setupDao;
  final BookingDao _bookingDao;

  Future<List<AvailableSlot>> generateForDay({
    required DateTime date,
    required int providerId,
    int? chairId,
    int durationMin = 30,
    int granularityMin = 15,
    int bufferMin = 0,
  }) async {
    if (durationMin <= 0 || granularityMin <= 0) {
      throw ArgumentError('durationMin and granularityMin must be positive');
    }

    final dayStart = DateTime(date.year, date.month, date.day);
    final dayEnd = dayStart.add(const Duration(days: 1));

    // Resolve effective working windows for this provider on `date`
    final windows = await getWorkingWindowsForDay(
      date: dayStart,
      providerId: providerId,
      preferredChairId: chairId,
    );
    if (windows.isEmpty) return const [];

    // If chairId specified, verify chair is active
    if (chairId != null) {
      final chair = await _setupDao.getChairById(chairId);
      if (chair == null || !chair.isActive || chair.deletedAt != null) {
        return const [];
      }
    }

    final activeAppointments = await _bookingDao.listAppointmentsBetween(
      from: dayStart,
      to: dayEnd,
      includeCancelled: false,
    );

    final slots = <AvailableSlot>[];
    for (final win in windows) {
      final effectiveChairId = chairId ?? win.chairId;
      for (var startMin = win.startMin;
          startMin + durationMin <= win.endMin;
          startMin += granularityMin) {
        final slotStart = dayStart.add(Duration(minutes: startMin));
        final slotEnd = slotStart.add(Duration(minutes: durationMin));
        final checkStart = slotStart.subtract(Duration(minutes: bufferMin));
        final checkEnd = slotEnd.add(Duration(minutes: bufferMin));

        final blocked = activeAppointments.any((a) {
          final overlaps =
              a.startAt.isBefore(checkEnd) && a.endAt.isAfter(checkStart);
          if (!overlaps) return false;
          if (a.providerId == providerId) return true;
          if (effectiveChairId != null && a.chairId == effectiveChairId) {
            return true;
          }
          return false;
        });

        if (!blocked) {
          slots.add(
            AvailableSlot(
              providerId: providerId,
              chairId: effectiveChairId,
              startAt: slotStart,
              endAt: slotEnd,
            ),
          );
        }
      }
    }
    return slots;
  }

  /// Finds the earliest open slot starting from [fromDateTime] within [searchDays].
  Future<AvailableSlot?> findEarliestSlot({
    required DateTime fromDateTime,
    required int providerId,
    int? chairId,
    int durationMin = 30,
    int granularityMin = 15,
    int bufferMin = 0,
    int searchDays = 14,
  }) async {
    for (var i = 0; i < searchDays; i++) {
      final day = DateTime(
        fromDateTime.year,
        fromDateTime.month,
        fromDateTime.day,
      ).add(Duration(days: i));
      final slots = await generateForDay(
        date: day,
        providerId: providerId,
        chairId: chairId,
        durationMin: durationMin,
        granularityMin: granularityMin,
        bufferMin: bufferMin,
      );
      for (final slot in slots) {
        if (!slot.startAt.isBefore(fromDateTime)) {
          return slot;
        }
      }
    }
    return null;
  }

  /// Returns the patient's active appointment on [date], if any
  /// (`cancelled` and `no_show` do not block re-booking).
  Future<Appointment?> findPatientActiveBookingOnDay({
    required int patientId,
    required DateTime date,
  }) async {
    final dayStart = DateTime(date.year, date.month, date.day);
    final dayEnd = dayStart.add(const Duration(days: 1));
    final rows = await _bookingDao.listAppointmentsBetween(
      from: dayStart,
      to: dayEnd,
      patientId: patientId,
      includeCancelled: false,
    );
    return rows.firstOrNull;
  }

  /// Resolves the effective working windows for [providerId] on [date],
  /// accounting for `ScheduleExceptions` and weekly `ProviderSchedules`.
  Future<List<WorkingWindow>> getWorkingWindowsForDay({
    required DateTime date,
    required int providerId,
    int? preferredChairId,
  }) async {
    final dayStart = DateTime(date.year, date.month, date.day);
    final exceptions =
        await _setupDao.getExceptionsForDate(dayStart, providerId: providerId);
    final providerExcs =
        exceptions.where((e) => e.providerId == providerId).toList();
    final effectiveExcs = providerExcs.isNotEmpty ? providerExcs : exceptions;

    if (effectiveExcs.isNotEmpty) {
      if (effectiveExcs.any((e) => e.isClosed)) {
        return const [];
      }
      return effectiveExcs
          .where(
            (e) =>
                !e.isClosed &&
                e.startTimeMinutes != null &&
                e.endTimeMinutes != null,
          )
          .map(
            (e) => WorkingWindow(
              startMin: e.startTimeMinutes!,
              endMin: e.endTimeMinutes!,
              chairId: preferredChairId,
            ),
          )
          .toList();
    }

    final schedules = await _setupDao.getSchedulesForProvider(
      providerId,
      dayOfWeek: dayStart.weekday,
    );
    return schedules
        .map(
          (s) => WorkingWindow(
            startMin: s.startTimeMinutes,
            endMin: s.endTimeMinutes,
            chairId: preferredChairId ?? s.chairId,
          ),
        )
        .toList();
  }
}

class WorkingWindow {
  const WorkingWindow({
    required this.startMin,
    required this.endMin,
    this.chairId,
  });

  final int startMin;
  final int endMin;
  final int? chairId;
}
