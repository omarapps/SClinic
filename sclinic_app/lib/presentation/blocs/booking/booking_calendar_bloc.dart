import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/utils/arabic_labels.dart';
import '../../../data/local/daos/booking_dao.dart';
import '../../../data/local/daos/clinic_setup_dao.dart';
import '../../../data/local/daos/clinical_dao.dart';
import '../../../data/local/database.dart';
import '../../../domain/enums/sclinic_enums.dart';
import '../../../domain/services/appointment_conflict_engine.dart';
import '../../../domain/services/auto_schedule_generator_service.dart';
import '../../../domain/services/slot_generator_service.dart';
import '../../../domain/usecases/book_appointment_usecase.dart';
import '../../../domain/usecases/cancel_appointment_usecase.dart';
import '../../../domain/usecases/reschedule_appointment_usecase.dart';
import '../../../domain/usecases/transition_appointment_usecase.dart';

enum CalendarColumnMode { byDoctor, byChair }

enum CalendarViewMode { day, week }

class BookingCalendarState extends Equatable {
  const BookingCalendarState({
    required this.selectedDate,
    this.columnMode = CalendarColumnMode.byDoctor,
    this.viewMode = CalendarViewMode.day,
    this.selectedProviderId,
    this.providers = const [],
    this.chairs = const [],
    this.services = const [],
    this.patientsById = const {},
    this.appointments = const [],
    this.workingWindowsByProvider = const {},
    this.searchQuery = '',
    this.statusFilter,
    this.showCancelled = true,
    this.urgentOnly = false,
    this.isLoading = false,
    this.errorMessage,
    this.statusMessage,
  });

  final DateTime selectedDate;
  final CalendarColumnMode columnMode;
  final CalendarViewMode viewMode;
  final int? selectedProviderId;
  final List<Provider> providers;
  final List<Chair> chairs;
  final List<Service> services;
  final Map<int, Patient> patientsById;
  final List<Appointment> appointments;
  final Map<int, List<WorkingWindow>> workingWindowsByProvider;
  final String searchQuery;
  final AppointmentStatus? statusFilter;
  final bool showCancelled;
  final bool urgentOnly;
  final bool isLoading;
  final String? errorMessage;
  final String? statusMessage;

  Map<int, Provider> get providersById => {for (final p in providers) p.id: p};
  Map<int, Chair> get chairsById => {for (final c in chairs) c.id: c};
  Map<int, Service> get servicesById => {for (final s in services) s.id: s};

  List<Appointment> get filteredAppointments {
    final query = searchQuery.trim().toLowerCase();
    return appointments.where((a) {
      if (!showCancelled &&
          (a.status == AppointmentStatus.cancelled.dbValue ||
              a.status == AppointmentStatus.noShow.dbValue)) {
        return false;
      }
      if (statusFilter != null && a.status != statusFilter!.dbValue) {
        return false;
      }
      if (urgentOnly && a.priority != AppointmentPriority.urgent.dbValue) {
        return false;
      }
      if (query.isNotEmpty) {
        final pat = patientsById[a.patientId];
        final nameAr = pat?.nameAr.toLowerCase() ?? '';
        final nameEn = pat?.nameEn?.toLowerCase() ?? '';
        final phone = pat?.phone.toLowerCase() ?? '';
        final code = pat?.patientCode.toLowerCase() ?? '';
        final notes = a.notes?.toLowerCase() ?? '';
        final srv = a.serviceId != null
            ? (servicesById[a.serviceId!]?.nameAr.toLowerCase() ?? '')
            : '';
        final matches = nameAr.contains(query) ||
            nameEn.contains(query) ||
            phone.contains(query) ||
            code.contains(query) ||
            notes.contains(query) ||
            srv.contains(query);
        if (!matches) return false;
      }
      return true;
    }).toList();
  }

  BookingCalendarState copyWith({
    DateTime? selectedDate,
    CalendarColumnMode? columnMode,
    CalendarViewMode? viewMode,
    int? selectedProviderId,
    bool clearProviderFilter = false,
    List<Provider>? providers,
    List<Chair>? chairs,
    List<Service>? services,
    Map<int, Patient>? patientsById,
    List<Appointment>? appointments,
    Map<int, List<WorkingWindow>>? workingWindowsByProvider,
    String? searchQuery,
    AppointmentStatus? statusFilter,
    bool clearStatusFilter = false,
    bool? showCancelled,
    bool? urgentOnly,
    bool? isLoading,
    String? errorMessage,
    String? statusMessage,
    bool clearMessages = false,
  }) {
    return BookingCalendarState(
      selectedDate: selectedDate ?? this.selectedDate,
      columnMode: columnMode ?? this.columnMode,
      viewMode: viewMode ?? this.viewMode,
      selectedProviderId: clearProviderFilter
          ? null
          : (selectedProviderId ?? this.selectedProviderId),
      providers: providers ?? this.providers,
      chairs: chairs ?? this.chairs,
      services: services ?? this.services,
      patientsById: patientsById ?? this.patientsById,
      appointments: appointments ?? this.appointments,
      workingWindowsByProvider:
          workingWindowsByProvider ?? this.workingWindowsByProvider,
      searchQuery: searchQuery ?? this.searchQuery,
      statusFilter:
          clearStatusFilter ? null : (statusFilter ?? this.statusFilter),
      showCancelled: showCancelled ?? this.showCancelled,
      urgentOnly: urgentOnly ?? this.urgentOnly,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearMessages ? null : (errorMessage ?? this.errorMessage),
      statusMessage: clearMessages ? null : (statusMessage ?? this.statusMessage),
    );
  }

