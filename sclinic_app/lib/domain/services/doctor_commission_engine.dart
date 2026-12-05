import '../enums/sclinic_enums.dart';

/// Input to [DoctorCommissionEngine.calculate] in integer minor piastres.
class DoctorCommissionInput {
  const DoctorCommissionInput({
    required this.grossAmountMinor,
    required this.discountMinor,
    required this.commissionType,
    required this.commissionValue,
    required this.discountBearer,
    this.labFeeMinor = 0,
    this.procedureCount = 1,
  });

  final int grossAmountMinor;
  final int discountMinor;
  final CommissionType commissionType;
  /// Basis points (`0..10000`, e.g. `4000` = 40% to doctor) for percentage modes,
  /// OR fixed minor piastres per procedure for [CommissionType.fixedPerProcedure].
  final int commissionValue;
  final DiscountBearer discountBearer;
  final int labFeeMinor;
  final int procedureCount;
}

/// Output split guaranteeing `clinicShareMinor + doctorShareMinor == netAmountMinor`.
class DoctorCommissionSplit {
  const DoctorCommissionSplit({
    required this.grossAmountMinor,
    required this.discountMinor,
    required this.netAmountMinor,
    required this.labFeeMinor,
    required this.clinicShareMinor,
    required this.doctorShareMinor,
  });

  final int grossAmountMinor;
  final int discountMinor;
  final int netAmountMinor;
  final int labFeeMinor;
  final int clinicShareMinor;
  final int doctorShareMinor;
}

/// Deterministic integer-piastre clinic/doctor revenue split engine (`ADR-SCL-09`).
abstract final class DoctorCommissionEngine {
  static DoctorCommissionSplit calculate(DoctorCommissionInput input) {
    if (input.grossAmountMinor < 0) {
      throw ArgumentError('grossAmountMinor cannot be negative');
    }
    if (input.discountMinor < 0 || input.discountMinor > input.grossAmountMinor) {
      throw ArgumentError('discountMinor must be between 0 and grossAmountMinor');
    }
    if (input.labFeeMinor < 0) {
      throw ArgumentError('labFeeMinor cannot be negative');
    }
    if (input.procedureCount < 1) {
      throw ArgumentError('procedureCount must be >= 1');
    }

    final net = input.grossAmountMinor - input.discountMinor;
    if (net == 0) {
      return DoctorCommissionSplit(
        grossAmountMinor: input.grossAmountMinor,
        discountMinor: input.discountMinor,
        netAmountMinor: 0,
        labFeeMinor: input.labFeeMinor,
        clinicShareMinor: 0,
        doctorShareMinor: 0,
      );
    }

    late int doctorShare;
    switch (input.commissionType) {
      case CommissionType.percentage:
        _validateBps(input.commissionValue);
        doctorShare = _percentageDoctorShare(
          gross: input.grossAmountMinor,
          discount: input.discountMinor,
          net: net,
          bps: input.commissionValue,
          bearer: input.discountBearer,
        );
      case CommissionType.percentageAfterLabFee:
        _validateBps(input.commissionValue);
        final grossBase =
            (input.grossAmountMinor - input.labFeeMinor).clamp(0, input.grossAmountMinor);
        final netBase = (net - input.labFeeMinor).clamp(0, net);
        doctorShare = _percentageDoctorShare(
          gross: grossBase,
          discount: input.discountMinor,
          net: netBase,
          bps: input.commissionValue,
          bearer: input.discountBearer,
        );
      case CommissionType.fixedPerProcedure:
        if (input.commissionValue < 0) {
          throw ArgumentError('Fixed commission cannot be negative');
        }
        final baseFixed = input.commissionValue * input.procedureCount;
        switch (input.discountBearer) {
          case DiscountBearer.clinicOnly:
            doctorShare = baseFixed;
          case DiscountBearer.doctorOnly:
            doctorShare = baseFixed - input.discountMinor;
          case DiscountBearer.proRata:
            doctorShare = input.grossAmountMinor == 0
                ? 0
                : (baseFixed * net) ~/ input.grossAmountMinor;
        }
    }

    doctorShare = doctorShare.clamp(0, net);
    final clinicShare = net - doctorShare;

    return DoctorCommissionSplit(
      grossAmountMinor: input.grossAmountMinor,
      discountMinor: input.discountMinor,
      netAmountMinor: net,
      labFeeMinor: input.labFeeMinor,
      clinicShareMinor: clinicShare,
      doctorShareMinor: doctorShare,
    );
  }

  static void _validateBps(int bps) {
    if (bps < 0 || bps > 10000) {
      throw ArgumentError('Percentage basis points must be 0..10000 (got $bps)');
    }
  }

  static int _percentageDoctorShare({
    required int gross,
    required int discount,
    required int net,
    required int bps,
    required DiscountBearer bearer,
  }) {
    if (net <= 0) return 0;
    switch (bearer) {
      case DiscountBearer.proRata:
        return (net * bps) ~/ 10000;
      case DiscountBearer.clinicOnly:
        return (gross * bps) ~/ 10000;
      case DiscountBearer.doctorOnly:
        final grossDoctor = (gross * bps) ~/ 10000;
        return grossDoctor - discount;
    }
  }
}
