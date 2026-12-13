import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../../core/printing/print_config_service.dart';
import '../../theme/app_theme.dart';

class PrinterSettingsScreen extends StatefulWidget {
  const PrinterSettingsScreen({
    super.key,
    required this.configService,
  });

  final PrintConfigService configService;

  @override
  State<PrinterSettingsScreen> createState() => _PrinterSettingsScreenState();
}

class _PrinterSettingsScreenState extends State<PrinterSettingsScreen> {
  final _headerCtrl = TextEditingController();
  final _footerCtrl = TextEditingController();
  final _ipCtrl = TextEditingController();
  final _portCtrl = TextEditingController();

  PrintConfig _config = const PrintConfig();
  List<Printer> _printers = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _headerCtrl.dispose();
    _footerCtrl.dispose();
    _ipCtrl.dispose();
    _portCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final cfg = await widget.configService.load();
    List<Printer> printers = const [];
    try {
      printers = await Printing.listPrinters();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _config = cfg;
      _printers = printers;
      _headerCtrl.text = cfg.clinicHeaderName;
      _footerCtrl.text = cfg.receiptFooterNote;
      _ipCtrl.text = cfg.networkPrinterIp;
      _portCtrl.text = cfg.networkPrinterPort.toString();
      _loading = false;
    });
  }

  Future<void> _save() async {
    final next = _config.copyWith(
      clinicHeaderName: _headerCtrl.text.trim(),
      receiptFooterNote: _footerCtrl.text.trim(),
      networkPrinterIp: _ipCtrl.text.trim(),
      networkPrinterPort: int.tryParse(_portCtrl.text.trim()) ?? 9100,
    );
    await widget.configService.save(next);
    if (!mounted) return;
    setState(() => _config = next);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('تم حفظ إعدادات الطباعة بنجاح'),
        backgroundColor: AppTheme.successGreen,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return Padding(
      padding: const EdgeInsets.all(20),
      child: ListView(
        children: [
          Row(
            children: [
              const Icon(Icons.print_outlined,
                  size: 26, color: AppTheme.primaryIndigo),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'إعدادات الطابعات والفواتير والروشتات',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
              ),
              FilledButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.save_outlined),
                label: const Text('حفظ الإعدادات'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  TextField(
                    controller: _headerCtrl,
                    decoration: const InputDecoration(
                      labelText: 'اسم العيادة في ترويسة المطبوعات',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _footerCtrl,
                    decoration: const InputDecoration(
                      labelText: 'عبارة تذييل الإيصالات',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<PrintPaperSize>(
                          initialValue: _config.receiptPaperSize,
                          decoration: const InputDecoration(
                            labelText: 'مقاس ورق الإيصالات',
                            border: OutlineInputBorder(),
                          ),
                          items: PrintPaperSize.values
                              .map(
                                (s) => DropdownMenuItem(
                                  value: s,
                                  child: Text(s.labelAr),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              setState(() {
                                _config = _config.copyWith(receiptPaperSize: v);
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<PrintPaperSize>(
                          initialValue: _config.reportPaperSize,
                          decoration: const InputDecoration(
                            labelText: 'مقاس ورق الروشتات والخطط',
                            border: OutlineInputBorder(),
                          ),
                          items: PrintPaperSize.values
                              .map(
                                (s) => DropdownMenuItem(
                                  value: s,
                                  child: Text(s.labelAr),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              setState(() {
                                _config = _config.copyWith(reportPaperSize: v);
                              });
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<PrinterDispatchMode>(
                    initialValue: _config.receiptDispatchMode,
                    decoration: const InputDecoration(
                      labelText: 'طريقة إرسال طباعة الإيصال',
                      border: OutlineInputBorder(),
                    ),
                    items: PrinterDispatchMode.values
                        .map(
                          (m) => DropdownMenuItem(
                            value: m,
                            child: Text(m.labelAr),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setState(() {
                          _config = _config.copyWith(receiptDispatchMode: v);
                        });
                      }
                    },
                  ),
                  if (_config.receiptDispatchMode ==
                      PrinterDispatchMode.windowsDirect &&
                      _printers.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _printers
                              .any((p) => p.name == _config.receiptPrinterName)
                          ? _config.receiptPrinterName
                          : null,
                      decoration: const InputDecoration(
                        labelText: 'طابعة الإيصالات المثبتة',
                        border: OutlineInputBorder(),
                      ),
                      items: _printers
                          .map(
                            (p) => DropdownMenuItem(
                              value: p.name,
                              child: Text(p.name),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        setState(() {
                          _config = _config.copyWith(receiptPrinterName: v);
                        });
                      },
                    ),
                  ],
                  if (_config.receiptDispatchMode ==
                      PrinterDispatchMode.networkEscPos) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: _ipCtrl,
                            decoration: const InputDecoration(
                              labelText: 'عنوان IP للطابعة الحرارية',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _portCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'المنفذ (Port)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