  @override
  List<Object?> get props => [
        selectedDate,
        columnMode,
        viewMode,
        selectedProviderId,
        providers,
        chairs,
        services,
        patientsById,
        appointments,
        workingWindowsByProvider,
        searchQuery,
        statusFilter,
        showCancelled,
        urgentOnly,
        isLoading,
        errorMessage,
        statusMessage,
      ];
}

class BookingCalendarCubit extends Cubit<BookingCalendarState> {
  BookingCalendarCubit({
    required this._setupDao,
    required this._bookingDao,
    required this._clinicalDao,
    required this._slotGenerator,
    AutoScheduleGeneratorService? autoScheduleGenerator,
    required this._bookAppointment,
    required this._rescheduleAppointment,
    required this._transitionAppointment,
    required this._cancelAppointment,
  })  : _autoScheduleGenerator = autoScheduleGenerator ??
            AutoScheduleGeneratorService(
              slotGenerator: _slotGenerator,
              bookAppointment: _bookAppointment,
              setupDao: _setupDao,
            ),
        super(
          BookingCalendarState(
            selectedDate: DateTime(
              DateTime.now().year,
              DateTime.now().month,
              DateTime.now().day,
            ),
          ),
        );

  final ClinicSetupDao _setupDao;
  final BookingDao _bookingDao;
  final ClinicalDao _clinicalDao;
  final SlotGeneratorService _slotGenerator;
  final AutoScheduleGeneratorService _autoScheduleGenerator;
  final BookAppointmentUseCase _bookAppointment;
  final RescheduleAppointmentUseCase _rescheduleAppointment;
  final TransitionAppointmentUseCase _transitionAppointment;
  final CancelAppointmentUseCase _cancelAppointment;

  Future<void> load({DateTime? date, bool preserveMessages = false}) async {
    final targetDate = date ?? state.selectedDate;
    emit(
      state.copyWith(
        isLoading: true,
        clearMessages: !preserveMessages,
      ),
    );
    try {
      final providers = await _setupDao.listActiveProviders();
      final chairs = await _setupDao.listActiveChairs();
      final services = await _setupDao.listActiveServices();
      final patients = await _clinicalDao.listPatients();
      final patientsMap = {for (final p in patients) p.id: p};

      final dayStart =
          DateTime(targetDate.year, targetDate.month, targetDate.day);
      final rangeEnd = state.viewMode == CalendarViewMode.day
          ? dayStart.add(const Duration(days: 1))
          : dayStart.add(const Duration(days: 7));

      final appts = await _bookingDao.listAppointmentsBetween(
        from: dayStart,
        to: rangeEnd,
        providerId:
            state.viewMode == CalendarViewMode.week ? state.selectedProviderId : null,
      );

      final windowsByProvider = <int, List<WorkingWindow>>{};
      for (final p in providers) {
        windowsByProvider[p.id] = await _slotGenerator.getWorkingWindowsForDay(
          date: dayStart,
          providerId: p.id,
        );
      }

      emit(
        state.copyWith(
          selectedDate: dayStart,
          providers: providers,
          chairs: chairs,
          services: services,
          patientsById: patientsMap,
          appointments: appts,
          workingWindowsByProvider: windowsByProvider,
          isLoading: false,
        ),
      );
    } catch (e) {
      emit(state.copyWith(isLoading: false, errorMessage: e.toString()));
    }
  }

  Future<void> setColumnMode(CalendarColumnMode mode) async {
    emit(state.copyWith(columnMode: mode, clearMessages: true));
  }

  Future<void> setViewMode(CalendarViewMode mode) async {
    emit(state.copyWith(viewMode: mode, clearMessages: true));
    await load();
  }

  Future<void> selectProviderFilter(int? providerId) async {
    emit(
      state.copyWith(
        selectedProviderId: providerId,
        clearProviderFilter: providerId == null,
        clearMessages: true,
      ),
    );
    await load();
  }

  void setSearchQuery(String query) {
    emit(state.copyWith(searchQuery: query, clearMessages: true));
  }

  void setStatusFilter(AppointmentStatus? status) {
    final toggleOff = state.statusFilter == status;
    emit(
      state.copyWith(
        statusFilter: toggleOff ? null : status,
        clearStatusFilter: toggleOff || status == null,
        clearMessages: true,
      ),
    );
  }

  void setShowCancelled(bool value) {
    emit(state.copyWith(showCancelled: value, clearMessages: true));
  }

  void setUrgentOnly(bool value) {
    emit(state.copyWith(urgentOnly: value, clearMessages: true));
  }

