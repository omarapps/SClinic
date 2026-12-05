import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart' hide TextDirection;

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
}

class ThermalReceiptPrinter {
  const ThermalReceiptPrinter();

  static String _fmtEgp(int minor) => '${(minor / 100).toStringAsFixed(2)} ج.م';

  Future<Uint8List> rasterizeReceiptToPng(
    ThermalReceiptData data, {
    int widthPx = 576,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final lines = <String>[
      data.clinicName,
      'إيصال رقم: ${data.receiptNumber}',
      'التاريخ: ${DateFormat('yyyy-MM-dd HH:mm').format(data.printedAt)}',
      'الموظف: ${data.cashierName}',
      '--------------------------------',
      'المريض: ${data.patientName} (${data.patientCode})',
      data.doctorAndService,
      'طريقة الدفع: ${data.paymentLabel}',
      'الإجمالي: ${_fmtEgp(data.grossMinor)}',
      if (data.discountMinor > 0) 'الخصم: ${_fmtEgp(data.discountMinor)}',
      'المدفوع: ${_fmtEgp(data.netMinor)}',
      if (data.remainingBalanceMinor != null)
        'المتبقي: ${_fmtEgp(data.remainingBalanceMinor!)}',
      '--------------------------------',
      'مع تمنياتنا بالشفاء العاجل',
    ];

    const lineHeight = 34.0;
    const padding = 16.0;
    final totalHeight = (lines.length * lineHeight + padding * 2).ceil();

    canvas.drawRect(
      Rect.fromLTWH(0, 0, widthPx.toDouble(), totalHeight.toDouble()),
      Paint()..color = Colors.white,
    );

    var y = padding;
    for (var i = 0; i < lines.length; i++) {
      final isHeader = i == 0;
      final tp = TextPainter(
        text: TextSpan(
          text: lines[i],
          style: TextStyle(
            color: Colors.black,
            fontSize: isHeader ? 26 : 20,
            fontWeight: isHeader ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        textDirection: TextDirection.rtl,
        textAlign: isHeader ? TextAlign.center : TextAlign.right,
      )..layout(maxWidth: widthPx - padding * 2);

      final x = isHeader
          ? (widthPx - tp.width) / 2
          : widthPx - padding - tp.width;
      tp.paint(canvas, Offset(x, y));
      y += lineHeight;
    }

    final picture = recorder.endRecording();
    final uiImage = await picture.toImage(widthPx, totalHeight);
    final byteData = await uiImage.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }

  Future<List<int>> buildEscPosBytes(
    ThermalReceiptData data, {
    PaperSize paperSize = PaperSize.mm80,
  }) async {
    final widthPx = paperSize == PaperSize.mm80 ? 576 : 384;
    final pngBytes = await rasterizeReceiptToPng(data, widthPx: widthPx);
    final decoded = img.decodePng(pngBytes);
    if (decoded == null) {
      throw StateError('Failed to decode rasterized receipt PNG.');
    }

    final profile = await CapabilityProfile.load();
    final generator = Generator(paperSize, profile);
    final bytes = <int>[];
    bytes.addAll(generator.imageRaster(decoded));
    bytes.addAll(generator.feed(2));
    bytes.addAll(generator.cut());
    return bytes;
  }

  Future<void> sendToNetworkPrinter({
    required String ipAddress,
    int port = 9100,
    required List<int> bytes,
  }) async {
    final socket = await Socket.connect(
      ipAddress,
      port,
      timeout: const Duration(seconds: 5),
    );
    try {
      socket.add(bytes);
      await socket.flush();
    } finally {
      await socket.close();
    }
  }
}
