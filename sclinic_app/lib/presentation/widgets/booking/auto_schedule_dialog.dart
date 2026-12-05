import 'package:flutter/material.dart';

import '../../../core/utils/arabic_labels.dart';
import '../../../domain/services/auto_schedule_generator_service.dart';
import '../../blocs/booking/booking_calendar_bloc.dart';

/// Dual-tab Automatic Schedule Generator Dialog:
/// Tab 1: Recurring patient appointment series generator (preview -> selective commit).
/// Tab 2: Weekly doctor shift & slot template generator (split morning/evening around breaks).
class AutoScheduleDialog extends StatefulWidget {
  const AutoScheduleDialog({
    super.key,
    required this.cubit,
    required this.calendarState,
    this.actorUserId,
  });

  final BookingCalendarCubit cubit;
  final BookingCalendarState calendarState;
  final int? actorUserId;

  @override
  State<AutoScheduleDialog> createState() => _AutoScheduleDialogState();
}

class _AutoScheduleDialogState extends State<AutoScheduleDialog> {
  // --- Tab 1: Recurring patient series ---
  int? _patientId;
  int? _providerId;
  int? _chairId;
  int? _serviceId;
  late DateTime _startDate;
  TimeOfDay _preferredTime = const TimeOfDay(hour: 11, minute: 0);
  int _durationMin = 30;
  int _sessionCount = 4;
  RecurrencePattern _recurrence = RecurrencePattern.weekly;
  int _customIntervalDays = 10;
  int _bufferMin = 0;
  bool _autoShiftOnConflict = true;
  final TextEditingController _notesCtrl = TextEditingController();

  bool _isGeneratingPreview = false;
  bool _isCommittingSeries = false;
  List<GeneratedSlotPreview> _previews = const [];
  String? _seriesError;

  // --- Tab 2: Weekly doctor shift template ---
  int? _shiftProviderId;
  int? _shiftChairId;
  final Set<int> _selectedDays = {
    DateTime.saturday,
    DateTime.sunday,
    DateTime.monday,
    DateTime.tuesday,
    DateTime.wednesday,
    DateTime.thursday,
  };
  TimeOfDay _shiftStart = const TimeOfDay(hour: 10, minute: 0);
  TimeOfDay _shiftEnd = const TimeOfDay(hour: 22, minute: 0);
  bool _hasBreak = true;
  TimeOfDay _breakStart = const TimeOfDay(hour: 15, minute: 0);
  TimeOfDay _breakEnd = const TimeOfDay(hour: 16, minute: 0);
  int _slotDurationMin = 30;
  bool _replaceExisting = true;
  bool _isApplyingShift = false;
  String? _shiftError;

  static const _orderedWeekdays = [
    DateTime.saturday,
    DateTime.sunday,
    DateTime.monday,
    DateTime.tuesday,
    DateTime.wednesday,
    DateTime.thursday,
    DateTime.friday,
  ];

  @override
  void initState() {
    super.initState();
    final st = widget.calendarState;
    final patients = st.patientsById.values.toList()
      ..sort((a, b) => a.nameAr.compareTo(b.nameAr));
    _patientId = patients.firstOrNull?.id;
    _providerId = st.selectedProviderId ?? st.providers.firstOrNull?.id;
    _chairId = st.chairs.firstOrNull?.id;
    _serviceId = st.services.firstOrNull?.id;
    _durationMin = st.services.firstOrNull?.defaultDurationMin ?? 30;
    _startDate = st.selectedDate;

    _shiftProviderId = _providerId;
    _shiftChairId = st.providers
            .where((p) => p.id == _shiftProviderId)
            .firstOrNull
            ?.defaultChairId ??
        st.chairs.firstOrNull?.id;
  }

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  int _toMinutes(TimeOfDay t) => t.hour * 60 + t.minute;

  String _fmtTime(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  String _fmtDateTime(DateTime d) =>
      '${ArabicLabels.dayOfWeek(d.weekday)} ${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _fmtClock(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  AutoSeriesRequest _buildSeriesRequest() {
    return AutoSeriesRequest(
      patientId: _patientId!,
      providerId: _providerId!,
      chairId: _chairId,
      serviceId: _serviceId,
      startDate: _startDate,
      preferredMinutesOfDay: _toMinutes(_preferredTime),
      durationMin: _durationMin,
      sessionCount: _sessionCount,
      recurrence: _recurrence,
      customIntervalDays: _customIntervalDays,
      bufferMin: _bufferMin,
      autoShiftOnConflict: _autoShiftOnConflict,
      notes: _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
      actorUserId: widget.actorUserId,
    );
  }

