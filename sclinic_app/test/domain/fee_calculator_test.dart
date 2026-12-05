import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/domain/services/fee_calculator.dart';

void main() {
  group('FeeCalculator', () {
    test('assertWholePounds accepts multiples of 100 minor and rejects fractions', () {
      expect(() => FeeCalculator.assertWholePounds(0), returnsNormally);
      expect(() => FeeCalculator.assertWholePounds(30000), returnsNormally);
      expect(() => FeeCalculator.assertWholePounds(1050), throwsArgumentError);
      expect(() => FeeCalculator.assertWholePounds(-100), throwsArgumentError);
    });

    test('calculateLine multiplies unit fee by quantity minus discount', () {
      final res = FeeCalculator.calculateLine(
        const FeeLineInput(
          unitFeeMinor: 80000,
          quantity: 2,
          lineDiscountMinor: 10000,
          labFeeMinor: 5000,
        ),
      );
      expect(res.grossMinor, 160000);
      expect(res.lineDiscountMinor, 10000);
      expect(res.netMinor, 150000);
      expect(res.labFeeMinor, 10000);
    });

    test('calculateLine rejects discount greater than gross or quantity < 1', () {
      expect(
        () => FeeCalculator.calculateLine(
          const FeeLineInput(unitFeeMinor: 50000, lineDiscountMinor: 60000),
        ),
        throwsArgumentError,
      );
      expect(
        () => FeeCalculator.calculateLine(
          const FeeLineInput(unitFeeMinor: 50000, quantity: 0),
        ),
        throwsArgumentError,
      );
    });

    test('calculatePlan distributes plan discount pro-rata without losing a piastre', () {
      final breakdown = FeeCalculator.calculatePlan(
        lines: const [
          FeeLineInput(unitFeeMinor: 100000),
          FeeLineInput(unitFeeMinor: 200000),
          FeeLineInput(unitFeeMinor: 300000),
        ],
        planDiscountMinor: 10000, // 100 EGP across 6000 EGP -> 1666 + 3333 + 5001
      );
      expect(breakdown.grossTotalMinor, 600000);
      expect(breakdown.netTotalMinor, 590000);
      final sumAlloc = breakdown.lines
          .fold<int>(0, (s, l) => s + l.allocatedPlanDiscountMinor);
      expect(sumAlloc, 10000);
      final sumNet = breakdown.lines.fold<int>(0, (s, l) => s + l.netMinor);
      expect(sumNet, breakdown.netTotalMinor);
    });

    test('remainingBalanceMinor never returns negative', () {
      expect(
        FeeCalculator.remainingBalanceMinor(
          planNetMinor: 300000,
          paidTotalMinor: 120000,
        ),
        180000,
      );
      expect(
        FeeCalculator.remainingBalanceMinor(
          planNetMinor: 300000,
          paidTotalMinor: 350000,
        ),
        0,
      );
    });

    test('formatMinor renders EGP with 2 decimals', () {
      expect(FeeCalculator.formatMinor(0), '0.00');
      expect(FeeCalculator.formatMinor(12550), '125.50');
      expect(FeeCalculator.formatMinor(-30000), '-300.00');
    });
  });
}
