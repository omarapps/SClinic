import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/security/audit_logger.dart';
import '../../core/security/role_permission_service.dart';
import '../../data/local/daos/treasury_dao.dart';
import '../../data/local/database.dart';
import '../enums/sclinic_enums.dart';

class OpenShiftUseCase {
  const OpenShiftUseCase({
    required this._db,
    required this._treasuryDao,
    required this._permissionService,
    required this._auditLogger,
  });

  final AppDatabase _db;
  final TreasuryDao _treasuryDao;
  final RolePermissionService _permissionService;
  final AuditLogger _auditLogger;

  static const _uuid = Uuid();

  Future<Shift> call({
    required int actorUserId,
    required int cashboxId,
    required int openingCashMinor,
  }) async {
    if (openingCashMinor < 0) {
      throw ArgumentError('الرصيد الافتتاحي لا يمكن أن يكون سالباً');
    }
    final actor = await _treasuryDao.getUserById(actorUserId);
    if (actor == null) throw StateError('User #$actorUserId not found');

    _permissionService.assertCapability(
      actor,
      AppCapability.closeOwnShift,
      actionLabel: 'فتح وردية',
    );
    _permissionService.assertCashboxAccess(actor, cashboxId);

    final existingUserShift =
        await _treasuryDao.getOpenShiftForUser(actorUserId);
    if (existingUserShift != null) {
      throw StateError('لدى المستخدم وردية مفتوحة بالفعل (#${existingUserShift.id})');
    }
    final existingBoxShift =
        await _treasuryDao.getOpenShiftForCashbox(cashboxId);
    if (existingBoxShift != null) {
      throw StateError('الخزينة مشغولة بوردية مفتوحة (#${existingBoxShift.id})');
    }

    final shiftId = await _db.transaction(() async {
      final id = await _treasuryDao.insertShift(
        ShiftsCompanion.insert(
          uuid: _uuid.v4(),
          cashboxId: cashboxId,
          userId: actorUserId,
          openedAt: DateTime.now(),
          openingCashMinor: openingCashMinor,
          expectedCashMinor: Value(openingCashMinor),
          status: Value(ShiftStatus.open.dbValue),
        ),
      );
      await _auditLogger.log(
        userId: actorUserId,
        action: 'shift.opened',
        entityType: 'shift',
        entityId: id,
        details: {
          'cashbox_id': cashboxId,
          'opening_cash_minor': openingCashMinor,
        },
      );
      return id;
    });

    return (await _treasuryDao.getShiftById(shiftId))!;
  }
}