  Future<void> book(BookAppointmentInput input) async {
    emit(state.copyWith(clearMessages: true));
    try {
      await _bookAppointment(input);
      emit(
        state.copyWith(
          statusMessage:
              'تم حجز الموعد بنجاح وجدولة التذكير عبر AnswerMachine',
        ),
      );
      await load(preserveMessages: true);
    } on AppointmentConflictException catch (e) {
      emit(state.copyWith(errorMessage: e.primaryMessageAr));
    } catch (e) {
      emit(state.copyWith(errorMessage: e.toString()));
    }
  }

  Future<void> reschedule(RescheduleAppointmentInput input) async {
    emit(state.copyWith(clearMessages: true));
    try {
      await _rescheduleAppointment(input);
      emit(state.copyWith(statusMessage: 'تم تعديل الموعد بنجاح'));
      await load(preserveMessages: true);
    } on AppointmentConflictException catch (e) {
      emit(state.copyWith(errorMessage: e.primaryMessageAr));
    } catch (e) {
      emit(state.copyWith(errorMessage: e.toString()));
    }
  }

  Future<void> transition({
    required int appointmentId,
    required AppointmentStatus toStatus,
    int? actorUserId,
  }) async {
    emit(state.copyWith(clearMessages: true));
    try {
      final res = await _transitionAppointment(
        appointmentId: appointmentId,
        toStatus: toStatus,
        actorUserId: actorUserId,
      );
      final msg = res.visit != null
          ? 'تم تسجيل الحضور — رقم الدور: #${res.visit!.queueNumber}'
          : 'تم تحديث حالة الموعد إلى: ${ArabicLabels.appointmentStatus(toStatus.dbValue)}';
      emit(state.copyWith(statusMessage: msg));
      await load(preserveMessages: true);
    } catch (e) {
      emit(state.copyWith(errorMessage: e.toString()));
    }
  }

  Future<void> cancel({
    required int appointmentId,
    required String reason,
    int? actorUserId,
    bool notifyPatient = false,
  }) async {
    emit(state.copyWith(clearMessages: true));
    try {
      await _cancelAppointment(
        appointmentId: appointmentId,
        cancelReason: reason,
        actorUserId: actorUserId,
        notifyPatient: notifyPatient,
      );
      emit(state.copyWith(statusMessage: 'تم إلغاء الموعد'));
      await load(preserveMessages: true);
    } catch (e) {
      emit(state.copyWith(errorMessage: e.toString()));
    }
  }

  Future<List<AvailableSlot>> getAvailableSlots({
    required DateTime date,
    required int providerId,
    int? chairId,
    int durationMin = 30,
  }) {
    return _slotGenerator.generateForDay(
      date: date,
      providerId: providerId,
      chairId: chairId,
      durationMin: durationMin,
    );
  }

  Future<AvailableSlot?> findEarliestSlot({
    required DateTime fromDateTime,
    required int providerId,
    int? chairId,
    int durationMin = 30,
    int searchDays = 14,
  }) {
    return _slotGenerator.findEarliestSlot(
      fromDateTime: fromDateTime,
      providerId: providerId,
      chairId: chairId,
      durationMin: durationMin,
      searchDays: searchDays,
    );
  }

  Future<Appointment?> findPatientBookingOnDay({
    required int patientId,
    required DateTime date,
  }) {
    return _slotGenerator.findPatientActiveBookingOnDay(
      patientId: patientId,
      date: date,
    );
  }

  Future<List<GeneratedSlotPreview>> previewAutoSeries(
    AutoSeriesRequest req,
  ) {
    return _autoScheduleGenerator.previewRecurringSeries(req);
  }

  Future<AutoSeriesCommitResult> commitAutoSeries(
    AutoSeriesRequest req,
    List<GeneratedSlotPreview> slots,
  ) async {
    emit(state.copyWith(clearMessages: true));
    try {
      final result =
          await _autoScheduleGenerator.commitRecurringSeries(req, slots);
      final msg = result.errors.isEmpty
          ? 'تم توليد وحجز ${result.bookedCount} موعد بنجاح'
          : 'تم حجز ${result.bookedCount} موعد وتخطي ${result.skippedCount}';
      emit(state.copyWith(statusMessage: msg));
      await load(preserveMessages: true);
      return result;
    } catch (e) {
      emit(state.copyWith(errorMessage: e.toString()));
      rethrow;
    }
  }

  Future<ShiftTemplateResult> applyWeeklyShiftTemplate(
    ShiftTemplateRequest req, {
    int previewSlotDurationMin = 30,
  }) async {
    emit(state.copyWith(clearMessages: true));
    try {
      final result = await _autoScheduleGenerator.applyWeeklyShiftTemplate(
        req,
        previewSlotDurationMin: previewSlotDurationMin,
      );
      emit(
        state.copyWith(
          statusMessage:
              'تم توليد جدول الشفتات (${result.createdWindows} فترة • ~${result.estimatedWeeklySlots} موعد أسبوعي)',
        ),
      );
      await load(preserveMessages: true);
      return result;
    } catch (e) {
      emit(state.copyWith(errorMessage: e.toString()));
      rethrow;
    }
  }
}
