import 'package:drift/drift.dart';

import '../../core/security/audit_logger.dart';
import '../../core/security/role_permission_service.dart';
import '../../core/services/outbox_enqueuer.dart';
import '../../data/local/daos/treasury_dao.dart';
import '../../data/local/database.dart';
import '../enums/sclinic_enums.dart';

class CloseShiftResult {
  const CloseShiftResult({
    required this.shiftId,
    required this.openingCashMinor,
    required this.totalCashInMinor,
    required this.totalCardInMinor,
    required this.totalWalletInMinor,
    required this.totalExpensesOutMinor,
    required this.totalDoctorPayoutsOutMinor,
    required this.totalRefundOutMinor,
    required this.expectedCashMinor,
    required this.countedCashMinor,
    required this.discrepancyMinor,
  });

  final int shiftId;
  final int openingCashMinor;
  final int totalCashInMinor;
  final int totalCardInMinor;
  final int totalWalletInMinor;
  final int totalExpensesOutMinor;
  final int totalDoctorPayoutsOutMinor;
  final int totalRefundOutMinor;
  final int expectedCashMinor;
  final int countedCashMinor;
  final int discrepancyMinor;
}

/// Closes an open shift using Blind Z-Report reconciliation (`RFC-SCL-004`).
class CloseShiftUseCase {
  CloseShiftUseCase({
    required this._db,
    required this._treasuryDao,
    required this._permissionService,
    required this._auditLogger,
    required this._outboxEnqueuer,
    this.onShiftClosedBackup,
  });

  final AppDatabase _db;
  final TreasuryDao _treasuryDao;
  final RolePermissionService _permissionService;
  final AuditLogger _auditLogger;
  final OutboxEnqueuer _outboxEnqueuer;
  final Future<void> Function()? onShiftClosedBackup;

