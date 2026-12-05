import 'package:flutter/material.dart';

import '../../../core/utils/arabic_labels.dart';
import '../../../data/local/daos/treasury_dao.dart';
import '../../../data/local/database.dart';
import '../../../domain/usecases/close_shift_usecase.dart';
import '../../../domain/usecases/open_shift_usecase.dart';

class ShiftsCashboxScreen extends StatefulWidget {
  const ShiftsCashboxScreen({
    super.key,
    required this.treasuryDao,
    required this.openShift,
    required this.closeShift,
    required this.actorUserId,
  });

  final TreasuryDao treasuryDao;
  final OpenShiftUseCase openShift;
  final CloseShiftUseCase closeShift;
  final int actorUserId;

  @override
  State<ShiftsCashboxScreen> createState() => _ShiftsCashboxScreenState();
}

class _ShiftsCashboxScreenState extends State<ShiftsCashboxScreen> {
  Shift? _openShift;
  List<Shift> _recentShifts = const [];
  List<Cashbox> _cashboxes = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final open = await widget.treasuryDao.getOpenShiftForUser(widget.actorUserId);
    final recent = await widget.treasuryDao.listRecentShifts();
    final boxes = await widget.treasuryDao.listCashboxes();
    if (!mounted) return;
    setState(() {
      _openShift = open;
      _recentShifts = recent;
      _cashboxes = boxes;
      _loading = false;
    });
  }

  Future<void> _openShiftDialog() async {
    final user = await widget.treasuryDao.getUserById(widget.actorUserId);
    if (!mounted) return;
    int? cashboxId = user?.assignedCashboxId ?? _cashboxes.firstOrNull?.id;
    final openCtrl = TextEditingController(text: '0');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('فتح وردية جديدة'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int?>(
                  initialValue: cashboxId,
                  decoration: const InputDecoration(labelText: 'الخزينة'),
                  items: _cashboxes
                      .map(
                        (c) => DropdownMenuItem<int?>(
                          value: c.id,
                          child: Text('${c.name} (${c.code})'),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setDlg(() => cashboxId = v),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: openCtrl,
                  keyboardType: TextInputType.number,
                  decoration:
                      const InputDecoration(labelText: 'الرصيد النقدي الافتتاحي (ج.م)'),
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
              child: const Text('فتح الوردية'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || cashboxId == null || !mounted) return;
    try {
      final egp = int.tryParse(openCtrl.text.trim()) ?? 0;
      await widget.openShift(
        actorUserId: widget.actorUserId,
        cashboxId: cashboxId!,
        openingCashMinor: egp * 100,
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red.shade700),
      );
    }
  }

  Future<void> _blindZReportDialog(Shift shift) async {
    final countedCtrl = TextEditingController();
    final notesCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إغلاق الوردية — الجرد الأعمى (Blind Z-Report)'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'أدخل النقدية الفعلية الموجودة بالدرج الآن (يتم إظهار الفارق بعد الإغلاق):',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: countedCtrl,
                keyboardType: TextInputType.number,
                decoration:
                    const InputDecoration(labelText: 'النقدية المعدودة (ج.م) *'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(labelText: 'ملاحظات الإغلاق'),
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
            child: const Text('اعتماد الإغلاق'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final countedEgp = int.tryParse(countedCtrl.text.trim()) ?? 0;
    final res = await widget.closeShift(
      actorUserId: widget.actorUserId,
      shiftId: shift.id,
      countedCashMinor: countedEgp * 100,
      closingNotes: notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
    );
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ملخص تقرير Z-Report'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('الافتتاحي: ${ArabicLabels.egp(res.openingCashMinor)}'),
            Text('نقدي داخل: ${ArabicLabels.egp(res.totalCashInMinor)}'),
            Text('بطاقة: ${ArabicLabels.egp(res.totalCardInMinor)}'),
            Text('محفظة: ${ArabicLabels.egp(res.totalWalletInMinor)}'),
            Text('مصروفات: ${ArabicLabels.egp(res.totalExpensesOutMinor)}'),
            Text('صرف أطباء: ${ArabicLabels.egp(res.totalDoctorPayoutsOutMinor)}'),
            const Divider(),
            Text('المتوقع بالدرج: ${ArabicLabels.egp(res.expectedCashMinor)}'),
            Text('المعدود فعلياً: ${ArabicLabels.egp(res.countedCashMinor)}'),
            Text(
              'العجز / الزيادة: ${ArabicLabels.egp(res.discrepancyMinor)}',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: res.discrepancyMinor == 0 ? Colors.green : Colors.red,
              ),
            ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('حسناً'),
          ),
        ],
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('الورديات وتقارير الإغلاق (Z-Report)'),
        actions: [
          if (_openShift == null)
            FilledButton.icon(
              onPressed: _openShiftDialog,
              icon: const Icon(Icons.lock_open),
              label: const Text('فتح وردية'),
            )
          else
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
              onPressed: () => _blindZReportDialog(_openShift!),
              icon: const Icon(Icons.lock),
              label: const Text('إغلاق الوردية (Z-Report)'),
            ),
          const SizedBox(width: 16),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _recentShifts.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (ctx, i) {
                final s = _recentShifts[i];
                return Card(
                  child: ListTile(
                    title: Text(
                      'وردية #${s.id} — ${ArabicLabels.shiftStatus(s.status)}',
                    ),
                    subtitle: Text(
                      'افتتاحي: ${ArabicLabels.egp(s.openingCashMinor)}'
                      '${s.countedCashMinor != null ? ' • معدود: ${ArabicLabels.egp(s.countedCashMinor!)} • فارق: ${ArabicLabels.egp(s.discrepancyMinor ?? 0)}' : ''}',
                    ),
                  ),
                );
              },
            ),
    );
  }
}
