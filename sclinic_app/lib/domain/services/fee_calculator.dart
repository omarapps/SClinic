/// Pure-Dart integer-piastre (`*_minor`) fee calculator for dental services and
/// treatment plans (`ADR-SCL-03`).
///
/// Whole-pound rule: SBS `medical_services.default_fee` and
/// `medical_treatment_lines.unit_fee` store whole pounds, so clinic service and
/// unit fees must be exact multiples of 100 minor (`feeMinor % 100 == 0`).
class FeeLineInput {
  const FeeLineInput({
    required this.unitFeeMinor,
    this.quantity = 1,
    this.lineDiscountMinor = 0,
    this.labFeeMinor = 0,
  });

  final int unitFeeMinor;
  final int quantity;
  final int lineDiscountMinor;
  final int labFeeMinor;
}

class FeeLineBreakdown {
  const FeeLineBreakdown({
    required this.grossMinor,
    required this.lineDiscountMinor,
    required this.allocatedPlanDiscountMinor,
    required this.netMinor,
    required this.labFeeMinor,
  });

  final int grossMinor;
  final int lineDiscountMinor;
  final int allocatedPlanDiscountMinor;
  final int netMinor;
  final int labFeeMinor;

  int get totalDiscountMinor => lineDiscountMinor + allocatedPlanDiscountMinor;
}

class PlanFeeBreakdown {
  const PlanFeeBreakdown({
    required this.grossTotalMinor,
    required this.lineDiscountsMinor,
    required this.planDiscountMinor,
    required this.netTotalMinor,
    required this.totalLabFeeMinor,
    required this.lines,
  });

  final int grossTotalMinor;
  final int lineDiscountsMinor;
  final int planDiscountMinor;
  final int netTotalMinor;
  final int totalLabFeeMinor;
  final List<FeeLineBreakdown> lines;
}

abstract final class FeeCalculator {
  /// Validates that [amountMinor] is non-negative and an exact whole-pound
  /// multiple (`% 100 == 0`) so SBS clinical sync has zero truncation drift.
  static void assertWholePounds(int amountMinor, {String field = 'feeMinor'}) {
    if (amountMinor < 0) {
      throw ArgumentError('$field cannot be negative: $amountMinor');
    }
    if (amountMinor % 100 != 0) {
      throw ArgumentError(
        '$field must be a whole-pound multiple of 100 minor piastres (got $amountMinor)',
      );
    }
  }

  /// Calculates totals for a single treatment line.
  static FeeLineBreakdown calculateLine(
    FeeLineInput input, {
    bool enforceWholePounds = true,
  }) {
    if (input.quantity < 1) {
      throw ArgumentError('quantity must be >= 1');
    }
    if (enforceWholePounds) {
      assertWholePounds(input.unitFeeMinor, field: 'unitFeeMinor');
      assertWholePounds(input.lineDiscountMinor, field: 'lineDiscountMinor');
      assertWholePounds(input.labFeeMinor, field: 'labFeeMinor');
    } else if (input.unitFeeMinor < 0 ||
        input.lineDiscountMinor < 0 ||
        input.labFeeMinor < 0) {
      throw ArgumentError('Line monetary values cannot be negative');
    }

    final gross = input.unitFeeMinor * input.quantity;
    if (input.lineDiscountMinor > gross) {
      throw ArgumentError('lineDiscountMinor cannot exceed line gross ($gross)');
    }
    return FeeLineBreakdown(
      grossMinor: gross,
      lineDiscountMinor: input.lineDiscountMinor,
      allocatedPlanDiscountMinor: 0,
      netMinor: gross - input.lineDiscountMinor,
      labFeeMinor: input.labFeeMinor * input.quantity,
    );
  }

  /// Calculates full plan totals and allocates [planDiscountMinor] pro-rata
  /// across lines by each line's pre-plan net value (deterministic remainder to
  /// the last positive line).
  static PlanFeeBreakdown calculatePlan({
    required List<FeeLineInput> lines,
    int planDiscountMinor = 0,
    bool enforceWholePounds = true,
  }) {
    if (enforceWholePounds) {
      assertWholePounds(planDiscountMinor, field: 'planDiscountMinor');
    } else if (planDiscountMinor < 0) {
      throw ArgumentError('planDiscountMinor cannot be negative');
    }

    final baseLines = lines
        .map((l) => calculateLine(l, enforceWholePounds: enforceWholePounds))
        .toList();

    final grossTotal =
        baseLines.fold<int>(0, (sum, l) => sum + l.grossMinor);
    final lineDiscountsTotal =
        baseLines.fold<int>(0, (sum, l) => sum + l.lineDiscountMinor);
    final subtotalAfterLineDiscounts = grossTotal - lineDiscountsTotal;

    if (planDiscountMinor > subtotalAfterLineDiscounts) {
      throw ArgumentError(
        'planDiscountMinor ($planDiscountMinor) exceeds subtotal ($subtotalAfterLineDiscounts)',
      );
    }

    final adjustedLines = <FeeLineBreakdown>[];
    if (planDiscountMinor == 0 || subtotalAfterLineDiscounts == 0) {
      adjustedLines.addAll(baseLines);
    } else {
      var remainingDiscount = planDiscountMinor;
      final lastPositiveIdx =
          baseLines.lastIndexWhere((l) => l.netMinor > 0);
      for (var i = 0; i < baseLines.length; i++) {
        final line = baseLines[i];
        int share = 0;
        if (line.netMinor > 0) {
          if (i == lastPositiveIdx) {
            share = remainingDiscount;
          } else {
            share = (planDiscountMinor * line.netMinor) ~/
                subtotalAfterLineDiscounts;
            remainingDiscount -= share;
          }
        }
        adjustedLines.add(
          FeeLineBreakdown(
            grossMinor: line.grossMinor,
            lineDiscountMinor: line.lineDiscountMinor,
            allocatedPlanDiscountMinor: share,
            netMinor: line.netMinor - share,
            labFeeMinor: line.labFeeMinor,
          ),
        );
      }
    }

    final netTotal = subtotalAfterLineDiscounts - planDiscountMinor;
    final labTotal =
        adjustedLines.fold<int>(0, (sum, l) => sum + l.labFeeMinor);

    return PlanFeeBreakdown(
      grossTotalMinor: grossTotal,
      lineDiscountsMinor: lineDiscountsTotal,
      planDiscountMinor: planDiscountMinor,
      netTotalMinor: netTotal,
      totalLabFeeMinor: labTotal,
      lines: adjustedLines,
    );
  }

  /// Returns unpaid balance (>= 0) given [planNetMinor] and [paidTotalMinor].
  static int remainingBalanceMinor({
    required int planNetMinor,
    required int paidTotalMinor,
  }) {
    final diff = planNetMinor - paidTotalMinor;
    return diff > 0 ? diff : 0;
  }

  /// Formats integer minor piastres into EGP string, e.g. `12500 -> "125.00"`.
  static String formatMinor(int minor) {
    final neg = minor < 0;
    final abs = minor.abs();
    final pounds = abs ~/ 100;
    final piastres = (abs % 100).toString().padLeft(2, '0');
    return '${neg ? '-' : ''}$pounds.$piastres';
  }
}
