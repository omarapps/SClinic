import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/domain/enums/sclinic_enums.dart';
import 'package:sclinic_app/domain/services/doctor_commission_engine.dart';

void main() {
  group('DoctorCommissionEngine', () {
    test('percentage 40% with zero discount', () {
      final split = DoctorCommissionEngine.calculate(
        const DoctorCommissionInput(
          grossAmountMinor: 100000,
          discountMinor: 0,
          commissionType: CommissionType.percentage,
          commissionValue: 4000,
          discountBearer: DiscountBearer.proRata,
        ),
      );
      expect(split.netAmountMinor, 100000);
      expect(split.doctorShareMinor, 40000);
      expect(split.clinicShareMinor, 60000);
    });

    test('percentage pro_rata discount split preserves clinic + doctor == net', () {
      final split = DoctorCommissionEngine.calculate(
        const DoctorCommissionInput(
          grossAmountMinor: 100000,
          discountMinor: 20000,
          commissionType: CommissionType.percentage,
          commissionValue: 4000,
          discountBearer: DiscountBearer.proRata,
        ),
      );
      expect(split.netAmountMinor, 80000);
      expect(split.doctorShareMinor, 32000);
      expect(split.clinicShareMinor, 48000);
    });

    test('percentage clinic_only discount keeps doctor at gross share', () {
      final split = DoctorCommissionEngine.calculate(
        const DoctorCommissionInput(
          grossAmountMinor: 100000,
          discountMinor: 20000,
          commissionType: CommissionType.percentage,
          commissionValue: 4000,
          discountBearer: DiscountBearer.clinicOnly,
        ),
      );
      expect(split.netAmountMinor, 80000);
      expect(split.doctorShareMinor, 40000);
      expect(split.clinicShareMinor, 40000);
    });

    test('percentage doctor_only discount subtracts full discount from doctor', () {
      final split = DoctorCommissionEngine.calculate(
        const DoctorCommissionInput(
          grossAmountMinor: 100000,
          discountMinor: 20000,
          commissionType: CommissionType.percentage,
          commissionValue: 4000,
          discountBearer: DiscountBearer.doctorOnly,
        ),
      );
      expect(split.netAmountMinor, 80000);
      expect(split.doctorShareMinor, 20000);
      expect(split.clinicShareMinor, 60000);
    });

    test('percentage doctor_only clamps at zero if discount exceeds gross doctor share', () {
      final split = DoctorCommissionEngine.calculate(
        const DoctorCommissionInput(
          grossAmountMinor: 100000,
          discountMinor: 60000,
          commissionType: CommissionType.percentage,
          commissionValue: 4000,
          discountBearer: DiscountBearer.doctorOnly,
        ),
      );
      expect(split.netAmountMinor, 40000);
      expect(split.doctorShareMinor, 0);
      expect(split.clinicShareMinor, 40000);
    });

    test('percentageAfterLabFee deducts lab fee before applying percentage', () {
      // 5000 EGP Zirconia crown, 1600 EGP lab fee -> 3400 EGP base, 50% -> 1700 EGP doctor
      final split = DoctorCommissionEngine.calculate(
        const DoctorCommissionInput(
          grossAmountMinor: 500000,
          discountMinor: 0,
          commissionType: CommissionType.percentageAfterLabFee,
          commissionValue: 5000,
          discountBearer: DiscountBearer.proRata,
          labFeeMinor: 160000,
        ),
      );
      expect(split.netAmountMinor, 500000);
      expect(split.doctorShareMinor, 170000);
      expect(split.clinicShareMinor, 330000);
    });

    test('percentageAfterLabFee with proRata discount deducts discount then lab', () {
      // 5000 gross, 500 discount -> 4500 net, 1500 lab -> 3000 base * 40% = 1200 doctor
      final split = DoctorCommissionEngine.calculate(
        const DoctorCommissionInput(
          grossAmountMinor: 500000,
          discountMinor: 50000,
          commissionType: CommissionType.percentageAfterLabFee,
          commissionValue: 4000,
          discountBearer: DiscountBearer.proRata,
          labFeeMinor: 150000,
        ),
      );
      expect(split.doctorShareMinor, 120000);
      expect(split.clinicShareMinor, 330000);
    });

    test('percentageAfterLabFee with lab >= net gives 0 doctor share', () {
      final split = DoctorCommissionEngine.calculate(
        const DoctorCommissionInput(
          grossAmountMinor: 100000,
          discountMinor: 0,
          commissionType: CommissionType.percentageAfterLabFee,
          commissionValue: 5000,
          discountBearer: DiscountBearer.proRata,
          labFeeMinor: 120000,
        ),
      );
      expect(split.doctorShareMinor, 0);
      expect(split.clinicShareMinor, 100000);
    });

    test('fixedPerProcedure multiplies by procedureCount and respects discountBearer', () {
      final clinicOnly = DoctorCommissionEngine.calculate(
        const DoctorCommissionInput(
          grossAmountMinor: 120000,
          discountMinor: 20000,
          commissionType: CommissionType.fixedPerProcedure,
          commissionValue: 30000,
          discountBearer: DiscountBearer.clinicOnly,
          procedureCount: 2,
        ),
      );
      expect(clinicOnly.doctorShareMinor, 60000);
      expect(clinicOnly.clinicShareMinor, 40000);

      final doctorOnly = DoctorCommissionEngine.calculate(
        const DoctorCommissionInput(
          grossAmountMinor: 120000,
          discountMinor: 20000,
          commissionType: CommissionType.fixedPerProcedure,
          commissionValue: 30000,
          discountBearer: DiscountBearer.doctorOnly,
          procedureCount: 2,
        ),
      );
      expect(doctorOnly.doctorShareMinor, 40000);
      expect(doctorOnly.clinicShareMinor, 60000);

      final proRata = DoctorCommissionEngine.calculate(
        const DoctorCommissionInput(
          grossAmountMinor: 120000,
          discountMinor: 20000,
          commissionType: CommissionType.fixedPerProcedure,
          commissionValue: 30000,
          discountBearer: DiscountBearer.proRata,
          procedureCount: 2,
        ),
      );
      expect(proRata.doctorShareMinor, 50000);
      expect(proRata.clinicShareMinor, 50000);
    });

    test('100% discount yields zero shares', () {
      final split = DoctorCommissionEngine.calculate(
        const DoctorCommissionInput(
          grossAmountMinor: 80000,
          discountMinor: 80000,
          commissionType: CommissionType.percentage,
          commissionValue: 5000,
          discountBearer: DiscountBearer.proRata,
        ),
      );
      expect(split.netAmountMinor, 0);
      expect(split.clinicShareMinor, 0);
      expect(split.doctorShareMinor, 0);
    });

    test('odd piastre remainder stays exact (clinic + doctor == net across matrix)', () {
      for (final type in CommissionType.values) {
        for (final bearer in DiscountBearer.values) {
          for (final gross in [101, 333, 9999, 123456]) {
            for (final disc in [0, 33, gross ~/ 3]) {
              final split = DoctorCommissionEngine.calculate(
                DoctorCommissionInput(
                  grossAmountMinor: gross,
                  discountMinor: disc,
                  commissionType: type,
                  commissionValue: type == CommissionType.fixedPerProcedure ? 55 : 3333,
                  discountBearer: bearer,
                  labFeeMinor: 27,
                ),
              );
              expect(
                split.clinicShareMinor + split.doctorShareMinor,
                split.netAmountMinor,
              );
              expect(split.doctorShareMinor >= 0, isTrue);
              expect(split.clinicShareMinor >= 0, isTrue);
            }
          }
        }
      }
    });

    test('invalid arguments throw ArgumentError', () {
      expect(
        () => DoctorCommissionEngine.calculate(
          const DoctorCommissionInput(
            grossAmountMinor: -1,
            discountMinor: 0,
            commissionType: CommissionType.percentage,
            commissionValue: 4000,
            discountBearer: DiscountBearer.proRata,
          ),
        ),
        throwsArgumentError,
      );
      expect(
        () => DoctorCommissionEngine.calculate(
          const DoctorCommissionInput(
            grossAmountMinor: 1000,
            discountMinor: 2000,
            commissionType: CommissionType.percentage,
            commissionValue: 4000,
            discountBearer: DiscountBearer.proRata,
          ),
        ),
        throwsArgumentError,
      );
      expect(
        () => DoctorCommissionEngine.calculate(
          const DoctorCommissionInput(
            grossAmountMinor: 1000,
            discountMinor: 0,
            commissionType: CommissionType.percentage,
            commissionValue: 12000,
            discountBearer: DiscountBearer.proRata,
          ),
        ),
        throwsArgumentError,
      );
    });
  });
}
