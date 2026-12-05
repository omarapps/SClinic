import 'package:flutter/material.dart';

import '../../../core/utils/arabic_labels.dart';
import '../../../data/local/database.dart';
import '../../../domain/enums/sclinic_enums.dart';
import '../../../domain/services/slot_generator_service.dart';
import '../../../domain/usecases/book_appointment_usecase.dart';
import '../../../domain/usecases/reschedule_appointment_usecase.dart';
import '../../blocs/booking/booking_calendar_bloc.dart';

/// Rich Appointment Inspector & Quick-Action Dialog opened on clicking any
/// appointment card in Day or Week view.
class AppointmentDetailDialog extends StatefulWidget {
  const AppointmentDetailDialog({
    super.key,
    required this.appointment,
    required this.calendarState,
    required this.cubit,
    this.actorUserId,
    this.onOpenPatientProfile,
  });

  final Appointment appointment;
  final BookingCalendarState calendarState;
  final BookingCalendarCubit cubit;
  final int? actorUserId;
  final void Function(int patientId)? onOpenPatientProfile;

  @override
  State<AppointmentDetailDialog> createState() =>
      _AppointmentDetailDialogState();
}

class _AppointmentDetailDialogState extends State<AppointmentDetailDialog> {
  bool _showReschedule = false;
  late DateTime _rescheduleDate;
  List<AvailableSlot> _availableSlots = const [];
  bool _loadingSlots = false;
  bool _isBusy = false;
  final TextEditingController _cancelReasonCtrl =
      TextEditingController(text: 'إلغاء من جدول المواعيد');

  @override
  void initState() {
    super.initState();
    final start = widget.appointment.startAt;
    _rescheduleDate = DateTime(start.year, start.month, start.day);
  }

  @override
  void dispose() {
    _cancelReasonCtrl.dispose();
    super.dispose();
  }