  Future<void> _generatePreview() async {
    if (_patientId == null || _providerId == null) {
      setState(() => _seriesError = 'يرجى اختيار المريض والطبيب أولاً');
      return;
    }
    setState(() {
      _isGeneratingPreview = true;
      _seriesError = null;
    });
    try {
      final result = await widget.cubit.previewAutoSeries(_buildSeriesRequest());
      if (!mounted) return;
      setState(() {
        _previews = result;
        _isGeneratingPreview = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isGeneratingPreview = false;
        _seriesError = e.toString();
      });
    }
  }

  Future<void> _commitSeries() async {
    if (_patientId == null || _providerId == null) return;
    setState(() {
      _isCommittingSeries = true;
      _seriesError = null;
    });
    try {
      await widget.cubit.commitAutoSeries(_buildSeriesRequest(), _previews);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isCommittingSeries = false;
        _seriesError = e.toString();
      });
    }
  }

  int _estimateWeeklySlots() {
    if (_selectedDays.isEmpty) return 0;
    final start = _toMinutes(_shiftStart);
    final end = _toMinutes(_shiftEnd);
    if (end <= start) return 0;
    final bStart = _toMinutes(_breakStart);
    final bEnd = _toMinutes(_breakEnd);
    final validBreak = _hasBreak && bEnd > bStart && bStart > start && bEnd < end;
    final perDay = validBreak
        ? ((bStart - start) ~/ _slotDurationMin) +
            ((end - bEnd) ~/ _slotDurationMin)
        : (end - start) ~/ _slotDurationMin;
    return perDay * _selectedDays.length;
  }

  Future<void> _applyShiftTemplate() async {
    if (_shiftProviderId == null || _selectedDays.isEmpty) {
      setState(() => _shiftError = 'اختر الطبيب وأيام العمل أولاً');
      return;
    }
    final start = _toMinutes(_shiftStart);
    final end = _toMinutes(_shiftEnd);
    if (end <= start) {
      setState(() => _shiftError = 'وقت نهاية الدوام يجب أن يكون بعد البداية');
      return;
    }

    setState(() {
      _isApplyingShift = true;
      _shiftError = null;
    });
    try {
      await widget.cubit.applyWeeklyShiftTemplate(
        ShiftTemplateRequest(
          providerId: _shiftProviderId!,
          chairId: _shiftChairId,
          daysOfWeek: _selectedDays.toList()..sort(),
          startTimeMinutes: start,
          endTimeMinutes: end,
          breakStartMinutes: _hasBreak ? _toMinutes(_breakStart) : null,
          breakEndMinutes: _hasBreak ? _toMinutes(_breakEnd) : null,
          replaceExisting: _replaceExisting,
        ),
        previewSlotDurationMin: _slotDurationMin,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isApplyingShift = false;
        _shiftError = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenH = MediaQuery.sizeOf(context).height;
    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: SizedBox(
        width: 780,
        height: (screenH * 0.85).clamp(440.0, 720.0),
        child: DefaultTabController(
          length: 2,
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                decoration: const BoxDecoration(
                  color: Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFCCFBF1),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.auto_awesome,
                            color: Color(0xFF0F766E),
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'التوليد التلقائي للمواعيد وجداول الأطباء',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                'توليد سلسلة جلسات متكررة بدون تعارض أو إنشاء شفتات أسبوعية تلقائياً',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(false),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const TabBar(
                      labelColor: Color(0xFF0F766E),
                      indicatorColor: Color(0xFF0F766E),
                      tabs: [
                        Tab(
                          icon: Icon(Icons.event_repeat, size: 18),
                          text: 'توليد سلسلة جلسات لمريض',
                        ),
                        Tab(
                          icon: Icon(Icons.schedule_rounded, size: 18),
                          text: 'توليد جدول شفتات الطبيب',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    _buildRecurringSeriesTab(),
                    _buildShiftTemplateTab(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRecurringSeriesTab() {
    final st = widget.calendarState;
    final patients = st.patientsById.values.toList()
      ..sort((a, b) => a.nameAr.compareTo(b.nameAr));
    final selectedCount =
        _previews.where((p) => p.selected && p.isAvailable).length;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_seriesError != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEE2E2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _seriesError!,
                        style: const TextStyle(color: Color(0xFFB91C1C)),
                      ),
                    ),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      SizedBox(
                        width: 240,
                        child: DropdownButtonFormField<int?>(
                          initialValue: _patientId,
                          isExpanded: true,
                          decoration:
                              const InputDecoration(labelText: 'المريض *'),
                          items: patients
                              .map(
                                (p) => DropdownMenuItem<int?>(
                                  value: p.id,
                                  child: Text('${p.nameAr} (${p.phone})'),
                                ),
                              )
                              .toList(),
                          onChanged: (v) => setState(() => _patientId = v),
                        ),
                      ),
                      SizedBox(
                        width: 220,
                        child: DropdownButtonFormField<int?>(
                          initialValue: _providerId,
                          isExpanded: true,
                          decoration:
                              const InputDecoration(labelText: 'الطبيب *'),
                          items: st.providers
                              .map(
                                (p) => DropdownMenuItem<int?>(
                                  value: p.id,
                                  child: Text(p.nameAr),
                                ),
                              )
                              .toList(),
                          onChanged: (v) => setState(() => _providerId = v),
                        ),
                      ),
                      SizedBox(
                        width: 220,
                        child: DropdownButtonFormField<int?>(
                          initialValue: _chairId,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'الكرسي'),
                          items: [
                            const DropdownMenuItem<int?>(
                              value: null,
                              child: Text('تلقائي حسب الشفت'),
                            ),
                            ...st.chairs.map(
                              (c) => DropdownMenuItem<int?>(
                                value: c.id,
                                child: Text(c.nameAr),
                              ),
                            ),
                          ],
                          onChanged: (v) => setState(() => _chairId = v),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 220,
                        child: DropdownButtonFormField<int?>(
                          initialValue: _serviceId,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'الخدمة'),
                          items: st.services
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
                            final srv = st.services
                                .where((s) => s.id == v)
                                .firstOrNull;
                            setState(() {
                              _serviceId = v;
                              if (srv != null) {
                                _durationMin = srv.defaultDurationMin;
                              }
                            });
                          },
                        ),
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.calendar_today, size: 16),
                        label: Text(
                          'تاريخ البداية: ${_startDate.year}-${_startDate.month.toString().padLeft(2, '0')}-${_startDate.day.toString().padLeft(2, '0')}',
                        ),
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _startDate,
                            firstDate: DateTime(2024),
                            lastDate: DateTime(2032),
                          );
                          if (picked != null) {
                            setState(() => _startDate = picked);
                          }
                        },
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.access_time, size: 16),
                        label:
                            Text('الوقت المفضل: ${_fmtTime(_preferredTime)}'),
                        onPressed: () async {
                          final picked = await showTimePicker(
                            context: context,
                            initialTime: _preferredTime,
                          );
                          if (picked != null) {
                            setState(() => _preferredTime = picked);
                          }
                        },
                      ),
                      SizedBox(
                        width: 165,
                        child: DropdownButtonFormField<int>(
                          initialValue: _durationMin,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'المدة'),
                          items: const [15, 20, 30, 45, 60, 90]
                              .map(
                                (d) => DropdownMenuItem(
                                  value: d,
                                  child: Text('$d دقيقة'),
                                ),
                              )
                              .toList(),
                          onChanged: (v) =>
                              setState(() => _durationMin = v ?? 30),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 190,
                        child: DropdownButtonFormField<RecurrencePattern>(
                          initialValue: _recurrence,
                          decoration:
                              const InputDecoration(labelText: 'نمط التكرار'),
                          items: const [
                            DropdownMenuItem(
                              value: RecurrencePattern.daily,
                              child: Text('يومياً'),
                            ),
                            DropdownMenuItem(
                              value: RecurrencePattern.weekly,
                              child: Text('أسبوعياً'),
                            ),
                            DropdownMenuItem(
                              value: RecurrencePattern.biweekly,
                              child: Text('كل أسبوعين'),
                            ),
                            DropdownMenuItem(
                              value: RecurrencePattern.monthly,
                              child: Text('شهرياً'),
                            ),
                            DropdownMenuItem(
                              value: RecurrencePattern.customDays,
                              child: Text('كل X أيام'),
                            ),
                          ],
                          onChanged: (v) => setState(
                            () => _recurrence = v ?? RecurrencePattern.weekly,
                          ),
                        ),
                      ),
                      if (_recurrence == RecurrencePattern.customDays)
                        SizedBox(
                          width: 120,
                          child: DropdownButtonFormField<int>(
                            initialValue: _customIntervalDays,
                            decoration:
                                const InputDecoration(labelText: 'كل كم يوم'),
                            items: const [2, 3, 4, 5, 10, 21]
                                .map(
                                  (d) => DropdownMenuItem(
                                    value: d,
                                    child: Text('$d أيام'),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) =>
                                setState(() => _customIntervalDays = v ?? 10),
                          ),
                        ),
                      SizedBox(
                        width: 160,
                        child: DropdownButtonFormField<int>(
                          initialValue: _sessionCount,
                          isExpanded: true,
                          decoration:
                              const InputDecoration(labelText: 'عدد الجلسات'),
                          items: List.generate(11, (i) => i + 2)
                              .map(
                                (c) => DropdownMenuItem(
                                  value: c,
                                  child: Text('$c جلسات'),
                                ),
                              )
                              .toList(),
                          onChanged: (v) =>
                              setState(() => _sessionCount = v ?? 4),
                        ),
                      ),
                      SizedBox(
                        width: 160,
                        child: DropdownButtonFormField<int>(
                          initialValue: _bufferMin,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'فاصل تعقيم/أمان',
                          ),
                          items: const [0, 5, 10, 15]
                              .map(
                                (b) => DropdownMenuItem(
                                  value: b,
                                  child: Text(b == 0 ? 'بدون' : '$b دقيقة'),
                                ),
                              )
                              .toList(),
                          onChanged: (v) => setState(() => _bufferMin = v ?? 0),
                        ),
                      ),
                      FilterChip(
                        selected: _autoShiftOnConflict,
                        label: const Text('ترحيل تلقائي عند التعارض'),
                        onSelected: (v) =>
                            setState(() => _autoShiftOnConflict = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _notesCtrl,
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'ملاحظات عامة للسلسلة (اختياري)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton.icon(
                        key: const ValueKey('auto_gen_preview_btn'),
                        onPressed:
                            _isGeneratingPreview ? null : _generatePreview,
                        icon: _isGeneratingPreview
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.preview_rounded, size: 18),
                        label: const Text('معاينة المواعيد المقترحة'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_previews.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: const Center(
                        child: Text(
                          'اضغط "معاينة المواعيد المقترحة" لفحص جداول الطبيب والكرسي واقتراح أنسب مواعيد خالية.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ),
                    )
                  else
                    Container(
                      decoration: BoxDecoration(
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _previews.length,
                        separatorBuilder: (_, _) =>
                            const Divider(height: 1, color: Color(0xFFF1F5F9)),
                        itemBuilder: (_, idx) {
                          final slot = _previews[idx];
                          final (badgeText, badgeColor) = switch (slot.status) {
                            GeneratedSlotStatus.exact => (
                                'مطابق ✓',
                                const Color(0xFF15803D)
                              ),
                            GeneratedSlotStatus.shifted => (
                                'معدّل لتفادي التعارض ⚡',
                                const Color(0xFFD97706)
                              ),
                            GeneratedSlotStatus.unavailable => (
                                'غير متاح ✕',
                                const Color(0xFFDC2626)
                              ),
                          };
                          return CheckboxListTile(
                            dense: true,
                            value: slot.isAvailable && slot.selected,
                            onChanged: !slot.isAvailable
                                ? null
                                : (v) {
                                    setState(() {
                                      final updated =
                                          List<GeneratedSlotPreview>.from(
                                        _previews,
                                      );
                                      updated[idx] =
                                          slot.copyWith(selected: v ?? false);
                                      _previews = updated;
                                    });
                                  },
                            title: Text(
                              slot.scheduledStartAt != null
                                  ? 'جلسة ${slot.sessionIndex}: ${_fmtDateTime(slot.scheduledStartAt!)}  •  ${_fmtClock(slot.scheduledStartAt!)} - ${_fmtClock(slot.scheduledEndAt!)}'
                                  : 'جلسة ${slot.sessionIndex}: ${_fmtDateTime(slot.requestedDate)}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Text(
                              slot.noteAr,
                              style: const TextStyle(fontSize: 11),
                            ),
                            secondary: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: badgeColor.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                badgeText,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: badgeColor,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
          const Divider(),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('إغلاق'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                key: const ValueKey('auto_gen_commit_btn'),
                onPressed: (selectedCount > 0 && !_isCommittingSeries)
                    ? _commitSeries
                    : null,
                icon: _isCommittingSeries
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.event_available_rounded, size: 18),
                label: Text('تأكيد وتوليد ($selectedCount) موعد'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildShiftTemplateTab() {
    final st = widget.calendarState;
    final weeklySlots = _estimateWeeklySlots();

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_shiftError != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEE2E2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _shiftError!,
                        style: const TextStyle(color: Color(0xFFB91C1C)),
                      ),
                    ),
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    children: [
                      SizedBox(
                        width: 260,
                        child: DropdownButtonFormField<int?>(
                          initialValue: _shiftProviderId,
                          isExpanded: true,
                          decoration:
                              const InputDecoration(labelText: 'الطبيب *'),
                          items: st.providers
                              .map(
                                (p) => DropdownMenuItem<int?>(
                                  value: p.id,
                                  child: Text(p.nameAr),
                                ),
                              )
                              .toList(),
                          onChanged: (v) => setState(() => _shiftProviderId = v),
                        ),
                      ),
                      SizedBox(
                        width: 220,
                        child: DropdownButtonFormField<int?>(
                          initialValue: _shiftChairId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'الكرسي الافتراضي',
                          ),
                          items: [
                            const DropdownMenuItem<int?>(
                              value: null,
                              child: Text('بدون كرسي ثابت'),
                            ),
                            ...st.chairs.map(
                              (c) => DropdownMenuItem<int?>(
                                value: c.id,
                                child: Text(c.nameAr),
                              ),
                            ),
                          ],
                          onChanged: (v) => setState(() => _shiftChairId = v),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'أيام العمل الأسبوعية:',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _orderedWeekdays.map((day) {
                      final selected = _selectedDays.contains(day);
                      return FilterChip(
                        selected: selected,
                        label: Text(ArabicLabels.dayOfWeek(day)),
                        onSelected: (v) {
                          setState(() {
                            if (v) {
                              _selectedDays.add(day);
                            } else {
                              _selectedDays.remove(day);
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        icon: const Icon(Icons.login_rounded, size: 16),
                        label: Text('بداية الدوام: ${_fmtTime(_shiftStart)}'),
                        onPressed: () async {
                          final picked = await showTimePicker(
                            context: context,
                            initialTime: _shiftStart,
                          );
                          if (picked != null) {
                            setState(() => _shiftStart = picked);
                          }
                        },
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.logout_rounded, size: 16),
                        label: Text('نهاية الدوام: ${_fmtTime(_shiftEnd)}'),
                        onPressed: () async {
                          final picked = await showTimePicker(
                            context: context,
                            initialTime: _shiftEnd,
                          );
                          if (picked != null) {
                            setState(() => _shiftEnd = picked);
                          }
                        },
                      ),
                      SizedBox(
                        width: 185,
                        child: DropdownButtonFormField<int>(
                          initialValue: _slotDurationMin,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'مدة الموعد القياسية',
                          ),
                          items: const [15, 20, 30, 45, 60]
                              .map(
                                (d) => DropdownMenuItem(
                                  value: d,
                                  child: Text('$d دقيقة'),
                                ),
                              )
                              .toList(),
                          onChanged: (v) =>
                              setState(() => _slotDurationMin = v ?? 30),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('إضافة فترة استراحة وسط اليوم (تقسيم الشفت)'),
                    value: _hasBreak,
                    onChanged: (v) => setState(() => _hasBreak = v),
                  ),
                  if (_hasBreak)
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        OutlinedButton.icon(
                          icon: const Icon(Icons.coffee_outlined, size: 16),
                          label: Text(
                            'بداية الاستراحة: ${_fmtTime(_breakStart)}',
                          ),
                          onPressed: () async {
                            final picked = await showTimePicker(
                              context: context,
                              initialTime: _breakStart,
                            );
                            if (picked != null) {
                              setState(() => _breakStart = picked);
                            }
                          },
                        ),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.coffee_rounded, size: 16),
                          label:
                              Text('نهاية الاستراحة: ${_fmtTime(_breakEnd)}'),
                          onPressed: () async {
                            final picked = await showTimePicker(
                              context: context,
                              initialTime: _breakEnd,
                            );
                            if (picked != null) {
                              setState(() => _breakEnd = picked);
                            }
                          },
                        ),
                      ],
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('استبدال جدول الشفتات السابق للأيام المحددة'),
                    value: _replaceExisting,
                    onChanged: (v) => setState(() => _replaceExisting = v),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0FDFA),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF99F6E4)),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.calculate_outlined,
                          color: Color(0xFF0F766E),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'ملخص التوليد: ${_selectedDays.length} أيام عمل • ${_hasBreak ? 'فترتان/يوم' : 'فترة متصلة/يوم'} • يولّد تلقائياً نحو $weeklySlots فترة حجز متاحة أسبوعياً.',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F766E),
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Divider(),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('إغلاق'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                key: const ValueKey('shift_gen_apply_btn'),
                onPressed: _isApplyingShift ? null : _applyShiftTemplate,
                icon: _isApplyingShift
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.save_alt_rounded, size: 18),
                label: const Text('تطبيق وتوليد جدول الطبيب'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
