import 'package:flutter/material.dart';

import '../../../core/printing/clinic_pdf_generators.dart';
import '../../../core/printing/print_config_service.dart';
import '../../../core/printing/universal_print_service.dart';
import '../../../core/utils/arabic_labels.dart';
import '../../../data/local/daos/clinic_setup_dao.dart';
import '../../../data/local/daos/clinical_dao.dart';
import '../../../data/local/daos/treasury_dao.dart';
import '../../../data/local/database.dart';
import '../../../domain/enums/sclinic_enums.dart';
import '../../../domain/usecases/treasury_usecases.dart';

class CashierBillingScreen extends StatefulWidget {
  const CashierBillingScreen({
    super.key,
    required this.treasuryDao,
    required this.clinicalDao,
    required this.setupDao,
    required this.recordPayment,
    required this.voidTransaction,
    required this.printService,
    required this.pdfGenerators,
    required this.actorUserId,
  });

  final TreasuryDao treasuryDao;
  final ClinicalDao clinicalDao;
  final ClinicSetupDao setupDao;
  final RecordPaymentUseCase recordPayment;
  final VoidTransactionUseCase voidTransaction;
  final UniversalPrintService printService;
  final ClinicPdfGenerators pdfGenerators;
  final int actorUserId;

  @override
  State<CashierBillingScreen> createState() => _CashierBillingScreenState();
}

