import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../utils/app_storage_dir.dart';
import 'print_config_service.dart';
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
}

class UniversalPrintService {
  UniversalPrintService({ThermalReceiptPrinter? thermalPrinter})
      : _thermalPrinter = thermalPrinter ?? const ThermalReceiptPrinter();

  final ThermalReceiptPrinter _thermalPrinter;

  static PdfPageFormat toPdfPageFormat(PrintPaperSize size) {
    return switch (size) {
      PrintPaperSize.thermal80 => PdfPageFormat.roll80,
      PrintPaperSize.thermal58 => const PdfPageFormat(
          58 * PdfPageFormat.mm,
          double.infinity,
          marginAll: 2 * PdfPageFormat.mm,
        ),
      PrintPaperSize.a5 => PdfPageFormat.a5,
      PrintPaperSize.a4 => PdfPageFormat.a4,
      PrintPaperSize.letter => PdfPageFormat.letter,
    };
  }

  static int canvasWidthFor(PrintPaperSize size) {
    return switch (size) {
      PrintPaperSize.thermal58 => 384,
      PrintPaperSize.thermal80 => 576,
      PrintPaperSize.a5 => 900,
      PrintPaperSize.a4 => 1240,
      PrintPaperSize.letter => 1240,
    };
  }

  Future<List<Printer>> listWindowsPrinters() async {
    try {
      return await Printing.listPrinters();
    } catch (_) {
      return const [];
    }
  }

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
  }) async {
    final widthPx = canvasWidthFor(paperSize);
    final isThermal = paperSize.isThermal;
    final padding = isThermal ? 16.0 : 40.0;
    final titleFont = isThermal ? 24.0 : 34.0;
    final subtitleFont = isThermal ? 18.0 : 24.0;
    final bodyFont = isThermal ? 17.0 : 22.0;
    final rowHeight = isThermal ? 32.0 : 42.0;

    final lines = <_ReportLine>[
      _ReportLine(report.clinicName, isHeader: true, fontSize: titleFont),
      _ReportLine(report.reportTitle,
          isBold: true, fontSize: subtitleFont, centered: true),
      _ReportLine(
        'تاريخ الطباعة: ${DateFormat('yyyy-MM-dd HH:mm').format(report.generatedAt)}',
        fontSize: bodyFont - 2,
        centered: true,
      ),
      _ReportLine('═' * (isThermal ? 26 : 56),
          fontSize: bodyFont - 2, centered: true),
      for (final (label, value) in report.summaryRows)
        _ReportLine('$label:  $value', isBold: true, fontSize: bodyFont),
    ];

    if (report.tableHeaders.isNotEmpty && report.tableRows.isNotEmpty) {
      lines.add(
        _ReportLine('─' * (isThermal ? 26 : 56),
            fontSize: bodyFont - 2, centered: true),
      );
      lines.add(
        _ReportLine(
          report.tableHeaders.join('  |  '),
          isBold: true,
          fontSize: bodyFont - 2,
        ),
      );
      lines.add(
        _ReportLine('─' * (isThermal ? 26 : 56),
            fontSize: bodyFont - 2, centered: true),
      );
      for (final row in report.tableRows) {
        lines.add(_ReportLine(row.join('  |  '), fontSize: bodyFont - 3));
      }
    }

    if (report.footerNote != null && report.footerNote!.isNotEmpty) {
      lines.add(
        _ReportLine('─' * (isThermal ? 26 : 56),
            fontSize: bodyFont - 2, centered: true),
      );
      lines.add(
        _ReportLine(report.footerNote!, fontSize: bodyFont - 2, centered: true),
      );
    }

    final totalHeight = (lines.length * rowHeight + padding * 2 + 24).ceil();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    canvas.drawRect(
      Rect.fromLTWH(0, 0, widthPx.toDouble(), totalHeight.toDouble()),
      Paint()..color = Colors.white,
    );

    var y = padding;
    for (final line in lines) {
      final tp = TextPainter(
        text: TextSpan(
          text: line.text,
          style: TextStyle(
            color: Colors.black,
            fontSize: line.fontSize,
            fontWeight: (line.isHeader || line.isBold)
                ? FontWeight.bold
                : FontWeight.normal,
          ),
        ),
        textDirection: TextDirection.rtl,
        textAlign: (line.isHeader || line.centered)
            ? TextAlign.center
            : TextAlign.right,
      )..layout(maxWidth: widthPx - padding * 2);

      final x = (line.isHeader || line.centered)
          ? (widthPx - tp.width) / 2
          : widthPx - padding - tp.width;
      tp.paint(canvas, Offset(x, y));
      y += rowHeight;
    }

    final picture = recorder.endRecording();
    final uiImage = await picture.toImage(widthPx, totalHeight);
    final byteData = await uiImage.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }

  Future<Uint8List> buildPdfFromImage({
    required Uint8List pngBytes,
    required PrintPaperSize paperSize,
  }) async {
    final doc = pw.Document();
    final pdfImg = pw.MemoryImage(pngBytes);
    final format = toPdfPageFormat(paperSize);

    doc.addPage(
      pw.Page(
        pageFormat: format,
        margin: paperSize.isThermal
            ? const pw.EdgeInsets.all(2 * PdfPageFormat.mm)
            : const pw.EdgeInsets.all(10 * PdfPageFormat.mm),
        build: (context) => pw.Align(
          alignment: pw.Alignment.topCenter,
          child: pw.Image(pdfImg, fit: pw.BoxFit.contain),
        ),
      ),
    );
    return doc.save();
  }

  Future<bool> printWithWindowsDialog({
    required Uint8List pdfBytes,
    required String documentName,
    required PrintPaperSize paperSize,
  }) async {
    return Printing.layoutPdf(
      name: documentName,
      format: toPdfPageFormat(paperSize),
      onLayout: (_) async => pdfBytes,
    );
  }

  Future<void> printToNetworkThermalPos({
    required ThermalReceiptData data,
    required String ipAddress,
    int port = 9100,
    PrintPaperSize paperSize = PrintPaperSize.thermal80,
  }) async {
    final escSize = paperSize == PrintPaperSize.thermal58
        ? PaperSize.mm58
        : PaperSize.mm80;
    final bytes = await _thermalPrinter.buildEscPosBytes(
      data,
      paperSize: escSize,
    );
    await _thermalPrinter.sendToNetworkPrinter(
      ipAddress: ipAddress,
      port: port,
      bytes: bytes,
    );
  }

  Future<File> savePdfToDisk({
    required Uint8List pdfBytes,
    required String fileName,
  }) async {
    final outDir = await resolveWritableAppDir('Prints');
    final safeName = fileName.replaceAll(RegExp(r'[^\w\-\.]'), '_');
    final file = File(p.join(outDir.path, '$safeName.pdf'));
    await file.writeAsBytes(pdfBytes, flush: true);
    return file;
  }
}

class _ReportLine {
  const _ReportLine(
    this.text, {
    this.isHeader = false,
    this.isBold = false,
    this.centered = false,
    required this.fontSize,
  });

  final String text;
  final bool isHeader;
  final bool isBold;
  final bool centered;
  final double fontSize;
}
