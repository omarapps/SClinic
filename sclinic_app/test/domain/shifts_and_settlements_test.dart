import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/core/security/audit_logger.dart';
import 'package:sclinic_app/core/security/role_permission_service.dart';
import 'package:sclinic_app/core/services/outbox_enqueuer.dart';
import 'package:sclinic_app/data/local/database.dart';
import 'package:sclinic_app/data/local/database_seeder.dart';
import 'package:sclinic_app/domain/enums/sclinic_enums.dart';
import 'package:sclinic_app/domain/usecases/close_shift_usecase.dart';
import 'package:sclinic_app/domain/usecases/open_shift_usecase.dart';
import 'package:sclinic_app/domain/usecases/treasury_usecases.dart';

void main() {
  late AppDatabase db;
  late int adminId, cashboxId, providerId, patientId;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await DatabaseSeeder(db).seedIfEmpty();
    final admin = await db.treasuryDao.getUserByUsername('admin');
    adminId = admin!.id;
    cashboxId = admin.assignedCashboxId!;
    providerId = (await db.clinicSetupDao.listActiveProviders()).first.id;
    patientId = await db.clinicalDao.insertPatient(
      PatientsCompanion.insert(
        uuid: 'pat-tr-1',
        patientCode: 'PAT-TR1',
        nameAr: 'نورا طارق',
        phone: '01077778888',
      ),
    );
  });

  tearDown(() async => db.close());

  test('shift open -> payment split -> settlement -> void -> blind Z discrepancy',
      () async {
    final perm = const RolePermissionService();
    final audit = AuditLogger(db);
    final outbox = OutboxEnqueuer(db.syncDao);

    final openShift = OpenShiftUseCase(
      db: db,
      treasuryDao: db.treasuryDao,
      permissionService: perm,
      auditLogger: audit,
    );
    final recordPay = RecordPaymentUseCase(
      db: db,
      treasuryDao: db.treasuryDao,
      clinicalDao: db.clinicalDao,
      setupDao: db.clinicSetupDao,
      permissionService: perm,
      outboxEnqueuer: outbox,
      auditLogger: audit,
    );
    final settleDoc = SettleDoctorUseCase(
      db: db,
      treasuryDao: db.treasuryDao,
      setupDao: db.clinicSetupDao,
      permissionService: perm,
      outboxEnqueuer: outbox,
      auditLogger: audit,
    );
    final voidTx = VoidTransactionUseCase(
      db: db,
      treasuryDao: db.treasuryDao,
      setupDao: db.clinicSetupDao,
      permissionService: perm,
      outboxEnqueuer: outbox,
      auditLogger: audit,
    );
    final closeShift = CloseShiftUseCase(
      db: db,
      treasuryDao: db.treasuryDao,
      permissionService: perm,
      auditLogger: audit,
      outboxEnqueuer: outbox,
    );

    // Must fail before shift opened
    expect(
      () => recordPay(
        RecordPaymentInput(
          actorUserId: adminId,
          patientId: patientId,
          providerId: providerId,
          category: TransactionCategory.patientPayment,
          paymentMethod: PaymentMethod.cash,
          grossAmountMinor: 100000,
        ),
      ),
      throwsA(isA<RequireOpenShiftException>()),
    );

    final shift = await openShift(
      actorUserId: adminId,
      cashboxId: cashboxId,
      openingCashMinor: 50000, // 500 EGP
    );

    // Cash payment 1000 EGP -> 40% doctor (400 EGP), 60% clinic (600 EGP)
    final p1 = await recordPay(
      RecordPaymentInput(
        actorUserId: adminId,
        patientId: patientId,
        providerId: providerId,
        category: TransactionCategory.patientPayment,
        paymentMethod: PaymentMethod.cash,
        grossAmountMinor: 100000,
      ),
    );
    expect(p1.doctorShareMinor, 40000);
    expect(p1.clinicShareMinor, 60000);

    // Card payment 500 EGP -> 200 EGP doctor (should NOT add to expected drawer cash)
    final p2 = await recordPay(
      RecordPaymentInput(
        actorUserId: adminId,
        patientId: patientId,
        providerId: providerId,
        category: TransactionCategory.patientPayment,
        paymentMethod: PaymentMethod.card,
        grossAmountMinor: 50000,
      ),
    );
    expect(p2.doctorShareMinor, 20000);

    // Void card payment -> doctor accrued drops from 60000 to 40000
    await voidTx(
      actorUserId: adminId,
      transactionUuid: p2.uuid,
      reason: 'خطأ في البطاقة',
    );
    final docAfterVoid = await db.clinicSetupDao.getProviderById(providerId);
    expect(docAfterVoid!.accruedBalanceMinor, 40000);

    // Settle 300 EGP cash to doctor -> carryover 100 EGP
    final stl = await settleDoc(
      actorUserId: adminId,
      providerId: providerId,
      paidNowMinor: 30000,
      periodFrom: DateTime.now().subtract(const Duration(days: 7)),
      periodTo: DateTime.now(),
    );
    expect(stl.carryoverBalanceMinor, 10000);

    // Expected drawer cash = 500 + 1000 - 300 = 1200 EGP (120000)
    // Counted 1150 EGP -> -50 EGP (-5000) discrepancy
    final z = await closeShift(
      actorUserId: adminId,
      shiftId: shift.id,
      countedCashMinor: 115000,
    );
    expect(z.expectedCashMinor, 120000);
    expect(z.discrepancyMinor, -5000);
  });
}
