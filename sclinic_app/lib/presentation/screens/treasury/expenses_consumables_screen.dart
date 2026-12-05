import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/utils/arabic_labels.dart';
import '../../../data/local/daos/treasury_dao.dart';
import '../../../data/local/database.dart';
import '../../../domain/enums/sclinic_enums.dart';
import '../../../domain/usecases/treasury_usecases.dart';

class ExpensesConsumablesScreen extends StatefulWidget {
  const ExpensesConsumablesScreen({
    super.key,
    required this.treasuryDao,
    required this.recordExpense,
    required this.issueConsumable,
    required this.actorUserId,
  });

  final TreasuryDao treasuryDao;
  final RecordExpenseUseCase recordExpense;
  final IssueConsumableUseCase issueConsumable;
  final int actorUserId;

  @override
  State<ExpensesConsumablesScreen> createState() =>
      _ExpensesConsumablesScreenState();
}

class _ExpensesConsumablesScreenState extends State<ExpensesConsumablesScreen> {
  List<ConsumableItem> _items = const [];
  bool _loading = true;
  static const _uuid = Uuid();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final items = await widget.treasuryDao.listConsumables();
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  Future<void> _expenseDialog() async {
    final amtCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    var category = TransactionCategory.clinicExpense;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('تسجيل مصروف عيادة / معمل'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<TransactionCategory>(
                initialValue: category,
                decoration: const InputDecoration(labelText: 'التصنيف'),
                items: const [
                  DropdownMenuItem(
                    value: TransactionCategory.clinicExpense,
                    child: Text('مصروف تشغيلي للعيادة'),
                  ),
                  DropdownMenuItem(
                    value: TransactionCategory.labFee,
                    child: Text('سداد معمل أسنان'),
                  ),
                ],
                onChanged: (v) => setDlg(() => category = v ?? category),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: amtCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'المبلغ (ج.م) *'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(labelText: 'البيان / الملاحظات'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('تسجيل'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final egp = int.tryParse(amtCtrl.text.trim()) ?? 0;
      await widget.recordExpense(
        actorUserId: widget.actorUserId,
        amountMinor: egp * 100,
        category: category,
        notes: notesCtrl.text.trim(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تسجيل المصروف بنجاح')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red.shade700),
      );
    }
  }

  Future<void> _addConsumableDialog() async {
    final nameCtrl = TextEditingController();
    final stockCtrl = TextEditingController(text: '20');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إضافة مستلزم طبي'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'اسم المستلزم *'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: stockCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'الرصيد الافتتاحي'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('إضافة'),
          ),
        ],
      ),
    );
    if (ok != true || nameCtrl.text.trim().isEmpty) return;
    await widget.treasuryDao.insertConsumableItem(
      ConsumableItemsCompanion.insert(
        uuid: _uuid.v4(),
        barcode: 'CON-${DateTime.now().millisecondsSinceEpoch}',
        nameAr: nameCtrl.text.trim(),
      ),
    );
    final list = await widget.treasuryDao.listConsumables();
    final added = list.last;
    await widget.treasuryDao.adjustConsumableStock(
      added.id,
      int.tryParse(stockCtrl.text.trim()) ?? 0,
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('المصروفات ومعامل الأسنان والمستهلكات'),
        actions: [
          OutlinedButton.icon(
            onPressed: _addConsumableDialog,
            icon: const Icon(Icons.inventory_2_outlined),
            label: const Text('إضافة مستلزم'),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: _expenseDialog,
            icon: const Icon(Icons.receipt_long),
            label: const Text('تسجيل مصروف / معمل'),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (ctx, i) {
                final item = _items[i];
                return Card(
                  child: ListTile(
                    title: Text(item.nameAr),
                    subtitle: Text(
                      'الرصيد: ${item.stockOnHand} ${item.unitName} • تكلفة: ${ArabicLabels.egp(item.costPriceMinor)}',
                    ),
                    trailing: OutlinedButton(
                      onPressed: item.stockOnHand > 0
                          ? () async {
                              await widget.issueConsumable(
                                itemId: item.id,
                                quantity: 1,
                                issuedByUserId: widget.actorUserId,
                              );
                              await _load();
                            }
                          : null,
                      child: const Text('صرف 1'),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