  String _fmtClock(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  String _fmtDate(DateTime d) =>
      '${ArabicLabels.dayOfWeek(d.weekday)} ${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _loadSlotsForReschedule() async {
    setState(() => _loadingSlots = true);
    try {
      final slots = await widget.cubit.getAvailableSlots(
        date: _rescheduleDate,
        providerId: widget.appointment.providerId,
        chairId: widget.appointment.chairId,
        durationMin: widget.appointment.durationMin,
      );
      if (!mounted) return;
      setState(() {
        _availableSlots = slots;
        _loadingSlots = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingSlots = false);
    }
  }

  Future<void> _transition(AppointmentStatus toStatus) async {
    setState(() => _isBusy = true);
    await widget.cubit.transition(
      appointmentId: widget.appointment.id,
      toStatus: toStatus,
      actorUserId: widget.actorUserId,
    );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _rescheduleTo(AvailableSlot slot) async {
    setState(() => _isBusy = true);
    await widget.cubit.reschedule(
      RescheduleAppointmentInput(
        appointmentId: widget.appointment.id,
        newStartAt: slot.startAt,
        newChairId: slot.chairId ?? widget.appointment.chairId,
        actorUserId: widget.actorUserId,
      ),
    );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _bookAutoFollowUp(int daysAhead) async {
    setState(() => _isBusy = true);
    final appt = widget.appointment;
    final targetFrom = DateTime(
      appt.startAt.year,
      appt.startAt.month,
      appt.startAt.day,
      appt.startAt.hour,
      appt.startAt.minute,
    ).add(Duration(days: daysAhead));

    final slot = await widget.cubit.findEarliestSlot(
      fromDateTime: targetFrom,
      providerId: appt.providerId,
      chairId: appt.chairId,
      durationMin: appt.durationMin,
    );

    if (!mounted) return;
    if (slot == null) {
      setState(() => _isBusy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('لم يتم العثور على موعد متاح خلال 14 يوماً بعد التاريخ المستهدف'),
        ),
      );
      return;
    }

    await widget.cubit.book(
      BookAppointmentInput(
        patientId: appt.patientId,
        providerId: appt.providerId,
        chairId: slot.chairId ?? appt.chairId,
        serviceId: appt.serviceId,
        startAt: slot.startAt,
        durationMin: appt.durationMin,
        visitType: VisitType.followUp,
        followUpOfId: appt.id,
        notes: 'متابعة تلقائية (+$daysAhead يوم)',
        actorUserId: widget.actorUserId,
      ),
    );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _cancelAppt() async {
    setState(() => _isBusy = true);
    await widget.cubit.cancel(
      appointmentId: widget.appointment.id,
      reason: _cancelReasonCtrl.text.trim().isEmpty
          ? 'إلغاء من جدول المواعيد'
          : _cancelReasonCtrl.text.trim(),
      actorUserId: widget.actorUserId,
    );
    if (mounted) Navigator.of(context).pop();
  }

  ({String label, AppointmentStatus next})? _primaryNextAction(
    String currentStatus,
  ) {
    return switch (currentStatus) {
      'scheduled' => (
          label: 'تسجيل الوصول وإصدار رقم دور',
          next: AppointmentStatus.checkedIn,
        ),
      'confirmed' => (
          label: 'تسجيل الوصول وإصدار رقم دور',
          next: AppointmentStatus.checkedIn,
        ),
      'checked_in' => (
          label: 'بدء الجلسة الآن',
          next: AppointmentStatus.inProgress,
        ),
      'in_progress' => (
          label: 'إتمام الجلسة',
          next: AppointmentStatus.completed,
        ),
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final appt = widget.appointment;
    final st = widget.calendarState;
    final patient = st.patientsById[appt.patientId];
    final provider = st.providersById[appt.providerId];
    final chair = appt.chairId != null ? st.chairsById[appt.chairId!] : null;
    final service =
        appt.serviceId != null ? st.servicesById[appt.serviceId!] : null;
    final (statusLabel, statusColor) =
        ArabicLabels.appointmentStatusBadge(appt.status);
    final isUrgent = appt.priority == AppointmentPriority.urgent.dbValue;
    final primaryNext = _primaryNextAction(appt.status);

    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Header
                Row(
                  children: [
                    Container(
                      width: 10,
                      height: 44,
                      decoration: BoxDecoration(
                        color: statusColor,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  patient?.nameAr ?? 'مريض #${appt.patientId}',
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: statusColor.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  statusLabel,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: statusColor,
                                  ),
                                ),
                              ),
                              if (isUrgent) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEE2E2),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Text(
                                    'طارئ',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFFDC2626),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${patient?.phone ?? '-'}  •  ${_fmtDate(appt.startAt)}  •  ${_fmtClock(appt.startAt)} - ${_fmtClock(appt.endAt)} (${appt.durationMin} د)',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),

                const SizedBox(height: 12),

                // Metadata strip
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Wrap(
                    spacing: 16,
                    runSpacing: 8,
                    children: [
                      _infoItem(
                        Icons.medical_services_outlined,
                        'الطبيب: ${provider?.nameAr ?? '#${appt.providerId}'}',
                      ),
                      _infoItem(
                        Icons.chair_alt_outlined,
                        'الكرسي: ${chair?.nameAr ?? 'تلقائي'}',
                      ),
                      _infoItem(
                        Icons.design_services_outlined,
                        'الإجراء: ${service?.nameAr ?? ArabicLabels.visitType(appt.visitType)}',
                      ),
                    ],
                  ),
                ),

                if (appt.notes != null && appt.notes!.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFDE68A)),
                    ),
                    child: Text(
                      'ملاحظات: ${appt.notes!}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF92400E),
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 14),

                // Primary Next CTA + Profile Button
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (primaryNext != null)
                      FilledButton.icon(
                        onPressed:
                            _isBusy ? null : () => _transition(primaryNext.next),
                        icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                        label: Text(primaryNext.label),
                      ),
                    if (appt.status == 'scheduled')
                      OutlinedButton.icon(
                        onPressed: _isBusy
                            ? null
                            : () => _transition(AppointmentStatus.confirmed),
                        icon: const Icon(Icons.verified_outlined, size: 17),
                        label: const Text('تأكيد الحضور'),
                      ),
                    if (widget.onOpenPatientProfile != null)
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(context).pop();
                          widget.onOpenPatientProfile!(appt.patientId);
                        },
                        icon: const Icon(Icons.person_outline, size: 17),
                        label: const Text('فتح ملف المريض'),
                      ),
                    OutlinedButton.icon(
                      onPressed: () {
                        setState(() => _showReschedule = !_showReschedule);
                        if (_showReschedule && _availableSlots.isEmpty) {
                          _loadSlotsForReschedule();
                        }
                      },
                      icon: const Icon(Icons.schedule_send_outlined, size: 17),
                      label: Text(
                        _showReschedule ? 'إخفاء إعادة الجدولة' : 'نقل / إعادة جدولة',
                      ),
                    ),
                  ],
                ),

                // Live Slot Picker Reschedule Section
                if (_showReschedule) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0FDFA),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF99F6E4)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'اختر الموعد الجديد المتاح:',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 12.5,
                                color: Color(0xFF0F766E),
                              ),
                            ),
                            const Spacer(),
                            TextButton.icon(
                              icon: const Icon(Icons.calendar_month, size: 16),
                              label: Text(_fmtDate(_rescheduleDate)),
                              onPressed: () async {
                                final picked = await showDatePicker(
                                  context: context,
                                  initialDate: _rescheduleDate,
                                  firstDate: DateTime(2024),
                                  lastDate: DateTime(2032),
                                );
                                if (picked != null) {
                                  setState(() => _rescheduleDate = picked);
                                  _loadSlotsForReschedule();
                                }
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (_loadingSlots)
                          const Center(
                            child: Padding(
                              padding: EdgeInsets.all(8),
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        else if (_availableSlots.isEmpty)
                          const Text(
                            'لا توجد فترات خالية في هذا اليوم.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
                          )
                        else
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: _availableSlots.take(18).map((s) {
                              return ActionChip(
                                backgroundColor: Colors.white,
                                side: const BorderSide(
                                  color: Color(0xFF0D9488),
                                ),
                                label: Text(
                                  _fmtClock(s.startAt),
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF0F766E),
                                  ),
                                ),
                                onPressed:
                                    _isBusy ? null : () => _rescheduleTo(s),
                              );
                            }).toList(),
                          ),
                      ],
                    ),
                  ),
                ],

                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Divider(height: 1),
                ),

                // One-Click Auto Follow-Up Generator
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'حجز متابعة تلقائية (أقرب موعد متاح):',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF334155),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [7, 14, 30].map((days) {
                        return ActionChip(
                          avatar: const Icon(
                            Icons.event_repeat,
                            size: 15,
                            color: Color(0xFF0284C7),
                          ),
                          label: Text('متابعة بعد $days يوم'),
                          onPressed:
                              _isBusy ? null : () => _bookAutoFollowUp(days),
                        );
                      }).toList(),
                    ),
                  ],
                ),

                if (appt.status != 'cancelled' &&
                    appt.status != 'completed' &&
                    appt.status != 'no_show') ...[
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Divider(height: 1),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _cancelReasonCtrl,
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'سبب الإلغاء (عند الحاجة)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: _isBusy
                            ? null
                            : () => _transition(AppointmentStatus.noShow),
                        child: const Text('لم يحضر'),
                      ),
                      const SizedBox(width: 6),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFFDC2626),
                        ),
                        onPressed: _isBusy ? null : _cancelAppt,
                        child: const Text('إلغاء الموعد'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _infoItem(IconData icon, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: const Color(0xFF0F766E)),
        const SizedBox(width: 5),
        Text(
          text,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: Color(0xFF334155),
          ),
        ),
      ],
    );
  }
}