class _CashierBillingScreenState extends State<CashierBillingScreen> {
  Shift? _openShift;
  List<ClinicTransaction> _shiftTxs = const [];
  List<Patient> _patients = const [];
  List<Provider> _providers = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final shift = await widget.treasuryDao.getOpenShiftForUser(widget.actorUserId);
    final txs = shift != null
        ? await widget.treasuryDao.listTransactionsForShift(shift.id)
        : <ClinicTransaction>[];
    final pats = await widget.clinicalDao.listPatients();
    final provs = await widget.setupDao.listActiveProviders();
    if (!mounted) return;
    setState(() {
      _openShift = shift;
      _shiftTxs = txs;
      _patients = pats;
      _providers = provs;
      _loading = false;
    });
  }

  Future<void> _takePaymentDialog() async {
    if (_patients.isEmpty) return;
    int patientId = _patients.first.id;
    int? providerId = _providers.firstOrNull?.id;
    var method = PaymentMethod.cash;
    var category = TransactionCategory.patientPayment;
    final grossCtrl = TextEditingController(text: '300');
    final discCtrl = TextEditingController(text: '0');
    final labCtrl = TextEditingController(text: '0');
    final notesCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('تحصيل دفعة من مريض'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<int>(
                    initialValue: patientId,
                    decoration: const InputDecoration(labelText: 'المريض *'),
                    items: _patients
                        .map(
                          (p) => DropdownMenuItem(
                            value: p.id,
                            child: Text(
                              '${p.nameAr} (متبقي: ${ArabicLabels.egp(p.balanceMinor)})',
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setDlg(() => patientId = v ?? patientId),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int?>(
                    initialValue: providerId,
                    decoration: const InputDecoration(labelText: 'الطبيب'),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('إيراد عام للعيادة'),
                      ),
                      ..._providers.map(
                        (d) => DropdownMenuItem<int?>(
                          value: d.id,
                          child: Text(d.nameAr),
                        ),
                      ),
                    ],
                    onChanged: (v) => setDlg(() => providerId = v),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<TransactionCategory>(
                          initialValue: category,
                          decoration: const InputDecoration(labelText: 'البند'),
                          items: const [
                            DropdownMenuItem(
                              value: TransactionCategory.patientPayment,
                              child: Text('سداد مريض'),
                            ),
                            DropdownMenuItem(
                              value: TransactionCategory.planDeposit,
                              child: Text('مقدم خطة علاج'),
                            ),
                            DropdownMenuItem(
                              value: TransactionCategory.debtCollection,
                              child: Text('تحصيل مديونية'),
                            ),
                          ],
                          onChanged: (v) =>
                              setDlg(() => category = v ?? category),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<PaymentMethod>(
                          initialValue: method,
                          decoration:
                              const InputDecoration(labelText: 'طريقة الدفع'),
                          items: PaymentMethod.values
                              .map(
                                (m) => DropdownMenuItem(
                                  value: m,
                                  child: Text(
                                    ArabicLabels.paymentMethod(m.dbValue),
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) => setDlg(() => method = v ?? method),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: grossCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'المبلغ (ج.م)'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: discCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'الخصم (ج.م)'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: labCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'معمل (ج.م)'),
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
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('تحصيل وإصدار إيصال'),
            ),
          ],
        ),
      ),
    );

    if (ok != true || !mounted) return;
    try {
      final grossEgp = int.tryParse(grossCtrl.text.trim()) ?? 0;
      final discEgp = int.tryParse(discCtrl.text.trim()) ?? 0;
      final labEgp = int.tryParse(labCtrl.text.trim()) ?? 0;
      await widget.recordPayment(
        RecordPaymentInput(
          actorUserId: widget.actorUserId,
          patientId: patientId,
          providerId: providerId,
          category: category,
          paymentMethod: method,
          grossAmountMinor: grossEgp * 100,
          discountMinor: discEgp * 100,
          labFeeMinor: labEgp * 100,
          notes: notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
        ),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red.shade700),
      );
    }
  }

  Future<void> _openReceiptDialog(ClinicTransaction tx) async {
    final pat = tx.patientId == null
        ? null
        : await widget.clinicalDao.getPatientById(tx.patientId!);
    final provName = _providers
        .where((p) => p.id == tx.providerId)
        .map((p) => p.nameAr)
        .firstOrNull;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('تفاصيل الإيصال ${tx.receiptNumber}'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (tx.isVoided)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      '⚠️ هذا الإيصال ملغى (Void) — لا يؤثر على الأرصدة',
                      style: TextStyle(
                        color: Colors.red.shade700,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                Text('البند: ${ArabicLabels.transactionCategory(tx.category)}'),
                Text('الاتجاه: ${tx.direction == 'in' ? 'قبض (داخل)' : 'صرف (خارج)'}'),
                Text('المريض: ${pat?.nameAr ?? '—'}'),
                Text('الطبيب: ${provName ?? 'إيراد عام للعيادة'}'),
                Text('طريقة الدفع: ${ArabicLabels.paymentMethod(tx.paymentMethod)}'),
                const Divider(),
                Text('الإجمالي: ${ArabicLabels.egp(tx.grossAmountMinor)}'),
                Text('الخصم: ${ArabicLabels.egp(tx.discountMinor)}'),
                if (tx.labFeeMinor > 0) Text('معمل: ${ArabicLabels.egp(tx.labFeeMinor)}'),
                Text(
                  'الصافي: ${ArabicLabels.egp(tx.netAmountMinor)}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                Text('حصة العيادة: ${ArabicLabels.egp(tx.clinicShareMinor)}'),
                Text('حصة الطبيب: ${ArabicLabels.egp(tx.doctorShareMinor)}'),
                if (tx.referenceNumber?.isNotEmpty == true)
                  Text('مرجع: ${tx.referenceNumber}'),
                if (tx.notes?.isNotEmpty == true) Text('ملاحظات: ${tx.notes}'),
                const SizedBox(height: 4),
                Text(
                  'تاريخ الحركة: ${tx.createdAt.toLocal().toString().substring(0, 19)}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
          ),
        ),
        actions: [
          if (!tx.isVoided)
            TextButton.icon(
              icon: const Icon(Icons.block),
              label: const Text('إلغاء الإيصال (Void)'),
              onPressed: () {
                Navigator.pop(ctx);
                _confirmVoid(tx);
              },
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmVoid(ClinicTransaction tx) async {
    final reasonCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('إلغاء الإيصال ${tx.receiptNumber}'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'سيتم إنشاء حركة عكسية تلقائياً (Void Reversal) وتعليم الإيصال '
                'كملغى مع بقاء السجل الحفظي. الإجراء يتطلب صلاحية إلغاء الإيصالات.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'سبب الإلغاء *',
                ),
                maxLines: 2,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('رجوع'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('تأكيد الإلغاء'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await widget.voidTransaction(
        actorUserId: widget.actorUserId,
        transactionUuid: tx.uuid,
        reason: reasonCtrl.text.trim(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم إلغاء الإيصال ${tx.receiptNumber} وإنشاء الحركة العكسية'),
          backgroundColor: Colors.green.shade700,
        ),
      );
      await _load();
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('خزينة الاستقبال والتحصيل'),
        actions: [
          if (_openShift != null)
            FilledButton.icon(
              onPressed: _takePaymentDialog,
              icon: const Icon(Icons.payments),
              label: const Text('تحصيل دفعة'),
            ),
          const SizedBox(width: 16),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _openShift == null
              ? const Center(
                  child: Text(
                    'لا توجد وردية مفتوحة — افتح وردية من شاشة الورديات أولاً للتحصيل',
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: _shiftTxs.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (ctx, i) {
                    final tx = _shiftTxs[i];
                    return Card(
                      color: tx.isVoided
                          ? Theme.of(context).disabledColor.withValues(alpha: 0.08)
                          : null,
                      child: ListTile(
                        onTap: () => _openReceiptDialog(tx),
                        title: Text(
                          '${tx.receiptNumber} — ${ArabicLabels.transactionCategory(tx.category)}${tx.isVoided ? ' — ملغاة' : ''}',
                          style: tx.isVoided
                              ? const TextStyle(
                                  color: Colors.grey,
                                  decoration: TextDecoration.lineThrough,
                                )
                              : null,
                        ),
                        subtitle: Text(
                          '${ArabicLabels.paymentMethod(tx.paymentMethod)} • عيادة: ${ArabicLabels.egp(tx.clinicShareMinor)} • طبيب: ${ArabicLabels.egp(tx.doctorShareMinor)}',
                        ),
                        trailing: Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              ArabicLabels.egp(tx.netAmountMinor),
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            IconButton(
                              tooltip: 'تفاصيل الإيصال',
                              icon: const Icon(Icons.receipt_long_outlined),
                              onPressed: () => _openReceiptDialog(tx),
                            ),
                            if (!tx.isVoided)
                              IconButton(
                                tooltip: 'إلغاء الإيصال (Void)',
                                icon: Icon(
                                  Icons.block,
                                  color: Colors.red.shade700,
                                ),
                                onPressed: () => _confirmVoid(tx),
                              ),
                            IconButton(
                              tooltip: 'طباعة إيصال',
                              icon: const Icon(Icons.print),
                              onPressed: () async {
                                if (tx.patientId == null) return;
                                final pat = await widget.clinicalDao
                                    .getPatientById(tx.patientId!);
                                if (pat == null) return;
                                final pdf = await widget.pdfGenerators
                                    .buildClinicInvoicePdf(
                                  clinicName: 'عيادة سويزات لطب الأسنان',
                                  tx: tx,
                                  patient: pat,
                                );
                                await widget.printService.printWithWindowsDialog(
                                  pdfBytes: pdf,
                                  documentName: tx.receiptNumber,
                                  paperSize: PrintPaperSize.thermal80,
                                );
                              },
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
