// ignore_for_file: prefer_initializing_formals
import '../../data/local/database.dart';
import 'license_manager.dart';
import 'license_models.dart';

class LicenseRestrictedException implements Exception {
  const LicenseRestrictedException({
    required this.status,
    required this.message,
  });

  final LicenseStatus status;
  final String message;

  @override
  String toString() => 'LicenseRestrictedException($status): $message';
}

/// Enforces licensing & Dual-Cap operational quotas inside critical domain
/// UseCases and LAN Master pairing (`RFC-SAC-008` §6.1).
class LicensePolicyGuard {
  LicensePolicyGuard({
    required LicenseManager manager,
    required AppDatabase db,
  })  : _manager = manager,
        _db = db,
        _permissive = false;

  /// Test-only constructor that allows legacy domain/E2E tests to run without
  /// provisioning a full license certificate. Production DI MUST use the
  /// default constructor.
  const LicensePolicyGuard.permissiveForTesting()
      : _manager = null,
        _db = null,
        _permissive = true;

  final LicenseManager? _manager;
  final AppDatabase? _db;
  final bool _permissive;

  Future<LicenseEvaluation?> currentEvaluation() async {
    if (_permissive || _manager == null) return null;
    return _manager.evaluate(db: _db, syncDao: _db?.syncDao);
  }

  Future<void> assertCanWrite({required LicenseAction action}) async {
    if (_permissive || _manager == null) return;

    final eval = await _manager.evaluate(db: _db, syncDao: _db?.syncDao);
    if (eval.isOperational) {
      return;
    }

    throw LicenseRestrictedException(
      status: eval.status,
      message: eval.messageAr ??
          'العملية مقيدة — يرجى تفعيل أو تجديد ترخيص SClinic أولاً.',
    );
  }

  Future<void> assertCanPairLanNode(int currentActiveNodeCount) async {
    if (_permissive || _manager == null) return;

    final eval = await _manager.evaluate(db: _db, syncDao: _db?.syncDao);
    if (!eval.isOperational || eval.payload == null) {
      throw LicenseRestrictedException(
        status: eval.status,
        message: eval.messageAr ?? 'الترخيص غير نشط لربط أجهزة LAN فرعية.',
      );
    }

    final maxNodes = eval.payload!.maxLanNodes;
    if (currentActiveNodeCount >= maxNodes) {
      throw LicenseRestrictedException(
        status: LicenseStatus.quotaExceeded,
        message: maxNodes == 0
            ? 'الترخيص الحالي (تجريبي/فردي) لا يدعم ربط أجهزة شبكة محلية LAN فرعية.'
            : 'تم الوصول للحد الأقصى لأجهزة الشبكة المحلية ($maxNodes) المسموح بها في الترخيص.',
      );
    }
  }
}

