import 'package:drift/drift.dart' show Value;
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

  /// SUE-A3C6: dispense via a visible dialog (quantity + confirmation +
  /// success/error feedback) instead of a silent inline issue.
  Future<void> _issueDialog(ConsumableItem item) async {
    final qtyCtrl = TextEditingController(text: '1');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('صرف: ${item.nameAr}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('الرصيد الحالي: ${item.stockOnHand} ${item.unitName}'),
            const SizedBox(height: 10),
            TextField(
              controller: qtyCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'الكمية المصرَف بها *'),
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
            child: const Text('تأكيد الصرف'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
    if (qty <= 0 || qty > item.stockOnHand) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('الكمية يجب أن تكون بين ١ و ${item.stockOnHand}'),
          backgroundColor: Colors.red.shade700,
        ),
      );
      return;
    }
    try {
      await widget.issueConsumable(
        itemId: item.id,
        quantity: qty,
        issuedByUserId: widget.actorUserId,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تم صرف $qty ${item.unitName} من ${item.nameAr}')),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red.shade700),
      );
    }
  }

  /// SUE-E710: edit name/unit/prices and adjust stock, with feedback.
  Future<void> _editItemDialog(ConsumableItem item) async {
    final nameCtrl = TextEditingController(text: item.nameAr);
    final unitCtrl = TextEditingController(text: item.unitName);
    final costCtrl = TextEditingController(text: (item.costPriceMinor ~/ 100).toString());
    final saleCtrl = TextEditingController(text: (item.salePriceMinor ~/ 100).toString());
    final stockCtrl = TextEditingController(text: item.stockOnHand.toString());
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('تعديل: ${item.nameAr}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'الاسم *'),
              ),
              TextField(
                controller: unitCtrl,
                decoration: const InputDecoration(labelText: 'الوحدة'),
              ),
              TextField(
                controller: costCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'التكلفة (ج.م)'),
              ),
              TextField(
                controller: saleCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'سعر البيع (ج.م)'),
              ),
              TextField(
                controller: stockCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'الرصيد'),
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
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final name = nameCtrl.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('الاسم مطلوب'),
          backgroundColor: Colors.red.shade700,
        ),
      );
      return;
    }
    try {
      await widget.treasuryDao.updateConsumableItem(
        item.id,
        ConsumableItemsCompanion(
          nameAr: Value(name),
          unitName: Value(unitCtrl.text.trim().isEmpty ? item.unitName : unitCtrl.text.trim()),
          costPriceMinor: Value((int.tryParse(costCtrl.text.trim()) ?? item.costPriceMinor ~/ 100) * 100),
          salePriceMinor: Value((int.tryParse(saleCtrl.text.trim()) ?? item.salePriceMinor ~/ 100) * 100),
          stockOnHand: Value(int.tryParse(stockCtrl.text.trim()) ?? item.stockOnHand),
        ),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تم حفظ تعديلات ${item.nameAr}')),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red.shade700),
      );
    }
  }

  /// SUE-E710: delete only zero-stock items, with confirmation.
  Future<void> _confirmDelete(ConsumableItem item) async {
    if (item.stockOnHand > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('لا يمكن حذف ${item.nameAr}: الرصيد ${item.stockOnHand} — صفّر الرصيد أولاً'),
          backgroundColor: Colors.red.shade700,
        ),
      );
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تأكيد الحذف'),
        content: Text('حذف "${item.nameAr}" نهائياً من القائمة؟'),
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
    if (ok != true || !mounted) return;
    try {
      await widget.treasuryDao.softDeleteConsumableItem(item.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تم حذف ${item.nameAr}')),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red.shade700),
      );
    }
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
                      'الرصيد: ${item.stockOnHand} ${item.unitName} • تكلفة: ${ArabicLabels.egp(item.costPriceMinor)}'
                      '${item.stockOnHand <= 0 ? ' — الرصيد صفر: أضف كمية من "تعديل" أولاً' : ''}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        OutlinedButton(
                          onPressed: item.stockOnHand > 0
                              ? () => _issueDialog(item)
                              : null,
                          child: const Text('صرف…'),
                        ),
                        PopupMenuButton<String>(
                          onSelected: (action) {
                            if (action == 'edit') _editItemDialog(item);
                            if (action == 'delete') _confirmDelete(item);
                          },
                          itemBuilder: (ctx) => const [
                            PopupMenuItem(value: 'edit', child: Text('تعديل / تعديل الرصيد')),
                            PopupMenuItem(value: 'delete', child: Text('حذف')),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
