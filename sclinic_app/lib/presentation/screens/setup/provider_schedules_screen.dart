import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../data/local/daos/clinic_setup_dao.dart';
import '../../../data/local/database.dart';

/// SUE-5F09 — dedicated provider work-schedules page: view, add and remove
/// weekly work periods per doctor (data seeded since onboarding, previously
/// with no UI).
class ProviderSchedulesScreen extends StatefulWidget {
  const ProviderSchedulesScreen({super.key, required this.setupDao});

  final ClinicSetupDao setupDao;

  @override
  State<ProviderSchedulesScreen> createState() =>
      _ProviderSchedulesScreenState();
}

class _ProviderSchedulesScreenState extends State<ProviderSchedulesScreen> {
  static const _uuid = Uuid();

  static const _dayNames = <int, String>{
    1: 'الاثنين',
    2: 'الثلاثاء',
    3: 'الأربعاء',
    4: 'الخميس',
    5: 'الجمعة',
    6: 'السبت',
    7: 'الأحد',
  };

  List<Provider> _providers = const [];
  int? _selectedProviderId;
  List<ProviderSchedule> _schedules = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final provs = await widget.setupDao.listActiveProviders();
    if (!mounted) return;
    final selected = (_selectedProviderId != null &&
            provs.any((p) => p.id == _selectedProviderId))
        ? _selectedProviderId
        : provs.firstOrNull?.id;
    setState(() => _providers = provs);
    if (selected != null) {
      await _loadSchedules(selected);
    } else if (mounted) {
      setState(() {
        _schedules = const [];
        _loading = false;
      });
    }
  }

  Future<void> _loadSchedules(int providerId) async {
    setState(() => _loading = true);
    final rows = await widget.setupDao.getSchedulesForProvider(providerId);
    rows.sort((a, b) {
      final byDay = a.dayOfWeek.compareTo(b.dayOfWeek);
      return byDay != 0 ? byDay : a.startTimeMinutes.compareTo(b.startTimeMinutes);
    });
    if (!mounted) return;
    setState(() {
      _selectedProviderId = providerId;
      _schedules = rows;
      _loading = false;
    });
  }

  static String _fmt(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

  Future<void> _addPeriodDialog() async {
    if (_selectedProviderId == null) return;
    var day = 6; // Saturday — first working day in the Egyptian week
    TimeOfDay start = const TimeOfDay(hour: 10, minute: 0);
    TimeOfDay end = const TimeOfDay(hour: 22, minute: 0);

    Future<TimeOfDay?> pick(TimeOfDay initial) => showTimePicker(
          context: context,
          initialTime: initial,
          builder: (ctx, child) => Directionality(
            textDirection: TextDirection.rtl,
            child: child!,
          ),
        );

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('إضافة فترة عمل أسبوعية'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int>(
                  initialValue: day,
                  decoration: const InputDecoration(labelText: 'اليوم'),
                  items: _dayNames.entries
                      .map((e) => DropdownMenuItem(
                            value: e.key,
                            child: Text(e.value),
                          ))
                      .toList(),
                  onChanged: (v) => setDlg(() => day = v ?? day),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () async {
                          final t = await pick(start);
                          if (t != null) setDlg(() => start = t);
                        },
                        child: InputDecorator(
                          decoration:
                              const InputDecoration(labelText: 'من الساعة'),
                          child: Text(start.format(ctx)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: InkWell(
                        onTap: () async {
                          final t = await pick(end);
                          if (t != null) setDlg(() => end = t);
                        },
                        child: InputDecorator(
                          decoration:
                              const InputDecoration(labelText: 'إلى الساعة'),
                          child: Text(end.format(ctx)),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ الفترة'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final startMin = start.hour * 60 + start.minute;
    final endMin = end.hour * 60 + end.minute;
    if (endMin <= startMin) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('وقت النهاية يجب أن يكون بعد وقت البداية'),
          backgroundColor: Colors.red.shade700,
        ),
      );
      return;
    }
    try {
      await widget.setupDao.insertSchedule(
        ProviderSchedulesCompanion.insert(
          uuid: _uuid.v4(),
          providerId: _selectedProviderId!,
          dayOfWeek: day,
          startTimeMinutes: startMin,
          endTimeMinutes: endMin,
        ),
      );
      await _loadSchedules(_selectedProviderId!);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString()),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  Future<void> _confirmDelete(ProviderSchedule s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف فترة العمل'),
        content: Text(
          'حذف فترة ${_dayNames[s.dayOfWeek]} من ${_fmt(s.startTimeMinutes)} '
          'إلى ${_fmt(s.endTimeMinutes)}؟ لن يتمكن المرضى من الحجز فيها.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok != true || _selectedProviderId == null) return;
    await widget.setupDao.deleteSchedule(s.id);
    await _loadSchedules(_selectedProviderId!);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('جداول عمل الأطباء'),
        actions: [
          if (_selectedProviderId != null)
            FilledButton.icon(
              onPressed: _addPeriodDialog,
              icon: const Icon(Icons.add),
              label: const Text('إضافة فترة عمل'),
            ),
          const SizedBox(width: 16),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _providers.isEmpty
              ? const Center(child: Text('لا يوجد أطباء — أضف طبيباً أولاً'))
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: DropdownButtonFormField<int>(
                        initialValue: _selectedProviderId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'الطبيب',
                          prefixIcon: Icon(Icons.badge_outlined),
                        ),
                        items: _providers
                            .map(
                              (p) => DropdownMenuItem(
                                value: p.id,
                                child: Text(p.nameAr),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) _loadSchedules(v);
                        },
                      ),
                    ),
                    Expanded(
                      child: _schedules.isEmpty
                          ? Center(
                              child: Text(
                                'لا توجد فترات عمل لهذا الطبيب — '
                                'أضف فترة لتمكين الحجز في التقويم',
                                textAlign: TextAlign.center,
                              ),
                            )
                          : ListView.separated(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 16),
                              itemCount: _schedules.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (ctx, i) {
                                final s = _schedules[i];
                                return Card(
                                  child: ListTile(
                                    leading: const Icon(Icons.schedule),
                                    title: Text(
                                      '${_dayNames[s.dayOfWeek] ?? s.dayOfWeek} — '
                                      '${_fmt(s.startTimeMinutes)} إلى ${_fmt(s.endTimeMinutes)}',
                                    ),
                                    subtitle: Text(
                                      'المدة: ${s.endTimeMinutes - s.startTimeMinutes} دقيقة'
                                      '${s.chairId != null ? ' • كرسي #${s.chairId}' : ''}',
                                    ),
                                    trailing: IconButton(
                                      tooltip: 'حذف الفترة',
                                      icon: Icon(
                                        Icons.delete_outline,
                                        color: Colors.red.shade700,
                                      ),
                                      onPressed: () => _confirmDelete(s),
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
    );
  }
}
