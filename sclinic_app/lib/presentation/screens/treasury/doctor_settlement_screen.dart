import 'package:flutter/material.dart';

import '../../../core/utils/arabic_labels.dart';
import '../../../data/local/daos/clinic_setup_dao.dart';
import '../../../data/local/daos/treasury_dao.dart';
import '../../../data/local/database.dart';
import '../../../domain/enums/sclinic_enums.dart';
import '../../../domain/usecases/treasury_usecases.dart';

class DoctorSettlementScreen extends StatefulWidget {
  const DoctorSettlementScreen({
    super.key,
    required this.setupDao,
    required this.treasuryDao,
    required this.settleDoctor,
    required this.actorUserId,
  });

  final ClinicSetupDao setupDao;
  final TreasuryDao treasuryDao;
  final SettleDoctorUseCase settleDoctor;
  final int actorUserId;

  @override
  State<DoctorSettlementScreen> createState() => _DoctorSettlementScreenState();
}

class _DoctorSettlementScreenState extends State<DoctorSettlementScreen> {
  List<Provider> _providers = const [];
  List<DoctorSettlement> _settlements = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final provs = await widget.setupDao.listActiveProviders();
    final stls = await widget.treasuryDao.listDoctorSettlements();
    if (!mounted) return;
    setState(() {
      _providers = provs;
      _settlements = stls;
      _loading = false;
    });
  }

  Future<void> _settleDialog(Provider doc) async {
    final amountCtrl = TextEditingController(
      text: (doc.accruedBalanceMinor ~/ 100).toString(),
    );
    var method = PaymentMethod.cash;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text('تسوية مستحقات ${doc.nameAr}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('المستحق المتاح: ${ArabicLabels.egp(doc.accruedBalanceMinor)}'),
              const SizedBox(height: 12),
              TextField(
                controller: amountCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'المبلغ المصروف الآن (ج.م)'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<PaymentMethod>(
                initialValue: method,
                decoration: const InputDecoration(labelText: 'طريقة الصرف'),
                items: PaymentMethod.values
                    .map(
                      (m) => DropdownMenuItem(
                        value: m,
                        child: Text(ArabicLabels.paymentMethod(m.dbValue)),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setDlg(() => method = v ?? method),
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
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final egp = int.tryParse(amountCtrl.text.trim()) ?? 0;
      await widget.settleDoctor(
        actorUserId: widget.actorUserId,
        providerId: doc.id,
        paidNowMinor: egp * 100,
        periodFrom: DateTime.now().subtract(const Duration(days: 30)),
        periodTo: DateTime.now(),
        paymentMethod: method,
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
      appBar: AppBar(title: const Text('تسويات وحسابات الأطباء')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'أرصدة الأطباء المستحقة',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                ..._providers.map(
                  (d) => Card(
                    child: ListTile(
                      title: Text(d.nameAr),
                      subtitle: Text(ArabicLabels.commissionType(d.commissionType)),
                      trailing: Wrap(
                        spacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            ArabicLabels.egp(d.accruedBalanceMinor),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          FilledButton(
                            onPressed: d.accruedBalanceMinor > 0
                                ? () => _settleDialog(d)
                                : null,
                            child: const Text('صرف تسوية'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const Divider(height: 32),
                const Text(
                  'سجل التسويات السابقة',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                ..._settlements.map(
                  (s) => Card(
                    child: ListTile(
                      title: Text(s.settlementNumber),
                      subtitle: Text(
                        'المدفوع: ${ArabicLabels.egp(s.paidNowMinor)} • المرحّل: ${ArabicLabels.egp(s.carryoverBalanceMinor)}',
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
