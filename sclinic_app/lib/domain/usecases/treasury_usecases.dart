import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/security/audit_logger.dart';
import '../../core/security/role_permission_service.dart';
import '../../core/services/outbox_enqueuer.dart';
import '../../core/utils/auto_code_generator.dart';
import '../../data/local/daos/clinic_setup_dao.dart';
import '../../data/local/daos/clinical_dao.dart';
import '../../data/local/daos/treasury_dao.dart';
import '../../data/local/database.dart';
import '../enums/sclinic_enums.dart';
import '../services/doctor_commission_engine.dart';

class RequireOpenShiftException implements Exception {
  const RequireOpenShiftException();

  @override
  String toString() =>
      'RequireOpenShiftException: يجب فتح وردية كاشير أولاً قبل تسجيل أي حركة مالية';
}

class RecordPaymentInput {
  const RecordPaymentInput({
    required this.actorUserId,
    required this.patientId,
    this.providerId,
    this.planId,
    this.visitId,
    required this.category,
    required this.paymentMethod,
    required this.grossAmountMinor,
    this.discountMinor = 0,
    this.discountBearer = DiscountBearer.proRata,
    this.labFeeMinor = 0,
    this.referenceNumber,
    this.notes,
  });

  final int actorUserId;
  final int patientId;
  final int? providerId;
  final int? planId;
  final int? visitId;
  final TransactionCategory category;
  final PaymentMethod paymentMethod;
  final int grossAmountMinor;
  final int discountMinor;
  final DiscountBearer discountBearer;
  final int labFeeMinor;
  final String? referenceNumber;
  final String? notes;
}

class RecordPaymentUseCase {
  const RecordPaymentUseCase({
    required this._db,
    required this._treasuryDao,
    required this._clinicalDao,
    required this._setupDao,
    required this._permissionService,
    required this._outboxEnqueuer,
    required this._auditLogger,
  });

  final AppDatabase _db;
  final TreasuryDao _treasuryDao;
  final ClinicalDao _clinicalDao;
  final ClinicSetupDao _setupDao;
  final RolePermissionService _permissionService;
  final OutboxEnqueuer _outboxEnqueuer;
  final AuditLogger _auditLogger;

  static const _uuid = Uuid();

