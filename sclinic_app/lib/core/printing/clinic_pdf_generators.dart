import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../data/local/database.dart';
import '../utils/arabic_labels.dart';
import 'print_config_service.dart';
import 'thermal_receipt_printer.dart';
import 'universal_print_service.dart';

/// Generates all 5 clinic PDF documents (`SCL-T19`):
/// 1. Patient Invoice / Receipt (`buildClinicInvoicePdf`)
/// 2. Dental Prescription Rx (`buildPrescriptionPdf`)
/// 3. Treatment Plan Quote (`buildTreatmentPlanPdf`)
/// 4. Appointment Card with QR (`buildAppointmentCardPdf`)
/// 5. Patient Financial Statement (`buildPatientStatementPdf`)
class ClinicPdfGenerators {
  ClinicPdfGenerators({UniversalPrintService? printService})
      : _printService = printService ?? UniversalPrintService();

  final UniversalPrintService _printService;

  Future<Uint8List> buildClinicInvoicePdf({
    required String clinicName,
    required ClinicTransaction tx,
    required Patient patient,
    String cashierName = 'الاستقبال',
    String doctorAndService = 'خدمات طب الأسنان',
    PrintPaperSize paperSize = PrintPaperSize.thermal80,
  }) async {
    final png = await _printService.rasterizeReceipt(
      ThermalReceiptData(
        clinicName: clinicName,
        receiptNumber: tx.receiptNumber,
        printedAt: tx.createdAt,
        cashierName: cashierName,
        patientName: patient.nameAr,
        patientCode: patient.patientCode,
        doctorAndService: doctorAndService,
        paymentLabel: ArabicLabels.paymentMethod(tx.paymentMethod),
        grossMinor: tx.grossAmountMinor,
        discountMinor: tx.discountMinor,
        netMinor: tx.netAmountMinor,
        remainingBalanceMinor: patient.balanceMinor,
      ),
      paperSize: paperSize,
    );
    return _printService.buildPdfFromImage(
      pngBytes: png,
      paperSize: paperSize,
    );
  }

  Future<Uint8List> buildPrescriptionPdf({
    required String clinicName,
    required Prescription rx,
    required List<PrescriptionItem> items,
    required Patient patient,
    required Provider doctor,
  }) async {
    final report = PrintableReportData(
      clinicName: clinicName,
      reportTitle: 'وصفة طبية (Rx: ${rx.rxNumber})',
      generatedAt: rx.issuedAt,
      summaryRows: [
        ('المريض', '${patient.nameAr} (${patient.patientCode})'),
        ('الطبيب المعالج', '${doctor.nameAr} — ${ArabicLabels.specialty(doctor.specialty)}'),
        if (rx.notes != null && rx.notes!.isNotEmpty) ('ملاحظات', rx.notes!),
      ],
      tableHeaders: const ['الدواء', 'الشكل/التركيز', 'الجرعة', 'المدة', 'تعليمات'],
      tableRows: items
          .map(
            (i) => [
              i.drugName,
              '${i.dosageForm} ${i.strength ?? ''}'.trim(),
              i.frequency,
              i.durationDays,
              i.instructions ?? '-',
            ],
          )
          .toList(),
      footerNote: 'توقيع الطبيب: ________________',
    );
    final png = await _printService.rasterizeReport(
      report,
      paperSize: PrintPaperSize.a5,
    );
    return _printService.buildPdfFromImage(
      pngBytes: png,
      paperSize: PrintPaperSize.a5,
    );
  }

  Future<Uint8List> buildTreatmentPlanPdf({
    required String clinicName,
    required TreatmentPlan plan,
    required List<TreatmentLine> lines,
    required Patient patient,
    required Provider doctor,
  }) async {
    final report = PrintableReportData(
      clinicName: clinicName,
      reportTitle: 'عرض سعر وخطة علاج (${plan.planCode} - Rev ${plan.revision})',
      generatedAt: plan.planDate,
      summaryRows: [
        ('المريض', '${patient.nameAr} (${patient.patientCode})'),
        ('الطبيب', doctor.nameAr),
        ('إجمالي الخطة', ArabicLabels.egp(plan.totalFeeMinor)),
        if (plan.discountMinor > 0) ('الخصم', ArabicLabels.egp(plan.discountMinor)),
        (
          'الصافي المطلوب',
          ArabicLabels.egp((plan.totalFeeMinor - plan.discountMinor).clamp(0, plan.totalFeeMinor))
        ),
      ],
      tableHeaders: const ['#', 'الإجراء', 'السن', 'الكمية', 'الإجمالي'],
      tableRows: lines
          .map(
            (l) => [
              '${l.lineOrder}',
              l.description ?? '-',
              l.toothUniversalKey ?? 'عام',
              '${l.quantity}',
              ArabicLabels.egp(l.totalFeeMinor),
            ],
          )
          .toList(),
      footerNote: 'توقيع المريض بالموافقة: ________________',
    );
    final png = await _printService.rasterizeReport(
      report,
      paperSize: PrintPaperSize.a4,
    );
    return _printService.buildPdfFromImage(
      pngBytes: png,
      paperSize: PrintPaperSize.a4,
    );
  }

  Future<Uint8List> buildAppointmentCardPdf({
    required String clinicName,
    required Appointment appointment,
    required Patient patient,
    required Provider doctor,
    Chair? chair,
  }) async {
    final doc = pw.Document();
    final dtStr = DateFormat('yyyy-MM-dd HH:mm').format(appointment.startAt);
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a6,
        margin: const pw.EdgeInsets.all(12),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(clinicName, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 13)),
            pw.SizedBox(height: 6),
            pw.Text('Patient: ${patient.nameEn ?? patient.patientCode} (${patient.patientCode})'),
            pw.Text('Doctor: ${doctor.nameEn ?? doctor.code}'),
            if (chair != null) pw.Text('Chair: ${chair.nameEn ?? chair.code}'),
            pw.Text('Date & Time: $dtStr (${appointment.durationMin} min)'),
            pw.SizedBox(height: 10),
            pw.Center(
              child: pw.BarcodeWidget(
                barcode: pw.Barcode.qrCode(),
                data: appointment.uuid,
                width: 80,
                height: 80,
              ),
            ),
          ],
        ),
      ),
    );
    return doc.save();
  }

  Future<Uint8List> buildPatientStatementPdf({
    required String clinicName,
    required Patient patient,
    required List<ClinicTransaction> transactions,
  }) async {
    final report = PrintableReportData(
      clinicName: clinicName,
      reportTitle: 'كشف حساب مالي للمريض',
      generatedAt: DateTime.now(),
      summaryRows: [
        ('المريض', '${patient.nameAr} (${patient.patientCode})'),
        ('الهاتف', patient.phone),
        ('الرصيد المستحق المتبقي', ArabicLabels.egp(patient.balanceMinor)),
      ],
      tableHeaders: const ['التاريخ', 'الإيصال', 'البند', 'الطريقة', 'المبلغ'],
      tableRows: transactions
          .map(
            (t) => [
              DateFormat('yyyy-MM-dd').format(t.createdAt),
              t.receiptNumber,
              ArabicLabels.transactionCategory(t.category),
              ArabicLabels.paymentMethod(t.paymentMethod),
              ArabicLabels.egp(t.netAmountMinor),
            ],
          )
          .toList(),
    );
    final png = await _printService.rasterizeReport(
      report,
      paperSize: PrintPaperSize.a4,
    );
    return _printService.buildPdfFromImage(
      pngBytes: png,
      paperSize: PrintPaperSize.a4,
    );
  }
}
