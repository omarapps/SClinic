import 'dart:math' as math;

import 'package:drift/drift.dart' as drift show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../core/utils/arabic_labels.dart';
import '../../../core/utils/auto_code_generator.dart';
import '../../../data/local/daos/clinical_dao.dart';
import '../../../data/local/database.dart';
import '../../../domain/enums/sclinic_enums.dart';
import '../../../domain/services/slot_generator_service.dart';
import '../../../domain/usecases/book_appointment_usecase.dart';
import '../../../domain/usecases/reschedule_appointment_usecase.dart';
import '../../blocs/booking/booking_calendar_bloc.dart';
import '../../widgets/booking/appointment_detail_dialog.dart';
import '../../widgets/booking/auto_schedule_dialog.dart';

class BookingCalendarScreen extends StatefulWidget {
  const BookingCalendarScreen({
    super.key,
    required this.clinicalDao,
    this.actorUserId,
    this.onOpenPatientProfile,
  });

  final ClinicalDao clinicalDao;
  final int? actorUserId;
  final void Function(int patientId)? onOpenPatientProfile;

  @override
  State<BookingCalendarScreen> createState() => _BookingCalendarScreenState();
}

class _BookingCalendarScreenState extends State<BookingCalendarScreen> {
  static const _uuid = Uuid();
  static const double _slotHeight = 46.0; // 46px per 30 mins (~1.53px/min)
  static const double _pxPerMin = _slotHeight / 30.0;