  Future<ClinicTransaction> call(RecordPaymentInput input) async {
    final actor = await _treasuryDao.getUserById(input.actorUserId);
    if (actor == null) throw StateError('User #${input.actorUserId} not found');
    _permissionService.assertCapability(
      actor,
      AppCapability.collectFees,
      actionLabel: 'تحصيل المدفوعات',
    );
    if (input.discountMinor > 0) {
      _permissionService.assertCapability(
        actor,
        AppCapability.voidReceiptOrDiscount,
        actionLabel: 'منح خصم',
      );
    }

    final openShift = await _treasuryDao.getOpenShiftForUser(actor.id);
    if (openShift == null) throw const RequireOpenShiftException();
    _permissionService.assertCashboxAccess(actor, openShift.cashboxId);

    final patient = await _clinicalDao.getPatientById(input.patientId);
    if (patient == null) throw StateError('Patient #${input.patientId} not found');

    final provider = input.providerId != null
        ? await _setupDao.getProviderById(input.providerId!)
        : null;

    late DoctorCommissionSplit split;
    if (provider != null) {
      final commType = CommissionType.fromDbValue(provider.commissionType);
      split = DoctorCommissionEngine.calculate(
        DoctorCommissionInput(
          grossAmountMinor: input.grossAmountMinor,
          discountMinor: input.discountMinor,
          commissionType: commType,
          commissionValue: provider.commissionValue,
          discountBearer: input.discountBearer,
          labFeeMinor:
              provider.labFeeDeductedFirst ? input.labFeeMinor : 0,
        ),
      );
    } else {
      final net = input.grossAmountMinor - input.discountMinor;
      split = DoctorCommissionSplit(
        grossAmountMinor: input.grossAmountMinor,
        discountMinor: input.discountMinor,
        netAmountMinor: net,
        labFeeMinor: input.labFeeMinor,
        clinicShareMinor: net,
        doctorShareMinor: 0,
      );
    }

    final txUuid = _uuid.v4();
    final receiptNum = AutoCodeGenerator.receiptNumber();
    final now = DateTime.now();

    await _db.transaction(() async {
      final txId = await _treasuryDao.insertTransaction(
        ClinicTransactionsCompanion.insert(
          uuid: txUuid,
          receiptNumber: receiptNum,
          shiftId: openShift.id,
          cashboxId: openShift.cashboxId,
          userId: actor.id,
          direction: TransactionDirection.inflow.dbValue,
          category: input.category.dbValue,
          paymentMethod: input.paymentMethod.dbValue,
          grossAmountMinor: input.grossAmountMinor,
          discountMinor: Value(input.discountMinor),
          discountBearer: Value(input.discountBearer.dbValue),
          labFeeMinor: Value(input.labFeeMinor),
          netAmountMinor: split.netAmountMinor,
          clinicShareMinor: Value(split.clinicShareMinor),
          doctorShareMinor: Value(split.doctorShareMinor),
          providerId: Value(input.providerId),
          patientId: Value(input.patientId),
          planId: Value(input.planId),
          visitId: Value(input.visitId),
          referenceNumber: Value(input.referenceNumber),
          notes: Value(input.notes),
          createdAt: Value(now),
        ),
      );

      if (input.paymentMethod == PaymentMethod.cash) {
        final cb = await _treasuryDao.getCashboxById(openShift.cashboxId);
        if (cb != null) {
          await _treasuryDao.updateCashboxBalance(
            cb.id,
            cb.currentBalanceMinor + split.netAmountMinor,
          );
        }
      }

      if (provider != null && split.doctorShareMinor > 0) {
        await _setupDao.updateProvider(
          provider.id,
          ProvidersCompanion(
            accruedBalanceMinor: Value(
              provider.accruedBalanceMinor + split.doctorShareMinor,
            ),
            updatedAt: Value(now),
          ),
        );
      }

      final newPatBal =
          (patient.balanceMinor - split.netAmountMinor).clamp(0, patient.balanceMinor);
      await _clinicalDao.updatePatient(
        patient.id,
        PatientsCompanion(
          balanceMinor: Value(newPatBal),
          updatedAt: Value(now),
        ),
      );

      final cb = await _treasuryDao.getCashboxById(openShift.cashboxId);
      await _outboxEnqueuer.enqueueIfLinked(
        entityType: 'clinic.payment',
        entityUuid: txUuid,
        payload: {
          'client_uuid': txUuid,
          'event_type': 'clinic.payment',
          'occurred_at': now.toUtc().toIso8601String(),
          'shift_client_uuid': openShift.uuid,
          'category': input.category.dbValue,
          'reference_code': receiptNum,
          'payment_method': input.paymentMethod.dbValue,
          'gross_amount_minor': input.grossAmountMinor,
          'discount_minor': input.discountMinor,
          'net_amount_minor': split.netAmountMinor,
          'primary_share_minor': split.clinicShareMinor,
          'counterparty_share_minor': split.doctorShareMinor,
          if (cb?.remoteId != null) 'cashbox_id': cb!.remoteId,
          if (provider?.remotePartyId != null) 'party_id': provider!.remotePartyId,
          'data': {
            'patient_uuid': patient.uuid,
            'provider_remote_id': provider?.remoteId,
            'category': input.category.dbValue,
          },
        },
      );

      await _auditLogger.log(
        userId: actor.id,
        action: 'payment.recorded',
        entityType: 'clinic_transaction',
        entityId: txId,
        details: {
          'receipt': receiptNum,
          'net_minor': split.netAmountMinor,
          'clinic_share': split.clinicShareMinor,
          'doctor_share': split.doctorShareMinor,
        },
      );
    });

    return (await _treasuryDao.getTransactionByUuid(txUuid))!;
  }
}

class VoidTransactionUseCase {
  const VoidTransactionUseCase({
    required this._db,
    required this._treasuryDao,
    required this._setupDao,
    required this._permissionService,
    required this._outboxEnqueuer,
    required this._auditLogger,
  });

  final AppDatabase _db;
  final TreasuryDao _treasuryDao;
  final ClinicSetupDao _setupDao;
  final RolePermissionService _permissionService;
  final OutboxEnqueuer _outboxEnqueuer;
  final AuditLogger _auditLogger;

  static const _uuid = Uuid();

