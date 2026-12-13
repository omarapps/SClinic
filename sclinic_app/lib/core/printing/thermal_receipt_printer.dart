import 'dart:typed_data';

import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:intl/intl.dart';
import 'package:sbs_erp_printing/sbs_erp_printing.dart';

class ThermalReceiptData {
  const ThermalReceiptData({
    required this.clinicName,
    required this.receiptNumber,
    required this.printedAt,
    required this.cashierName,
    required this.patientName,
    required this.patientCode,
    required this.doctorAndService,
    required this.paymentLabel,
    required this.grossMinor,
    required this.discountMinor,
    required this.netMinor,
    this.remainingBalanceMinor,
  });

  final String clinicName;
  final String receiptNumber;
  final DateTime printedAt;
  final String cashierName;
  final String patientName;
  final String patientCode;
  final String doctorAndService;
  final String paymentLabel;
  final int grossMinor;
  final int discountMinor;
  final int netMinor;
  final int? remainingBalanceMinor;

  List<String> toLines() => <String>[
        clinicName,
        'إيصال رقم: $receiptNumber',
        'التاريخ: ${DateFormat('yyyy-MM-dd HH:mm').format(printedAt)}',
        'الموظف: $cashierName',
        '--------------------------------',
        'المريض: $patientName ($patientCode)',
        doctorAndService,
        'طريقة الدفع: $paymentLabel',
        'الإجمالي: ${SbsThermalRasterizer.formatMinorCurrency(grossMinor)}',
        if (discountMinor > 0)
          'الخصم: ${SbsThermalRasterizer.formatMinorCurrency(discountMinor)}',
        'المدفوع: ${SbsThermalRasterizer.formatMinorCurrency(netMinor)}',
        if (remainingBalanceMinor != null)
          'المتبقي: ${SbsThermalRasterizer.formatMinorCurrency(remainingBalanceMinor!)}',
        '--------------------------------',
        'مع تمنياتنا بالشفاء العاجل',
      ];
}

class ThermalReceiptPrinter {
  const ThermalReceiptPrinter({
    SbsThermalRasterizer? rasterizer,
  }) : _rasterizer = rasterizer ?? const SbsThermalRasterizer();

  final SbsThermalRasterizer _rasterizer;

  Future<Uint8List> rasterizeReceiptToPng(
    ThermalReceiptData data, {
    int widthPx = 576,
  }) {
    return _rasterizer.rasterizeLinesToPng(data.toLines(), widthPx: widthPx);
  }

  Future<List<int>> buildEscPosBytes(
    ThermalReceiptData data, {
    PaperSize paperSize = PaperSize.mm80,
  }) {
    return _rasterizer.buildEscPosBytesFromLines(
      data.toLines(),
      paperSize: paperSize,
    );
  }

  Future<void> sendToNetworkPrinter({
    required String ipAddress,
    int port = 9100,
    required List<int> bytes,
  }) {
    return _rasterizer.sendToNetworkPrinter(
      ipAddress: ipAddress,
      port: port,
      bytes: bytes,
    );
  }
}
