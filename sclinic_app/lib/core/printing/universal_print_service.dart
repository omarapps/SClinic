import 'dart:io';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:sbs_erp_printing/sbs_erp_printing.dart';

import '../utils/app_storage_dir.dart';
import 'thermal_receipt_printer.dart';

class PrintableReportData {
  const PrintableReportData({
    required this.clinicName,
    required this.reportTitle,
    required this.generatedAt,
    required this.summaryRows,
    this.tableHeaders = const [],
    this.tableRows = const [],
    this.footerNote,
  });

  final String clinicName;
  final String reportTitle;
  final DateTime generatedAt;
  final List<(String label, String value)> summaryRows;
  final List<String> tableHeaders;
  final List<List<String>> tableRows;
  final String? footerNote;

  SbsPrintableReportData toShared() => SbsPrintableReportData(
        headerName: clinicName,
        reportTitle: reportTitle,
        generatedAt: generatedAt,
        summaryRows: summaryRows,
        tableHeaders: tableHeaders,
        tableRows: tableRows,
        footerNote: footerNote,
      );
}

class UniversalPrintService {
  UniversalPrintService({
    ThermalReceiptPrinter? thermalPrinter,
    SbsUniversalPrintService? sharedService,
  })  : _thermalPrinter = thermalPrinter ?? const ThermalReceiptPrinter(),
        _shared = sharedService ?? const SbsUniversalPrintService();

  final ThermalReceiptPrinter _thermalPrinter;
  final SbsUniversalPrintService _shared;

  static PdfPageFormat toPdfPageFormat(PrintPaperSize size) =>
      SbsUniversalPrintService.toPdfPageFormat(size);

  static int canvasWidthFor(PrintPaperSize size) =>
      SbsUniversalPrintService.canvasWidthFor(size);

  Future<List<Printer>> listWindowsPrinters() => _shared.listWindowsPrinters();

  Future<Uint8List> rasterizeReceipt(
    ThermalReceiptData data, {
    required PrintPaperSize paperSize,
  }) {
    return _thermalPrinter.rasterizeReceiptToPng(
      data,
      widthPx: canvasWidthFor(paperSize),
    );
  }

  Future<Uint8List> rasterizeReport(
    PrintableReportData report, {
    required PrintPaperSize paperSize,
  }) {
    return _shared.rasterizeReport(report.toShared(), paperSize: paperSize);
  }

  Future<Uint8List> buildPdfFromImage({
    required Uint8List pngBytes,
    required PrintPaperSize paperSize,
  }) {
    return _shared.buildPdfFromImage(pngBytes: pngBytes, paperSize: paperSize);
  }

  Future<bool> printWithWindowsDialog({
    required Uint8List pdfBytes,
    required String documentName,
    required PrintPaperSize paperSize,
  }) {
    return _shared.printWithWindowsDialog(
      pdfBytes: pdfBytes,
      documentName: documentName,
      paperSize: paperSize,
    );
  }

  Future<bool> directPrintToWindowsPrinter({
    required Uint8List pdfBytes,
    required String printerName,
    required String documentName,
    required PrintPaperSize paperSize,
  }) {
    return _shared.directPrintToWindowsPrinter(
      pdfBytes: pdfBytes,
      printerName: printerName,
      documentName: documentName,
      paperSize: paperSize,
    );
  }

  Future<void> printToNetworkThermalPos({
    required ThermalReceiptData data,
    required String ipAddress,
    int port = 9100,
    PrintPaperSize paperSize = PrintPaperSize.thermal80,
  }) {
    return _shared.printLinesToNetworkThermalPos(
      lines: data.toLines(),
      ipAddress: ipAddress,
      port: port,
      paperSize: paperSize,
    );
  }

  Future<File> savePdfToDisk({
    required Uint8List pdfBytes,
    required String fileName,
  }) {
    return _shared.savePdfToDisk(
      pdfBytes: pdfBytes,
      fileName: fileName,
      dirResolver: () => resolveWritableAppDir('Prints'),
    );
  }
}