  Future<ClinicTransaction> call({
    required int actorUserId,
    required String transactionUuid,
    required String reason,
  }) async {
    if (reason.trim().isEmpty) throw ArgumentError('سبب الإلغاء مطلوب');
    final actor = await _treasuryDao.getUserById(actorUserId);
    if (actor == null) throw StateError('User #$actorUserId not found');
    _permissionService.assertCapability(
      actor,
      AppCapability.voidReceiptOrDiscount,
      actionLabel: 'إلغاء الإيصالات',
    );

    final orig = await _treasuryDao.getTransactionByUuid(transactionUuid);
    if (orig == null) throw StateError('Transaction $transactionUuid not found');
    if (orig.isVoided) throw StateError('الحركة ملغاة بالفعل');

    final revUuid = _uuid.v4();
    final now = DateTime.now();
    final oppDir = orig.direction == TransactionDirection.inflow.dbValue
        ? TransactionDirection.outflow.dbValue
        : TransactionDirection.inflow.dbValue;

    await _db.transaction(() async {
      await _treasuryDao.markTransactionVoided(orig.id, revUuid);
      await _treasuryDao.insertTransaction(
        ClinicTransactionsCompanion.insert(
          uuid: revUuid,
          receiptNumber: 'VOID-${now.microsecondsSinceEpoch}',
          shiftId: orig.shiftId,
          cashboxId: orig.cashboxId,
          userId: actor.id,
          direction: oppDir,
          category: TransactionCategory.voidReversal.dbValue,
          paymentMethod: orig.paymentMethod,
          grossAmountMinor: orig.grossAmountMinor,
          discountMinor: Value(orig.discountMinor),
          netAmountMinor: orig.netAmountMinor,
          clinicShareMinor: Value(-orig.clinicShareMinor),
          doctorShareMinor: Value(-orig.doctorShareMinor),
          providerId: Value(orig.providerId),
          patientId: Value(orig.patientId),
          notes: Value('إلغاء ${orig.receiptNumber}: ${reason.trim()}'),
        ),
      );

      if (orig.paymentMethod == PaymentMethod.cash.dbValue) {
        final cb = await _treasuryDao.getCashboxById(orig.cashboxId);
        if (cb != null) {
          final delta = orig.direction == TransactionDirection.inflow.dbValue
              ? -orig.netAmountMinor
              : orig.netAmountMinor;
          await _treasuryDao.updateCashboxBalance(
            cb.id,
            cb.currentBalanceMinor + delta,
          );
        }
      }

      if (orig.providerId != null && orig.doctorShareMinor > 0) {
        final doc = await _setupDao.getProviderById(orig.providerId!);
        if (doc != null) {
          await _setupDao.updateProvider(
            doc.id,
            ProvidersCompanion(
              accruedBalanceMinor:
                  Value(doc.accruedBalanceMinor - orig.doctorShareMinor),
              updatedAt: Value(now),
            ),
          );
        }
      }

      await _outboxEnqueuer.enqueueIfLinked(
        entityType: 'transaction_void',
        entityUuid: orig.uuid,
        payload: {
          'original_client_uuid': orig.uuid,
          'void_client_uuid': revUuid,
          'reason': reason.trim(),
          'occurred_at': now.toUtc().toIso8601String(),
        },
      );

      await _auditLogger.log(
        userId: actor.id,
        action: 'void_tx',
        entityType: 'clinic_transaction',
        entityId: orig.id,
        reason: reason.trim(),
      );
    });

    return (await _treasuryDao.getTransactionByUuid(revUuid))!;
  }
}

class RecordExpenseUseCase {
  const RecordExpenseUseCase({
    required this._db,
    required this._treasuryDao,
    required this._permissionService,
    required this._outboxEnqueuer,
    required this._auditLogger,
  });

  final AppDatabase _db;
  final TreasuryDao _treasuryDao;
  final RolePermissionService _permissionService;
  final OutboxEnqueuer _outboxEnqueuer;
  final AuditLogger _auditLogger;

  static const _uuid = Uuid();

