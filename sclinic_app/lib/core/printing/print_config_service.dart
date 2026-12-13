import 'package:sbs_erp_printing/sbs_erp_printing.dart';

import '../utils/app_storage_dir.dart';

export 'package:sbs_erp_printing/sbs_erp_printing.dart'
    show PrintPaperSize, PrinterDispatchMode;

class PrintConfig {
  const PrintConfig({
    this.clinicHeaderName = defaultHeaderName,
    this.receiptFooterNote = defaultFooterNote,
    this.receiptPaperSize = PrintPaperSize.thermal80,
    this.reportPaperSize = PrintPaperSize.a4,
    this.receiptDispatchMode = PrinterDispatchMode.windowsDialog,
    this.receiptPrinterName,
    this.reportPrinterName,
    this.networkPrinterIp = '192.168.1.200',
    this.networkPrinterPort = 9100,
  });

  static const String defaultHeaderName = 'عيادة سويزات لطب الأسنان (SClinic)';
  static const String defaultFooterNote = 'مع تمنياتنا بالشفاء العاجل';
  static const String headerJsonKey = 'clinicHeaderName';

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

  SbsPrintConfig toShared() => SbsPrintConfig(
        headerName: clinicHeaderName,
        receiptFooterNote: receiptFooterNote,
        receiptPaperSize: receiptPaperSize,
        reportPaperSize: reportPaperSize,
        receiptDispatchMode: receiptDispatchMode,
        receiptPrinterName: receiptPrinterName,
        reportPrinterName: reportPrinterName,
        networkPrinterIp: networkPrinterIp,
        networkPrinterPort: networkPrinterPort,
      );

  factory PrintConfig.fromShared(SbsPrintConfig shared) => PrintConfig(
        clinicHeaderName: shared.headerName,
        receiptFooterNote: shared.receiptFooterNote,
        receiptPaperSize: shared.receiptPaperSize,
        reportPaperSize: shared.reportPaperSize,
        receiptDispatchMode: shared.receiptDispatchMode,
        receiptPrinterName: shared.receiptPrinterName,
        reportPrinterName: shared.reportPrinterName,
        networkPrinterIp: shared.networkPrinterIp,
        networkPrinterPort: shared.networkPrinterPort,
      );

  Map<String, dynamic> toJson() => toShared().toJson(headerKey: headerJsonKey);

  factory PrintConfig.fromJson(Map<String, dynamic> json) =>
      PrintConfig.fromShared(
        SbsPrintConfig.fromJson(
          json,
          headerKey: headerJsonKey,
          defaultHeaderName: defaultHeaderName,
          defaultFooterNote: defaultFooterNote,
        ),
      );
}

class PrintConfigService {
  final SbsPrintConfigStore _store = SbsPrintConfigStore(
    dirResolver: () => resolveWritableAppDir('SClinic'),
    headerKey: PrintConfig.headerJsonKey,
    defaults: const PrintConfig().toShared(),
  );

  Future<PrintConfig> load() async => PrintConfig.fromShared(await _store.load());

  Future<void> save(PrintConfig config) => _store.save(config.toShared());
}