  final FocusNode _shortcutFocus = FocusNode();
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    context.read<BookingCalendarCubit>().load();
  }

  @override
  void dispose() {
    _shortcutFocus.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _isSameDate(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String _fmtDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _fmtClock(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  String _fmtMins(int mins) {
    final h = (mins ~/ 60).toString().padLeft(2, '0');
    final m = (mins % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  Color _parseHexColor(String hex, {Color fallback = const Color(0xFF0D9488)}) {
    try {
      final clean = hex.replaceFirst('#', '').trim();
      if (clean.length == 6) {
        return Color(int.parse('FF$clean', radix: 16));
      }
      if (clean.length == 8) {
        return Color(int.parse(clean, radix: 16));
      }
    } catch (_) {}
    return fallback;
  }

  Future<void> _openAutoScheduleDialog(BookingCalendarState state) async {
    final cubit = context.read<BookingCalendarCubit>();
    await showDialog<bool>(
      context: context,
      builder: (_) => AutoScheduleDialog(
        cubit: cubit,
        calendarState: state,
        actorUserId: widget.actorUserId,
      ),
    );
  }

  Future<void> _openAppointmentDetail(
    BookingCalendarState state,
    Appointment appt,
  ) async {
    final cubit = context.read<BookingCalendarCubit>();
    await showDialog<void>(
      context: context,
      builder: (_) => AppointmentDetailDialog(
        appointment: appt,
        calendarState: state,
        cubit: cubit,
        actorUserId: widget.actorUserId,
        onOpenPatientProfile: widget.onOpenPatientProfile,
      ),
    );
  }

  Future<void> _openQuickBookDialog(
    BookingCalendarState calState, {
    DateTime? prefilledStart,
    int? prefilledProviderId,
    int? prefilledChairId,
  }) async {
    final cubit = context.read<BookingCalendarCubit>();
    final patients = await widget.clinicalDao.listPatients();
    if (!mounted) return;

    int? patientId = patients.firstOrNull?.id;
    int? providerId =
        prefilledProviderId ?? calState.providers.firstOrNull?.id;
    int? chairId = prefilledChairId ?? calState.chairs.firstOrNull?.id;
    int? serviceId = calState.services.firstOrNull?.id;
    var visitType = VisitType.firstVisit;
    var priority = AppointmentPriority.normal;
    var startAt = prefilledStart ??
        DateTime(
          calState.selectedDate.year,
          calState.selectedDate.month,
          calState.selectedDate.day,
          10,
          0,
        );
    var durationMin = calState.services.firstOrNull?.defaultDurationMin ?? 30;
    final notesCtrl = TextEditingController();
    final patientFilterCtrl = TextEditingController();
    final newPatientNameCtrl = TextEditingController();
    final newPatientPhoneCtrl = TextEditingController();
    final newPatientAgeCtrl = TextEditingController();
    var createInlinePatient = patients.isEmpty;

    List<AvailableSlot> liveSlots = const [];
    Appointment? sameDayConflictAppt;
    var loadingSlots = false;
    var initializedSlots = false;

    Future<void> checkSameDayDuplicate(StateSetter setDlg) async {
      if (createInlinePatient || patientId == null) {
        if (sameDayConflictAppt != null && mounted) {
          setDlg(() => sameDayConflictAppt = null);
        }
        return;
      }
      final existing = await cubit.findPatientBookingOnDay(
        patientId: patientId!,
        date: startAt,
      );
      if (mounted) {
        setDlg(() => sameDayConflictAppt = existing);
      }
    }

    Future<void> refreshSlots(StateSetter setDlg) async {
      await checkSameDayDuplicate(setDlg);
      if (providerId == null) return;
      setDlg(() => loadingSlots = true);
      try {
        final slots = await cubit.getAvailableSlots(
          date: DateTime(startAt.year, startAt.month, startAt.day),
          providerId: providerId!,
          chairId: chairId,
          durationMin: durationMin,
        );
        setDlg(() {
          liveSlots = slots;
          loadingSlots = false;
        });
      } catch (_) {
        setDlg(() => loadingSlots = false);
      }
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          if (!initializedSlots) {
            initializedSlots = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (ctx.mounted) refreshSlots(setDlg);
            });
          }

          final q = patientFilterCtrl.text.trim().toLowerCase();
          final filteredPatients = q.isEmpty
              ? patients
              : patients
                  .where(
                    (p) =>
                        p.nameAr.toLowerCase().contains(q) ||
                        p.phone.toLowerCase().contains(q) ||
                        p.patientCode.toLowerCase().contains(q),
                  )
                  .toList();
          final activePatientValue =
              filteredPatients.any((p) => p.id == patientId)
                  ? patientId
                  : filteredPatients.firstOrNull?.id;
          patientId = activePatientValue;

          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.event_available_rounded, color: Color(0xFF0F766E)),
                SizedBox(width: 8),
                Text('حجز موعد جديد'),
              ],
            ),
            content: SizedBox(
              width: 580,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('مريض جديد (تسجيل سريع)'),
                      value: createInlinePatient,
                      onChanged: (v) {
                        setDlg(() {
                          createInlinePatient = v;
                          if (v) sameDayConflictAppt = null;
                        });
                        if (!v) checkSameDayDuplicate(setDlg);
                      },
                    ),
                    if (createInlinePatient) ...[
                      TextField(
                        controller: newPatientNameCtrl,
                        decoration:
                            const InputDecoration(labelText: 'اسم المريض *'),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: newPatientPhoneCtrl,
                              decoration: const InputDecoration(
                                labelText: 'رقم الموبايل / الواتساب *',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              key: const ValueKey('quick_patient_age_field'),
                              controller: newPatientAgeCtrl,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(3),
                              ],
                              decoration: const InputDecoration(
                                labelText: 'السن (سنة)',
                                hintText: '28',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ] else ...[
                      TextField(
                        controller: patientFilterCtrl,
                        onChanged: (_) {
                          setDlg(() {});
                          checkSameDayDuplicate(setDlg);
                        },
                        decoration: const InputDecoration(
                          isDense: true,
                          prefixIcon: Icon(Icons.search, size: 18),
                          labelText: 'بحث سريع عن المريض بالاسم أو الهاتف',
                        ),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<int?>(
                        initialValue: activePatientValue,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'المريض *'),
                        items: filteredPatients
                            .map(
                              (p) => DropdownMenuItem<int?>(
                                value: p.id,
                                child: Text('${p.nameAr} — ${p.phone}'),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          setDlg(() => patientId = v);
                          checkSameDayDuplicate(setDlg);
                        },
                      ),
                      if (sameDayConflictAppt != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          key: const ValueKey('same_day_duplicate_warning'),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEE2E2),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFEF4444)),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.error_outline_rounded,
                                color: Color(0xFFDC2626),
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'هذا المريض لديه حجز مسجل بالفعل في هذا اليوم (${_fmtClock(sameDayConflictAppt!.startAt)} - ${_fmtClock(sameDayConflictAppt!.endAt)}) — لا يمكن تكرار الحجز لنفس المريض في نفس اليوم.',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFFB91C1C),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<int?>(
                            initialValue: providerId,
                            isExpanded: true,
                            decoration:
                                const InputDecoration(labelText: 'الطبيب *'),
                            items: calState.providers
                                .map(
                                  (d) => DropdownMenuItem<int?>(
                                    value: d.id,
                                    child: Text(d.nameAr),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              setDlg(() => providerId = v);
                              refreshSlots(setDlg);
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<int?>(
                            initialValue: chairId,
                            isExpanded: true,
                            decoration:
                                const InputDecoration(labelText: 'الكرسي'),
                            items: [
                              const DropdownMenuItem<int?>(
                                value: null,
                                child: Text('تلقائي'),
                              ),
                              ...calState.chairs.map(
                                (c) => DropdownMenuItem<int?>(
                                  value: c.id,
                                  child: Text(c.nameAr),
                                ),
                              ),
                            ],
                            onChanged: (v) {
                              setDlg(() => chairId = v);
                              refreshSlots(setDlg);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<int?>(
                      initialValue: serviceId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'الخدمة'),
                      items: calState.services
                          .map(
                            (s) => DropdownMenuItem<int?>(
                              value: s.id,
                              child: Text(
                                '${s.nameAr} (${s.defaultDurationMin} د)',
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        final srv = calState.services
                            .where((s) => s.id == v)
                            .firstOrNull;
                        setDlg(() {
                          serviceId = v;
                          if (srv != null) {
                            durationMin = srv.defaultDurationMin;
                          }
                        });
                        refreshSlots(setDlg);
                      },
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text(
                          'المدة:',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        ...[15, 30, 45, 60, 90].map((d) {
                          return ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            label: Text('$d د'),
                            selected: durationMin == d,
                            onSelected: (_) {
                              setDlg(() => durationMin = d);
                              refreshSlots(setDlg);
                            },
                          );
                        }),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        OutlinedButton.icon(
                          icon: const Icon(Icons.calendar_today, size: 16),
                          label: Text('التاريخ: ${_fmtDate(startAt)}'),
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: startAt,
                              firstDate: DateTime(2024),
                              lastDate: DateTime(2032),
                            );
                            if (picked != null) {
                              setDlg(() {
                                startAt = DateTime(
                                  picked.year,
                                  picked.month,
                                  picked.day,
                                  startAt.hour,
                                  startAt.minute,
                                );
                              });
                              refreshSlots(setDlg);
                            }
                          },
                        ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.access_time, size: 16),
                          label: Text('الوقت: ${_fmtClock(startAt)}'),
                          onPressed: () async {
                            final picked = await showTimePicker(
                              context: ctx,
                              initialTime: TimeOfDay.fromDateTime(startAt),
                            );
                            if (picked != null) {
                              setDlg(() {
                                startAt = DateTime(
                                  startAt.year,
                                  startAt.month,
                                  startAt.day,
                                  picked.hour,
                                  picked.minute,
                                );
                              });
                            }
                          },
                        ),
                        FilledButton.tonalIcon(
                          icon: const Icon(Icons.auto_fix_high, size: 16),
                          label: const Text('أقرب موعد متاح'),
                          onPressed: providerId == null
                              ? null
                              : () async {
                                  final earliest = await cubit.findEarliestSlot(
                                    fromDateTime: DateTime.now(),
                                    providerId: providerId!,
                                    chairId: chairId,
                                    durationMin: durationMin,
                                  );
                                  if (earliest != null && ctx.mounted) {
                                    setDlg(() {
                                      startAt = earliest.startAt;
                                      if (earliest.chairId != null) {
                                        chairId = earliest.chairId;
                                      }
                                    });
                                    refreshSlots(setDlg);
                                  }
                                },
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // Live available slots strip
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0FDFA),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFF99F6E4)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'الفترات المتاحة لليوم المختار:',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F766E),
                            ),
                          ),
                          const SizedBox(height: 6),
                          if (loadingSlots)
                            const LinearProgressIndicator(minHeight: 2)
                          else if (liveSlots.isEmpty)
                            const Text(
                              'لا توجد فترات خالية حسب جدول الطبيب في هذا اليوم (يمكن الحجز اليدوي فقط إذا لزم).',
                              style: TextStyle(
                                fontSize: 11,
                                color: Color(0xFF64748B),
                              ),
                            )
                          else
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: liveSlots.take(16).map((s) {
                                final isPicked =
                                    s.startAt.hour == startAt.hour &&
                                        s.startAt.minute == startAt.minute;
                                return ChoiceChip(
                                  visualDensity: VisualDensity.compact,
                                  selected: isPicked,
                                  label: Text(
                                    _fmtClock(s.startAt),
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  onSelected: (_) {
                                    setDlg(() {
                                      startAt = s.startAt;
                                      if (s.chairId != null) {
                                        chairId = s.chairId;
                                      }
                                    });
                                  },
                                );
                              }).toList(),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<VisitType>(
                            initialValue: visitType,
                            decoration:
                                const InputDecoration(labelText: 'نوع الزيارة'),
                            items: VisitType.values
                                .map(
                                  (t) => DropdownMenuItem(
                                    value: t,
                                    child: Text(ArabicLabels.visitType(t.dbValue)),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) =>
                                setDlg(() => visitType = v ?? visitType),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<AppointmentPriority>(
                            initialValue: priority,
                            decoration:
                                const InputDecoration(labelText: 'الأولوية'),
                            items: const [
                              DropdownMenuItem(
                                value: AppointmentPriority.normal,
                                child: Text('عادي'),
                              ),
                              DropdownMenuItem(
                                value: AppointmentPriority.urgent,
                                child: Text('طارئ / مستعجل'),
                              ),
                            ],
                            onChanged: (v) =>
                                setDlg(() => priority = v ?? priority),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: notesCtrl,
                      decoration: const InputDecoration(labelText: 'ملاحظات'),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: (!createInlinePatient && sameDayConflictAppt != null)
                    ? null
                    : () => Navigator.pop(ctx, true),
                child: const Text('تأكيد الحجز'),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed != true || !mounted) return;

    if (createInlinePatient) {
      final pName = newPatientNameCtrl.text.trim();
      final pPhone = newPatientPhoneCtrl.text.trim();
      final ageRaw = newPatientAgeCtrl.text.trim();
      if (pName.isEmpty || pPhone.isEmpty) return;
      final parsedAge = ageRaw.isEmpty ? null : int.tryParse(ageRaw);
      if (ageRaw.isNotEmpty &&
          (parsedAge == null || parsedAge < 0 || parsedAge > 120)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('يرجى إدخال سن صحيح بين 0 و 120 سنة'),
            backgroundColor: Colors.red.shade700,
          ),
        );
        return;
      }
      patientId = await widget.clinicalDao.insertPatient(
        PatientsCompanion.insert(
          uuid: _uuid.v4(),
          patientCode: AutoCodeGenerator.patientCode(),
          nameAr: pName,
          phone: pPhone,
          dateOfBirth: drift.Value(ArabicLabels.dateOfBirthFromAge(parsedAge)),
        ),
      );
    }
    if (patientId == null || providerId == null || !mounted) return;

    await cubit.book(
      BookAppointmentInput(
        patientId: patientId!,
        providerId: providerId!,
        chairId: chairId,
        serviceId: serviceId,
        startAt: startAt,
        durationMin: durationMin,
        visitType: visitType,
        priority: priority,
        notes: notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
        actorUserId: widget.actorUserId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<BookingCalendarCubit, BookingCalendarState>(
      listener: (ctx, state) {
        if (state.errorMessage != null) {
          ScaffoldMessenger.of(ctx).showSnackBar(
            SnackBar(
              content: Text(state.errorMessage!),
              backgroundColor: Colors.red.shade700,
            ),
          );
        } else if (state.statusMessage != null) {
          ScaffoldMessenger.of(ctx).showSnackBar(
            SnackBar(
              content: Text(state.statusMessage!),
              backgroundColor: Colors.teal.shade700,
            ),
          );
        }
      },
      builder: (ctx, state) {
        final cubit = ctx.read<BookingCalendarCubit>();
        return KeyboardListener(
          focusNode: _shortcutFocus,
          autofocus: true,
          onKeyEvent: (ev) {
            if (ev is KeyDownEvent) {
              if (ev.logicalKey == LogicalKeyboardKey.f2) {
                _openQuickBookDialog(state);
              } else if (ev.logicalKey == LogicalKeyboardKey.f5) {
                final now = DateTime.now();
                cubit.load(date: DateTime(now.year, now.month, now.day));
              }
            }
          },
          child: Scaffold(
            backgroundColor: const Color(0xFFF8FAFC),
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildTopHeaderBar(ctx, cubit, state),
                _buildKpiAndFilterBar(ctx, cubit, state),
                const Divider(height: 1, color: Color(0xFFE2E8F0)),
                Expanded(
                  child: state.isLoading
                      ? const Center(child: CircularProgressIndicator())
                      : state.viewMode == CalendarViewMode.week
                          ? _buildWeekView(ctx, cubit, state)
                          : _buildProportionalDayTimeline(ctx, cubit, state),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTopHeaderBar(
    BuildContext context,
    BookingCalendarCubit cubit,
    BookingCalendarState state,
  ) {
    final dayLabel = ArabicLabels.dayOfWeek(state.selectedDate.weekday);
    final dateStr = _fmtDate(state.selectedDate);

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      color: Colors.white,
      child: Wrap(
        spacing: 12,
        runSpacing: 10,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          // Title & Date Navigator
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Icon(
                Icons.calendar_month_rounded,
                color: Color(0xFF0F766E),
                size: 24,
              ),
              const Text(
                'جدول المواعيد',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'اليوم السابق',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.chevron_right),
                      onPressed: () => cubit.load(
                        date: state.selectedDate
                            .subtract(const Duration(days: 1)),
                      ),
                    ),
                    InkWell(
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: state.selectedDate,
                          firstDate: DateTime(2024),
                          lastDate: DateTime(2032),
                        );
                        if (picked != null) {
                          cubit.load(date: picked);
                        }
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          '$dayLabel • $dateStr',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F766E),
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'اليوم التالي',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.chevron_left),
                      onPressed: () => cubit.load(
                        date: state.selectedDate.add(const Duration(days: 1)),
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton(
                onPressed: () {
                  final now = DateTime.now();
                  cubit.load(date: DateTime(now.year, now.month, now.day));
                },
                child: const Text('اليوم (F5)'),
              ),
            ],
          ),

          // View Switches + Auto Generator + Quick Book
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SegmentedButton<CalendarColumnMode>(
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                ),
                segments: const [
                  ButtonSegment(
                    value: CalendarColumnMode.byDoctor,
                    label: Text('بالأطباء'),
                  ),
                  ButtonSegment(
                    value: CalendarColumnMode.byChair,
                    label: Text('بالكراسي'),
                  ),
                ],
                selected: {state.columnMode},
                onSelectionChanged: (s) => cubit.setColumnMode(s.first),
              ),
              SegmentedButton<CalendarViewMode>(
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                ),
                segments: const [
                  ButtonSegment(
                    value: CalendarViewMode.day,
                    label: Text('يوم'),
                  ),
                  ButtonSegment(
                    value: CalendarViewMode.week,
                    label: Text('أسبوع'),
                  ),
                ],
                selected: {state.viewMode},
                onSelectionChanged: (s) => cubit.setViewMode(s.first),
              ),
              OutlinedButton.icon(
                key: const ValueKey('open_auto_schedule_btn'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF0F766E),
                  side: const BorderSide(color: Color(0xFF0D9488)),
                ),
                onPressed: () => _openAutoScheduleDialog(state),
                icon: const Icon(Icons.auto_awesome, size: 18),
                label: const Text('التوليد التلقائي'),
              ),
              FilledButton.icon(
                key: const ValueKey('open_quick_book_btn'),
                onPressed: () => _openQuickBookDialog(state),
                icon: const Icon(Icons.add),
                label: const Text('حجز جديد (F2)'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildKpiAndFilterBar(
    BuildContext context,
    BookingCalendarCubit cubit,
    BookingCalendarState state,
  ) {
    final all = state.appointments;
    final scheduledCount = all
        .where((a) => a.status == 'scheduled' || a.status == 'confirmed')
        .length;
    final checkedInCount = all.where((a) => a.status == 'checked_in').length;
    final inProgressCount = all.where((a) => a.status == 'in_progress').length;
    final completedCount = all.where((a) => a.status == 'completed').length;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      color: Colors.white,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _kpiFilterChip(
                label: 'الكل (${all.length})',
                color: const Color(0xFF334155),
                selected: state.statusFilter == null,
                onTap: () => cubit.setStatusFilter(null),
              ),
              _kpiFilterChip(
                label: 'محجوز/مؤكد ($scheduledCount)',
                color: const Color(0xFF0284C7),
                selected: state.statusFilter == AppointmentStatus.scheduled,
                onTap: () => cubit.setStatusFilter(AppointmentStatus.scheduled),
              ),
              _kpiFilterChip(
                label: 'بالانتظار ($checkedInCount)',
                color: const Color(0xFFD97706),
                selected: state.statusFilter == AppointmentStatus.checkedIn,
                onTap: () => cubit.setStatusFilter(AppointmentStatus.checkedIn),
              ),
              _kpiFilterChip(
                label: 'في الجلسة ($inProgressCount)',
                color: const Color(0xFF7C3AED),
                selected: state.statusFilter == AppointmentStatus.inProgress,
                onTap: () =>
                    cubit.setStatusFilter(AppointmentStatus.inProgress),
              ),
              _kpiFilterChip(
                label: 'مكتمل ($completedCount)',
                color: const Color(0xFF15803D),
                selected: state.statusFilter == AppointmentStatus.completed,
                onTap: () => cubit.setStatusFilter(AppointmentStatus.completed),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 220,
                child: TextField(
                  key: const ValueKey('calendar_search_field'),
                  controller: _searchCtrl,
                  onChanged: cubit.setSearchQuery,
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    prefixIcon: const Icon(Icons.search, size: 17),
                    suffixIcon: state.searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 15),
                            onPressed: () {
                              _searchCtrl.clear();
                              cubit.setSearchQuery('');
                            },
                          )
                        : null,
                    hintText: 'بحث باسم المريض أو الهاتف...',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              FilterChip(
                visualDensity: VisualDensity.compact,
                selected: state.urgentOnly,
                label: const Text('طارئ فقط'),
                onSelected: cubit.setUrgentOnly,
              ),
              FilterChip(
                visualDensity: VisualDensity.compact,
                selected: state.showCancelled,
                label: const Text('إظهار الملغي'),
                onSelected: cubit.setShowCancelled,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _kpiFilterChip({
    required String label,
    required Color color,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return ChoiceChip(
      visualDensity: VisualDensity.compact,
      selected: selected,
      showCheckmark: false,
      backgroundColor: const Color(0xFFF8FAFC),
      selectedColor: color.withValues(alpha: 0.14),
      side: BorderSide(
        color: selected ? color : const Color(0xFFE2E8F0),
        width: selected ? 1.4 : 1.0,
      ),
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
          color: selected ? color : const Color(0xFF475569),
        ),
      ),
      onSelected: (_) => onTap(),
    );
  }

  Widget _buildProportionalDayTimeline(
    BuildContext context,
    BookingCalendarCubit cubit,
    BookingCalendarState state,
  ) {
    final columns = state.columnMode == CalendarColumnMode.byDoctor
        ? state.providers
            .map(
              (p) => _CalCol(
                id: p.id,
                title: p.nameAr,
                subtitle: ArabicLabels.specialty(p.specialty),
                accent: _parseHexColor(p.colorHex),
                isProvider: true,
                windows: state.workingWindowsByProvider[p.id] ?? const [],
              ),
            )
            .toList()
        : state.chairs
            .map(
              (c) => _CalCol(
                id: c.id,
                title: c.nameAr,
                subtitle: c.code,
                accent: const Color(0xFF0284C7),
                isProvider: false,
                windows: const [],
              ),
            )
            .toList();

    if (columns.isEmpty) {
      return const Center(child: Text('لا يوجد أطباء أو كراسي نشطة'));
    }

    final visibleAppts = state.filteredAppointments
        .where((a) => _isSameDate(a.startAt, state.selectedDate))
        .toList();

    // Dynamic range anchored 09:00..22:00 and expanded if appointments/shifts fall outside
    var minHour = 9;
    var maxHour = 22;
    for (final a in visibleAppts) {
      if (a.startAt.hour < minHour) minHour = a.startAt.hour;
      final endHourCeil = a.endAt.minute > 0 ? a.endAt.hour + 1 : a.endAt.hour;
      if (endHourCeil > maxHour) maxHour = math.min(24, endHourCeil);
    }
    for (final wins in state.workingWindowsByProvider.values) {
      for (final w in wins) {
        final sH = w.startMin ~/ 60;
        final eH = (w.endMin + 59) ~/ 60;
        if (sH < minHour) minHour = sH;
        if (eH > maxHour) maxHour = math.min(24, eH);
      }
    }

    final gridStartMin = minHour * 60;
    final slotCount = (maxHour - minHour) * 2; // 30-min increments
    final gridHeight = slotCount * _slotHeight;

    final now = DateTime.now();
    final showNowLine = _isSameDate(now, state.selectedDate);
    final nowMin = now.hour * 60 + now.minute;
    final nowTop = (nowMin - gridStartMin) * _pxPerMin;

    return LayoutBuilder(
      builder: (context, constraints) {
        const timeGutterW = 68.0;
        final availColsW = math.max(240.0, constraints.maxWidth - timeGutterW - 16);
        final colWidth = math.max(210.0, availColsW / columns.length);
        final totalColsW = colWidth * columns.length;

        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: timeGutterW + totalColsW,
            child: Column(
              children: [
                // Sticky column header row
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      const SizedBox(
                        width: timeGutterW,
                        child: Center(
                          child: Text(
                            'الوقت',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                              color: Color(0xFF475569),
                            ),
                          ),
                        ),
                      ),
                      ...columns.map((col) {
                        final colCount = visibleAppts.where((a) {
                          return col.isProvider
                              ? a.providerId == col.id
                              : a.chairId == col.id;
                        }).length;
                        final hoursBadge = !col.isProvider
                            ? col.subtitle
                            : (col.windows.isEmpty
                                ? 'خارج الدوام / إجازة'
                                : col.windows
                                    .map(
                                      (w) =>
                                          '${_fmtMins(w.startMin)}-${_fmtMins(w.endMin)}',
                                    )
                                    .join(' • '));

                        return Container(
                          width: colWidth,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: const BoxDecoration(
                            border: Border(
                              right: BorderSide(color: Color(0xFFE2E8F0)),
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 10,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: col.accent,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      col.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13,
                                      ),
                                    ),
                                    Text(
                                      hoursBadge,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: (col.isProvider &&
                                                col.windows.isEmpty)
                                            ? const Color(0xFFDC2626)
                                            : const Color(0xFF64748B),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: col.accent.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  '$colCount',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: col.accent,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
                const Divider(height: 1, color: Color(0xFFE2E8F0)),

                // Scrollable proportional timeline body
                Expanded(
                  child: SingleChildScrollView(
                    child: SizedBox(
                      height: gridHeight,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Time gutter
                          SizedBox(
                            width: timeGutterW,
                            height: gridHeight,
                            child: Column(
                              children: List.generate(slotCount, (idx) {
                                final slotMin = gridStartMin + idx * 30;
                                final isFullHour = slotMin % 60 == 0;
                                return Container(
                                  height: _slotHeight,
                                  alignment: Alignment.topCenter,
                                  padding: const EdgeInsets.only(top: 4),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF8FAFC),
                                    border: Border(
                                      bottom: BorderSide(
                                        color: isFullHour
                                            ? const Color(0xFFCBD5E1)
                                            : const Color(0xFFE2E8F0),
                                        width: isFullHour ? 1.0 : 0.6,
                                      ),
                                    ),
                                  ),
                                  child: Text(
                                    _fmtMins(slotMin),
                                    style: TextStyle(
                                      fontSize: isFullHour ? 11.5 : 10,
                                      fontWeight: isFullHour
                                          ? FontWeight.w700
                                          : FontWeight.w400,
                                      color: isFullHour
                                          ? const Color(0xFF334155)
                                          : const Color(0xFF94A3B8),
                                    ),
                                  ),
                                );
                              }),
                            ),
                          ),

                          // Day Columns (30-min cells + proportionally positioned cards)
                          ...columns.map((col) {
                            final colAppts = visibleAppts.where((a) {
                              return col.isProvider
                                  ? a.providerId == col.id
                                  : a.chairId == col.id;
                            }).toList();

                            return SizedBox(
                              width: colWidth,
                              height: gridHeight,
                              child: Stack(
                                children: [
                                  // Background 30-min DragTarget grid
                                  Column(
                                    children: List.generate(slotCount, (idx) {
                                      final slotMin = gridStartMin + idx * 30;
                                      final slotStart = DateTime(
                                        state.selectedDate.year,
                                        state.selectedDate.month,
                                        state.selectedDate.day,
                                        slotMin ~/ 60,
                                        slotMin % 60,
                                      );
                                      final isOnDuty = !col.isProvider ||
                                          col.windows.any(
                                            (w) =>
                                                slotMin >= w.startMin &&
                                                (slotMin + 30) <= w.endMin,
                                          );
                                      final isFullHour = slotMin % 60 == 0;

                                      return DragTarget<Appointment>(
                                        onAcceptWithDetails: (details) {
                                          final appt = details.data;
                                          cubit.reschedule(
                                            RescheduleAppointmentInput(
                                              appointmentId: appt.id,
                                              newStartAt: slotStart,
                                              newProviderId: col.isProvider
                                                  ? col.id
                                                  : appt.providerId,
                                              newChairId: col.isProvider
                                                  ? appt.chairId
                                                  : col.id,
                                              actorUserId: widget.actorUserId,
                                            ),
                                          );
                                        },
                                        builder: (ctx, candidates, rejected) {
                                          return InkWell(
                                            onTap: () => _openQuickBookDialog(
                                              state,
                                              prefilledStart: slotStart,
                                              prefilledProviderId:
                                                  col.isProvider ? col.id : null,
                                              prefilledChairId:
                                                  col.isProvider ? null : col.id,
                                            ),
                                            child: Container(
                                              height: _slotHeight,
                                              decoration: BoxDecoration(
                                                color: candidates.isNotEmpty
                                                    ? const Color(0xFFCCFBF1)
                                                    : isOnDuty
                                                        ? Colors.white
                                                        : const Color(0xFFF1F5F9),
                                                border: Border(
                                                  right: const BorderSide(
                                                    color: Color(0xFFE2E8F0),
                                                  ),
                                                  bottom: BorderSide(
                                                    color: isFullHour
                                                        ? const Color(0xFFCBD5E1)
                                                        : const Color(0xFFE2E8F0),
                                                    width: isFullHour ? 1.0 : 0.6,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      );
                                    }),
                                  ),

                                  // Proportionally positioned appointment cards
                                  ...colAppts.map((a) {
                                    final startMin =
                                        a.startAt.hour * 60 + a.startAt.minute;
                                    final top =
                                        math.max(0.0, (startMin - gridStartMin) * _pxPerMin);
                                    final height = math.max(
                                      38.0,
                                      a.durationMin * _pxPerMin,
                                    );
                                    return Positioned(
                                      top: top + 2,
                                      left: 4,
                                      right: 4,
                                      height: height - 4,
                                      child: _buildTimelineAppointmentCard(
                                        context,
                                        state,
                                        a,
                                      ),
                                    );
                                  }),

                                  // Live current-time indicator line
                                  if (showNowLine &&
                                      nowTop >= 0 &&
                                      nowTop <= gridHeight)
                                    Positioned(
                                      top: nowTop,
                                      left: 0,
                                      right: 0,
                                      child: IgnorePointer(
                                        child: Row(
                                          children: [
                                            Container(
                                              width: 8,
                                              height: 8,
                                              decoration: const BoxDecoration(
                                                color: Color(0xFFDC2626),
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                            Expanded(
                                              child: Container(
                                                height: 1.6,
                                                color: const Color(0xFFDC2626),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTimelineAppointmentCard(
    BuildContext context,
    BookingCalendarState state,
    Appointment a,
  ) {
    final patient = state.patientsById[a.patientId];
    final service =
        a.serviceId != null ? state.servicesById[a.serviceId!] : null;
    final (statusText, statusColor) =
        ArabicLabels.appointmentStatusBadge(a.status);
    final isUrgent = a.priority == AppointmentPriority.urgent.dbValue;

    final card = Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('appt_card_${a.id}'),
        borderRadius: BorderRadius.circular(8),
        onTap: () => _openAppointmentDetail(state, a),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: Color.lerp(Colors.white, statusColor, 0.11),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: statusColor.withValues(alpha: 0.45)),
            boxShadow: [
              BoxShadow(
                color: statusColor.withValues(alpha: 0.08),
                blurRadius: 4,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 3.5,
                decoration: BoxDecoration(
                  color: statusColor,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      children: [
                        if (isUrgent) ...[
                          const Icon(
                            Icons.priority_high_rounded,
                            size: 13,
                            color: Color(0xFFDC2626),
                          ),
                          const SizedBox(width: 2),
                        ],
                        Expanded(
                          child: Text(
                            patient?.nameAr ?? 'مريض #${a.patientId}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            statusText,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: statusColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (a.durationMin >= 25)
                      Text(
                        '${_fmtClock(a.startAt)} - ${_fmtClock(a.endAt)}${service != null ? ' • ${service.nameAr}' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: Color(0xFF475569),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Draggable<Appointment>(
      data: a,
      feedback: SizedBox(
        width: 220,
        height: 50,
        child: Material(elevation: 6, borderRadius: BorderRadius.circular(8), child: card),
      ),
      childWhenDragging: Opacity(opacity: 0.35, child: card),
      child: card,
    );
  }

  Widget _buildWeekView(
    BuildContext context,
    BookingCalendarCubit cubit,
    BookingCalendarState state,
  ) {
    final days =
        List.generate(7, (i) => state.selectedDate.add(Duration(days: i)));
    final today = DateTime.now();
    final filtered = state.filteredAppointments;

    return Column(
      children: [
        // Doctor Filter Strip for Week Board
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          color: Colors.white,
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'تصفية بالطبيب:',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              ChoiceChip(
                selected: state.selectedProviderId == null,
                label: const Text('كل الأطباء'),
                onSelected: (_) => cubit.selectProviderFilter(null),
              ),
              ...state.providers.map((p) {
                final selected = state.selectedProviderId == p.id;
                return ChoiceChip(
                  selected: selected,
                  label: Text(p.nameAr),
                  onSelected: (_) =>
                      cubit.selectProviderFilter(selected ? null : p.id),
                );
              }),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: days.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (ctx, i) {
              final d = days[i];
              final isToday = _isSameDate(d, today);
              final dayAppts = filtered
                  .where((a) => _isSameDate(a.startAt, d))
                  .toList();

              return Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isToday
                        ? const Color(0xFF0D9488)
                        : const Color(0xFFE2E8F0),
                    width: isToday ? 1.6 : 1.0,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '${ArabicLabels.dayOfWeek(d.weekday)} — ${_fmtDate(d)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                            color: isToday
                                ? const Color(0xFF0F766E)
                                : const Color(0xFF0F172A),
                          ),
                        ),
                        if (isToday) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFCCFBF1),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Text(
                              'اليوم',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0F766E),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '${dayAppts.length} موعد',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF475569),
                            ),
                          ),
                        ),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: () => _openQuickBookDialog(
                            state,
                            prefilledStart: DateTime(d.year, d.month, d.day, 10, 0),
                            prefilledProviderId: state.selectedProviderId,
                          ),
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('حجز في هذا اليوم'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (dayAppts.isEmpty)
                      const Text(
                        'لا توجد مواعيد مطابقة في هذا اليوم',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF94A3B8),
                        ),
                      )
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: dayAppts.map((a) {
                          return SizedBox(
                            width: 245,
                            child: _buildTimelineAppointmentCard(
                              ctx,
                              state,
                              a,
                            ),
                          );
                        }).toList(),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _CalCol {
  const _CalCol({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.isProvider,
    required this.windows,
  });

  final int id;
  final String title;
  final String subtitle;
  final Color accent;
  final bool isProvider;
  final List<WorkingWindow> windows;
}