  Future<ClinicTransaction> call({
    required int actorUserId,
    required int amountMinor,
    required TransactionCategory category, // clinicExpense or labFee
    PaymentMethod paymentMethod = PaymentMethod.cash,
    int? remoteExpenseAccountId,
    String? notes,
  }) async {
    if (amountMinor <= 0) throw ArgumentError('قيمة المصروف يجب أن تكون موجبة');
    final actor = await _treasuryDao.getUserById(actorUserId);
    if (actor == null) throw StateError('User #$actorUserId not found');
    final openShift = await _treasuryDao.getOpenShiftForUser(actor.id);
    if (openShift == null) throw const RequireOpenShiftException();
    _permissionService.assertCashboxAccess(actor, openShift.cashboxId);

    final uuid = _uuid.v4();
    final rcpt = AutoCodeGenerator.receiptNumber();
    final now = DateTime.now();

    await _db.transaction(() async {
      final id = await _treasuryDao.insertTransaction(
        ClinicTransactionsCompanion.insert(
          uuid: uuid,
          receiptNumber: rcpt,
          shiftId: openShift.id,
          cashboxId: openShift.cashboxId,
          userId: actor.id,
          direction: TransactionDirection.outflow.dbValue,
          category: category.dbValue,
          paymentMethod: paymentMethod.dbValue,
          grossAmountMinor: amountMinor,
          netAmountMinor: amountMinor,
          remoteExpenseAccountId: Value(remoteExpenseAccountId),
          notes: Value(notes),
          createdAt: Value(now),
        ),
      );

      if (paymentMethod == PaymentMethod.cash) {
        final cb = await _treasuryDao.getCashboxById(openShift.cashboxId);
        if (cb != null) {
          await _treasuryDao.updateCashboxBalance(
            cb.id,
            cb.currentBalanceMinor - amountMinor,
          );
        }
      }

      await _outboxEnqueuer.enqueueIfLinked(
        entityType: 'clinic.expense',
        entityUuid: uuid,
        payload: {
          'client_uuid': uuid,
          'event_type': 'clinic.expense',
          'occurred_at': now.toUtc().toIso8601String(),
          'shift_client_uuid': openShift.uuid,
          'category': category.dbValue,
          'payment_method': paymentMethod.dbValue,
          'net_amount_minor': amountMinor,
          'expense_account_id': ?remoteExpenseAccountId,
          'data': {'notes': notes},
        },
      );

      await _auditLogger.log(
        userId: actor.id,
        action: 'expense.recorded',
        entityType: 'clinic_transaction',
        entityId: id,
        details: {'amount_minor': amountMinor, 'category': category.dbValue},
      );
    });

    return (await _treasuryDao.getTransactionByUuid(uuid))!;
  }
}

class SettleDoctorUseCase {
  const SettleDoctorUseCase({
    required this._db,
    required this._treasuryDao,
    required this._setupDao,
    required this._permissionService,
    required this._outboxEnqueuer,
    required this._auditLogger,
  });

  final AppDatabase _db;
  final TreasuryDao _treasuryDao;
  final ClinicSetupDao _setupDao;
  final RolePermissionService _permissionService;
  final OutboxEnqueuer _outboxEnqueuer;
  final AuditLogger _auditLogger;

  static const _uuid = Uuid();

  Future<DoctorSettlement> call({
    required int actorUserId,
    required int providerId,
    required int paidNowMinor,
    required DateTime periodFrom,
    required DateTime periodTo,
    PaymentMethod paymentMethod = PaymentMethod.cash,
    String? notes,
  }) async {
    if (paidNowMinor < 0) throw ArgumentError('المبلغ المدفوع لا يمكن أن يكون سالباً');
    final actor = await _treasuryDao.getUserById(actorUserId);
    if (actor == null) throw StateError('User #$actorUserId not found');
    _permissionService.assertCapability(
      actor,
      AppCapability.settleDoctors,
      actionLabel: 'تسوية مستحقات الأطباء',
    );
    final openShift = await _treasuryDao.getOpenShiftForUser(actor.id);
    if (openShift == null) throw const RequireOpenShiftException();
    _permissionService.assertCashboxAccess(actor, openShift.cashboxId);

    final doc = await _setupDao.getProviderById(providerId);
    if (doc == null) throw StateError('Provider #$providerId not found');

    final txs = await _treasuryDao.listTransactionsForProvider(
      providerId,
      from: periodFrom,
      to: periodTo,
    );
    final grossCollected =
        txs.fold<int>(0, (s, t) => s + t.grossAmountMinor);
    final discounts = txs.fold<int>(0, (s, t) => s + t.discountMinor);
    final clinicComm = txs.fold<int>(0, (s, t) => s + t.clinicShareMinor);
    final labDed = txs.fold<int>(0, (s, t) => s + t.labFeeMinor);
    final netPayable = doc.accruedBalanceMinor;
    if (paidNowMinor > netPayable) {
      throw ArgumentError(
        'المبلغ المصروف ($paidNowMinor) أكبر من الرصيد المستحق للطبيب ($netPayable)',
      );
    }
    final carryover = netPayable - paidNowMinor;
    final stlUuid = _uuid.v4();
    final txUuid = _uuid.v4();
    final stlNum = AutoCodeGenerator.settlementNumber();
    final now = DateTime.now();

    late DoctorSettlement created;
    await _db.transaction(() async {
      final txId = await _treasuryDao.insertTransaction(
        ClinicTransactionsCompanion.insert(
          uuid: txUuid,
          receiptNumber: AutoCodeGenerator.receiptNumber(),
          shiftId: openShift.id,
          cashboxId: openShift.cashboxId,
          userId: actor.id,
          direction: TransactionDirection.outflow.dbValue,
          category: TransactionCategory.doctorPayout.dbValue,
          paymentMethod: paymentMethod.dbValue,
          grossAmountMinor: paidNowMinor,
          netAmountMinor: paidNowMinor,
          providerId: Value(providerId),
          notes: Value('تسوية مستحقات ${doc.nameAr} ($stlNum)'),
          createdAt: Value(now),
        ),
      );

      final stlId = await _treasuryDao.insertDoctorSettlement(
        DoctorSettlementsCompanion.insert(
          uuid: stlUuid,
          settlementNumber: stlNum,
          providerId: providerId,
          shiftId: openShift.id,
          userId: actor.id,
          transactionId: txId,
          periodFrom: periodFrom,
          periodTo: periodTo,
          grossCollectedMinor: grossCollected,
          discountsMinor: discounts,
          clinicCommissionMinor: clinicComm,
          labFeeDeductionMinor: Value(labDed),
          netPayableMinor: netPayable,
          paidNowMinor: paidNowMinor,
          carryoverBalanceMinor: carryover,
          paymentMethod: paymentMethod.dbValue,
          notes: Value(notes),
        ),
      );

      await _setupDao.updateProvider(
        providerId,
        ProvidersCompanion(
          accruedBalanceMinor: Value(carryover),
          updatedAt: Value(now),
        ),
      );

      if (paymentMethod == PaymentMethod.cash) {
        final cb = await _treasuryDao.getCashboxById(openShift.cashboxId);
        if (cb != null) {
          await _treasuryDao.updateCashboxBalance(
            cb.id,
            cb.currentBalanceMinor - paidNowMinor,
          );
        }
      }

      await _outboxEnqueuer.enqueueIfLinked(
        entityType: 'clinic.doctor_settlement',
        entityUuid: stlUuid,
        payload: {
          'client_uuid': stlUuid,
          'event_type': 'clinic.doctor_settlement',
          'occurred_at': now.toUtc().toIso8601String(),
          'shift_client_uuid': openShift.uuid,
          'amount_minor': paidNowMinor,
          'payment_method': paymentMethod.dbValue,
          if (doc.remotePartyId != null) 'party_id': doc.remotePartyId,
          'data': {
            'settlement_number': stlNum,
            'provider_remote_id': doc.remoteId,
            'paid_now_minor': paidNowMinor,
            'carryover_balance_minor': carryover,
          },
        },
      );

      await _auditLogger.log(
        userId: actor.id,
        action: 'doctor.settled',
        entityType: 'doctor_settlement',
        entityId: stlId,
        details: {'provider_id': providerId, 'paid_now_minor': paidNowMinor},
      );

      created = (await _treasuryDao.listDoctorSettlements(
        providerId: providerId,
      ))
          .firstWhere((s) => s.id == stlId);
    });

    return created;
  }
}

