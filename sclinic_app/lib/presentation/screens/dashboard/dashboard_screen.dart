import 'package:flutter/material.dart';

import '../../../core/utils/arabic_labels.dart';
import '../../../data/local/daos/booking_dao.dart';
import '../../../data/local/daos/clinic_setup_dao.dart';
import '../../../data/local/daos/clinical_dao.dart';
import '../../../data/local/daos/treasury_dao.dart';
import '../../../domain/enums/sclinic_enums.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.bookingDao,
    required this.clinicalDao,
    required this.setupDao,
    required this.treasuryDao,
    required this.onNavigate,
  });

  final BookingDao bookingDao;
  final ClinicalDao clinicalDao;
  final ClinicSetupDao setupDao;
  final TreasuryDao treasuryDao;
  final void Function(String route) onNavigate;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int _todayAppts = 0;
  int _waitingQueue = 0;
  int _noShows = 0;
  int _todayRevenueMinor = 0;
  int _totalPatients = 0;
  int _dueRecalls = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final now = DateTime.now();
    final dayStart = DateTime(now.year, now.month, now.day);
    final dayEnd = dayStart.add(const Duration(days: 1));
    final appts = await widget.bookingDao.listAppointmentsBetween(
      from: dayStart,
      to: dayEnd,
    );
    final visits = await widget.bookingDao.listVisitsForDate(now);
    final pats = await widget.clinicalDao.listPatients();
    final recalls = await widget.bookingDao.listDueRecalls();
    final shifts = await widget.treasuryDao.listRecentShifts(limit: 10);
    var rev = 0;
    for (final s in shifts) {
      if (s.openedAt.isAfter(dayStart)) {
        final txs = await widget.treasuryDao.listTransactionsForShift(s.id);
        for (final t in txs) {
          if (!t.isVoided && t.direction == TransactionDirection.inflow.dbValue) {
            rev += t.netAmountMinor;
          }
        }
      }
    }

    if (!mounted) return;
    setState(() {
      _todayAppts = appts.length;
      _noShows =
          appts.where((a) => a.status == AppointmentStatus.noShow.dbValue).length;
      _waitingQueue =
          visits.where((v) => v.status == VisitStatus.waiting.dbValue).length;
      _todayRevenueMinor = rev;
      _totalPatients = pats.length;
      _dueRecalls = recalls.length;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('لوحة قيادة عيادة الأسنان'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _kpiCard('مواعيد اليوم', '$_todayAppts', Icons.calendar_today, Color(0xFF4338CA)),
                    _kpiCard('طابور الانتظار', '$_waitingQueue', Icons.people_alt, Colors.amber.shade800),
                    _kpiCard('إيراد اليوم', ArabicLabels.egp(_todayRevenueMinor), Icons.payments, Colors.green.shade700),
                    _kpiCard('لم يحضر (No-Show)', '$_noShows', Icons.event_busy, Colors.red.shade700),
                    _kpiCard('إجمالي المرضى', '$_totalPatients', Icons.folder_shared, Colors.blue.shade700),
                    _kpiCard('متابعات مستحقة', '$_dueRecalls', Icons.notifications_active, Colors.purple.shade700),
                  ],
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    FilledButton.icon(
                      onPressed: () => widget.onNavigate('/calendar'),
                      icon: const Icon(Icons.calendar_month),
                      label: const Text('جدول المواعيد'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onNavigate('/queue'),
                      icon: const Icon(Icons.queue),
                      label: const Text('طابور الانتظار'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onNavigate('/patients'),
                      icon: const Icon(Icons.person_search),
                      label: const Text('المرضى والأودونتوجرام'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => widget.onNavigate('/reminders'),
                      icon: const Icon(Icons.mark_chat_unread),
                      label: const Text('تذكيرات AnswerMachine'),
                    ),
                  ],
                ),
              ],
            ),
    );
  }

  Widget _kpiCard(String title, String val, IconData icon, Color color) {
    return SizedBox(
      width: 240,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: color.withValues(alpha: 0.14),
                child: Icon(icon, color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 12, color: Colors.black54)),
                    Text(val, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