  Future<CloseShiftResult> call({
    required int actorUserId,
    required int shiftId,
    required int countedCashMinor,
    String? closingNotes,
  }) async {
    if (countedCashMinor < 0) {
      throw ArgumentError('countedCashMinor must be >= 0');
    }

    final actor = await _treasuryDao.getUserById(actorUserId);
    if (actor == null) throw StateError('User #$actorUserId not found');
    final shift = await _treasuryDao.getShiftById(shiftId);
    if (shift == null) throw StateError('Shift #$shiftId not found');
    if (shift.status != ShiftStatus.open.dbValue) {
      throw StateError('Shift #$shiftId is already closed');
    }

    _permissionService.assertCashboxAccess(actor, shift.cashboxId);

    final result = await _db.transaction(() async {
      final txs = await _treasuryDao.listTransactionsForShift(shiftId);

      var totalCashIn = 0;
      var totalCardIn = 0;
      var totalWalletIn = 0;
      var totalExpensesOut = 0;
      var totalDoctorPayoutsOut = 0;
      var totalRefundOut = 0;
      var cashExpensesOut = 0;
      var cashDoctorPayoutsOut = 0;

      for (final tx in txs) {
        if (tx.isVoided ||
            tx.category == TransactionCategory.voidReversal.dbValue) {
          continue;
        }
        final isCash = tx.paymentMethod == PaymentMethod.cash.dbValue;
        if (tx.direction == TransactionDirection.inflow.dbValue) {
          if (isCash) {
            totalCashIn += tx.netAmountMinor;
          } else if (tx.paymentMethod == PaymentMethod.card.dbValue) {
            totalCardIn += tx.netAmountMinor;
          } else if (tx.paymentMethod == PaymentMethod.mobileWallet.dbValue) {
            totalWalletIn += tx.netAmountMinor;
          }
        } else if (tx.direction == TransactionDirection.outflow.dbValue) {
          if (tx.category == TransactionCategory.clinicExpense.dbValue ||
              tx.category == TransactionCategory.labFee.dbValue) {
            totalExpensesOut += tx.netAmountMinor;
            if (isCash) cashExpensesOut += tx.netAmountMinor;
          } else if (tx.category == TransactionCategory.doctorPayout.dbValue) {
            totalDoctorPayoutsOut += tx.netAmountMinor;
            if (isCash) cashDoctorPayoutsOut += tx.netAmountMinor;
          } else if (tx.category == TransactionCategory.refund.dbValue &&
              isCash) {
            totalRefundOut += tx.netAmountMinor;
          }
        }
      }

      final expectedCash = shift.openingCashMinor +
          totalCashIn -
          cashExpensesOut -
          cashDoctorPayoutsOut -
          totalRefundOut;
      final discrepancy = countedCashMinor - expectedCash;
      final closedAt = DateTime.now();

      await _treasuryDao.updateShift(
        shiftId,
        ShiftsCompanion(
          closedAt: Value(closedAt),
          expectedCashMinor: Value(expectedCash),
          countedCashMinor: Value(countedCashMinor),
          discrepancyMinor: Value(discrepancy),
          totalCashInMinor: Value(totalCashIn),
          totalCardInMinor: Value(totalCardIn),
          totalWalletInMinor: Value(totalWalletIn),
          totalExpensesOutMinor: Value(totalExpensesOut),
          totalDoctorPayoutsOutMinor: Value(totalDoctorPayoutsOut),
          status: Value(ShiftStatus.closed.dbValue),
          closingNotes: Value(closingNotes),
          updatedAt: Value(closedAt),
        ),
      );

      await _treasuryDao.updateCashboxBalance(
        shift.cashboxId,
        countedCashMinor,
      );

      if (discrepancy != 0) {
        await _auditLogger.log(
          userId: actorUserId,
          action: 'shift_close_discrepancy',
          entityType: 'shift',
          entityId: shiftId,
          details: {
            'expected_cash_minor': expectedCash,
            'counted_cash_minor': countedCashMinor,
            'discrepancy_minor': discrepancy,
          },
          reason: closingNotes,
        );
      }

      final cashbox = await _treasuryDao.getCashboxById(shift.cashboxId);

      await _outboxEnqueuer.enqueueIfLinked(
        entityType: 'shift_close',
        entityUuid: shift.uuid,
        payload: {
          'client_uuid': shift.uuid,
          'cashbox_id': shift.cashboxId,
          if (cashbox?.remoteId != null)
            'remote_cashbox_id': cashbox!.remoteId,
          'device_shift_id': shift.id,
          'cashier_name': actor.fullName,
          'opened_at': shift.openedAt.toUtc().toIso8601String(),
          'closed_at': closedAt.toUtc().toIso8601String(),
          'opening_cash_minor': shift.openingCashMinor,
          'expected_cash_minor': expectedCash,
          'counted_cash_minor': countedCashMinor,
          'discrepancy_minor': discrepancy,
          'total_cash_in_minor': totalCashIn,
          'total_card_in_minor': totalCardIn,
          'total_wallet_in_minor': totalWalletIn,
          'total_expenses_out_minor': totalExpensesOut,
          'total_payouts_out_minor': totalDoctorPayoutsOut,
          'metadata': {
            'total_refund_out_minor': totalRefundOut,
            if (closingNotes != null && closingNotes.trim().isNotEmpty)
              'closing_notes': closingNotes.trim(),
          },
        },
      );

      return CloseShiftResult(
        shiftId: shiftId,
        openingCashMinor: shift.openingCashMinor,
        totalCashInMinor: totalCashIn,
        totalCardInMinor: totalCardIn,
        totalWalletInMinor: totalWalletIn,
        totalExpensesOutMinor: totalExpensesOut,
        totalDoctorPayoutsOutMinor: totalDoctorPayoutsOut,
        totalRefundOutMinor: totalRefundOut,
        expectedCashMinor: expectedCash,
        countedCashMinor: countedCashMinor,
        discrepancyMinor: discrepancy,
      );
    });

    if (onShiftClosedBackup != null) {
      await onShiftClosedBackup!();
    }

    return result;
  }
}