class IssueConsumableUseCase {
  const IssueConsumableUseCase({
    required this._db,
    required this._treasuryDao,
    required this._outboxEnqueuer,
  });

  final AppDatabase _db;
  final TreasuryDao _treasuryDao;
  final OutboxEnqueuer _outboxEnqueuer;

  static const _uuid = Uuid();

  Future<void> call({
    required int itemId,
    required int quantity,
    required int issuedByUserId,
    int? visitId,
    int? providerId,
  }) async {
    if (quantity <= 0) throw ArgumentError('الكمية يجب أن تكون موجبة');
    final items = await _treasuryDao.listConsumables();
    final item = items.firstWhere((i) => i.id == itemId);
    if (item.stockOnHand < quantity) {
      throw StateError('الرصيد المتاح (${item.stockOnHand}) أقل من الكمية المطلوبة ($quantity)');
    }
    final uuid = _uuid.v4();
    final now = DateTime.now();

    await _db.transaction(() async {
      await _treasuryDao.insertConsumableIssue(
        ConsumableIssuesCompanion.insert(
          uuid: uuid,
          itemId: itemId,
          visitId: Value(visitId),
          providerId: Value(providerId),
          quantity: quantity,
          unitCostMinor: Value(item.costPriceMinor),
          issuedByUserId: issuedByUserId,
          issuedAt: Value(now),
        ),
      );
      await _treasuryDao.adjustConsumableStock(
        itemId,
        item.stockOnHand - quantity,
      );
      await _outboxEnqueuer.enqueueIfLinked(
        entityType: 'clinic.consumable_issue',
        entityUuid: uuid,
        payload: {
          'client_uuid': uuid,
          'event_type': 'clinic.consumable_issue',
          'occurred_at': now.toUtc().toIso8601String(),
          'data': {
            'visit_id': visitId,
            'items': [
              {
                'remote_product_id': item.remoteProductId,
                'barcode': item.barcode,
                'qty': quantity,
              },
            ],
          },
        },
      );
    });
  }
}
