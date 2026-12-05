import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/core/printing/clinic_pdf_generators.dart';
import 'package:sclinic_app/data/local/database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ClinicPdfGenerators builds valid PDF bytes for invoice, Rx, plan, card, and statement',
      () async {
    final gen = ClinicPdfGenerators();
    final now = DateTime(2026, 12, 3, 14, 30);

    final pat = Patient(
      id: 1,
      uuid: 'pat-1',
      patientCode: 'PAT-001',
      nameAr: 'يوسف كريم',
      nameEn: 'Youssef Kareem',
      gender: 'male',
      phone: '01012345678',
      bloodType: 'O+',
      source: 'walk_in',
      status: 'active',
      balanceMinor: 50000,
      needsReview: false,
      isSynced: false,
      updatedAt: now,
    );
    final doc = Provider(
      id: 1,
      uuid: 'doc-1',
      code: 'DR-01',
      nameAr: 'د. أحمد',
      nameEn: 'Dr. Ahmed',
      specialty: 'general_dentistry',
      colorHex: '#0D9488',
      consultationFeeMinor: 30000,
      commissionType: 'percentage',
      commissionValue: 4000,
      labFeeDeductedFirst: true,
      accruedBalanceMinor: 0,
      isActive: true,
      isSynced: false,
      updatedAt: now,
    );
    final tx = ClinicTransaction(
      id: 1,
      uuid: 'tx-1',
      receiptNumber: 'RCP-001',
      shiftId: 1,
      cashboxId: 1,
      userId: 1,
      direction: 'in',
      category: 'patient_payment',
      paymentMethod: 'cash',
      grossAmountMinor: 50000,
      discountMinor: 0,
      discountBearer: 'pro_rata',
      labFeeMinor: 0,
      netAmountMinor: 50000,
      clinicShareMinor: 30000,
      doctorShareMinor: 20000,
      isVoided: false,
      isSynced: false,
      createdAt: now,
      updatedAt: now,
    );
    final rx = Prescription(
      id: 1,
      uuid: 'rx-1',
      rxNumber: 'RX-001',
      patientId: 1,
      providerId: 1,
      issuedAt: now,
      isSynced: false,
      updatedAt: now,
    );
    final rxItems = [
      const PrescriptionItem(
        id: 1,
        uuid: 'rxi-1',
        prescriptionId: 1,
        drugName: 'Augmentin',
        dosageForm: 'tablet',
        strength: '1g',
        frequency: 'BID',
        durationDays: '7d',
      ),
    ];
    final plan = TreatmentPlan(
      id: 1,
      uuid: 'pln-1',
      patientId: 1,
      providerId: 1,
      fundingType: 'cash',
      planCode: 'PLN-001',
      totalFeeMinor: 110000,
      discountMinor: 0,
      discountBearer: 'pro_rata',
      status: 'active',
      revision: 1,
      planDate: now,
      isSynced: false,
      updatedAt: now,
    );
    final lines = [
      TreatmentLine(
        id: 1,
        uuid: 'ln-1',
        planId: 1,
        serviceId: 1,
        laterality: 'NA',
        toothUniversalKey: '36MO',
        description: 'حشو ضوئي',
        quantity: 1,
        unitFeeMinor: 110000,
        discountMinor: 0,
        totalFeeMinor: 110000,
        labFeeMinor: 0,
        lineOrder: 1,
        status: 'planned',
        isSynced: false,
        updatedAt: now,
      ),
    ];
    final appt = Appointment(
      id: 1,
      uuid: 'app-1',
      patientId: 1,
      providerId: 1,
      startAt: now,
      endAt: now.add(const Duration(minutes: 30)),
      durationMin: 30,
      visitType: 'first_visit',
      status: 'scheduled',
      priority: 'normal',
      source: 'phone',
      needsReview: false,
      isSynced: false,
      updatedAt: now,
    );

    final inv = await gen.buildClinicInvoicePdf(
      clinicName: 'SClinic',
      tx: tx,
      patient: pat,
    );
    final rxPdf = await gen.buildPrescriptionPdf(
      clinicName: 'SClinic',
      rx: rx,
      items: rxItems,
      patient: pat,
      doctor: doc,
    );
    final planPdf = await gen.buildTreatmentPlanPdf(
      clinicName: 'SClinic',
      plan: plan,
      lines: lines,
      patient: pat,
      doctor: doc,
    );
    final cardPdf = await gen.buildAppointmentCardPdf(
      clinicName: 'SClinic',
      appointment: appt,
      patient: pat,
      doctor: doc,
    );
    final stmtPdf = await gen.buildPatientStatementPdf(
      clinicName: 'SClinic',
      patient: pat,
      transactions: [tx],
    );

    for (final bytes in [inv, rxPdf, planPdf, cardPdf, stmtPdf]) {
      expect(bytes.length, greaterThan(100));
      // PDF magic bytes %PDF
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    }
  });
}
