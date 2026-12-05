import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../utils/app_storage_dir.dart';

enum PrintPaperSize {
  thermal80('thermal_80', 'حراري POS — 80mm'),
  thermal58('thermal_58', 'حراري POS — 58mm'),
  a5('a5', 'ورق عادي — A5'),
  a4('a4', 'ورق عادي — A4'),
  letter('letter', 'ورق عادي — Letter');

  const PrintPaperSize(this.key, this.labelAr);
  final String key;
  final String labelAr;

  bool get isThermal => this == thermal80 || this == thermal58;

  static PrintPaperSize fromKey(String? raw, {PrintPaperSize fallback = thermal80}) {
    return PrintPaperSize.values.firstWhere(
      (e) => e.key == raw,
      orElse: () => fallback,
    );
  }
}

enum PrinterDispatchMode {
  windowsDialog('windows_dialog', 'نافذة طباعة ويندوز (جميع الطابعات)'),
  windowsDirect('windows_direct', 'طباعة مباشرة لطابعة ويندوز محددة'),
  networkEscPos('network_escpos', 'طابعة حرارية شبكية POS (IP / Port 9100)');

  const PrinterDispatchMode(this.key, this.labelAr);
  final String key;
  final String labelAr;

  static PrinterDispatchMode fromKey(String? raw) {
    return PrinterDispatchMode.values.firstWhere(
      (e) => e.key == raw,
      orElse: () => PrinterDispatchMode.windowsDialog,
    );
  }
}

class PrintConfig {
  const PrintConfig({
    this.clinicHeaderName = 'عيادة سويزات لطب الأسنان (SClinic)',
    this.receiptFooterNote = 'مع تمنياتنا بالشفاء العاجل',
    this.receiptPaperSize = PrintPaperSize.thermal80,
    this.reportPaperSize = PrintPaperSize.a4,
    this.receiptDispatchMode = PrinterDispatchMode.windowsDialog,
    this.receiptPrinterName,
    this.reportPrinterName,
    this.networkPrinterIp = '192.168.1.200',
    this.networkPrinterPort = 9100,
  });

  final String clinicHeaderName;
  final String receiptFooterNote;
  final PrintPaperSize receiptPaperSize;
  final PrintPaperSize reportPaperSize;
  final PrinterDispatchMode receiptDispatchMode;
  final String? receiptPrinterName;
  final String? reportPrinterName;
  final String networkPrinterIp;
  final int networkPrinterPort;

  PrintConfig copyWith({
    String? clinicHeaderName,
    String? receiptFooterNote,
    PrintPaperSize? receiptPaperSize,
    PrintPaperSize? reportPaperSize,
    PrinterDispatchMode? receiptDispatchMode,
    String? receiptPrinterName,
    bool clearReceiptPrinter = false,
    String? reportPrinterName,
    bool clearReportPrinter = false,
    String? networkPrinterIp,
    int? networkPrinterPort,
  }) {
    return PrintConfig(
      clinicHeaderName: clinicHeaderName ?? this.clinicHeaderName,
      receiptFooterNote: receiptFooterNote ?? this.receiptFooterNote,
      receiptPaperSize: receiptPaperSize ?? this.receiptPaperSize,
      reportPaperSize: reportPaperSize ?? this.reportPaperSize,
      receiptDispatchMode: receiptDispatchMode ?? this.receiptDispatchMode,
      receiptPrinterName: clearReceiptPrinter
          ? null
          : (receiptPrinterName ?? this.receiptPrinterName),
      reportPrinterName: clearReportPrinter
          ? null
          : (reportPrinterName ?? this.reportPrinterName),
      networkPrinterIp: networkPrinterIp ?? this.networkPrinterIp,
      networkPrinterPort: networkPrinterPort ?? this.networkPrinterPort,
    );
  }

  Map<String, dynamic> toJson() => {
        'clinicHeaderName': clinicHeaderName,
        'receiptFooterNote': receiptFooterNote,
        'receiptPaperSize': receiptPaperSize.key,
        'reportPaperSize': reportPaperSize.key,
        'receiptDispatchMode': receiptDispatchMode.key,
        'receiptPrinterName': receiptPrinterName,
        'reportPrinterName': reportPrinterName,
        'networkPrinterIp': networkPrinterIp,
        'networkPrinterPort': networkPrinterPort,
      };

  factory PrintConfig.fromJson(Map<String, dynamic> json) {
    return PrintConfig(
      clinicHeaderName: (json['clinicHeaderName'] as String?)?.isNotEmpty == true
          ? json['clinicHeaderName'] as String
          : 'عيادة سويزات لطب الأسنان (SClinic)',
      receiptFooterNote: (json['receiptFooterNote'] as String?) ??
          'مع تمنياتنا بالشفاء العاجل',
      receiptPaperSize: PrintPaperSize.fromKey(
        json['receiptPaperSize'] as String?,
        fallback: PrintPaperSize.thermal80,
      ),
      reportPaperSize: PrintPaperSize.fromKey(
        json['reportPaperSize'] as String?,
        fallback: PrintPaperSize.a4,
      ),
      receiptDispatchMode: PrinterDispatchMode.fromKey(
        json['receiptDispatchMode'] as String?,
      ),
      receiptPrinterName: json['receiptPrinterName'] as String?,
      reportPrinterName: json['reportPrinterName'] as String?,
      networkPrinterIp: (json['networkPrinterIp'] as String?) ?? '192.168.1.200',
      networkPrinterPort: (json['networkPrinterPort'] as int?) ?? 9100,
    );
  }
}

class PrintConfigService {
  PrintConfig _cached = const PrintConfig();
  bool _loaded = false;

  Future<PrintConfig> load() async {
    if (_loaded) return _cached;
    try {
      final dir = await resolveWritableAppDir('SClinic');
      final file = File(p.join(dir.path, 'printer_config.json'));
      if (file.existsSync()) {
        final decoded = jsonDecode(file.readAsStringSync());
        if (decoded is Map<String, dynamic>) {
          _cached = PrintConfig.fromJson(decoded);
        }
      }
    } catch (_) {}
    _loaded = true;
    return _cached;
  }

  Future<void> save(PrintConfig config) async {
    _cached = config;
    _loaded = true;
    final dir = await resolveWritableAppDir('SClinic');
    final file = File(p.join(dir.path, 'printer_config.json'));
    file.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(config.toJson()),
    );
  }
}
