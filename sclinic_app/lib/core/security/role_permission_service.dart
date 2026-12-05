import 'dart:convert';

import '../../data/local/database.dart';
import '../../domain/enums/sclinic_enums.dart';

enum AppCapability {
  manageBookingsAndQueue,
  managePatients,
  viewClinicalNotes,
  chartOdontogramAndPlans,
  signSoapAndPrescriptions,
  collectFees,
  viewAllCashboxes,
  closeOwnShift,
  viewExpectedCashDuringShift,
  voidReceiptOrDiscount,
  settleDoctors,
  manageClinicSetup,
  viewFinancialReports,
  manageCloudAndSystem,
}

class CapabilityMeta {
  const CapabilityMeta({
    required this.capability,
    required this.titleAr,
    required this.descriptionAr,
    required this.groupAr,
  });

  final AppCapability capability;
  final String titleAr;
  final String descriptionAr;
  final String groupAr;
}

const List<CapabilityMeta> kAllCapabilitiesMeta = [
  CapabilityMeta(
    capability: AppCapability.manageBookingsAndQueue,
    titleAr: 'الحجوزات وطابور الانتظار',
    descriptionAr: 'حجز المواعيد وإعادة الجدولة وتسجيل الحضور والطابور والتذكيرات',
    groupAr: 'الاستقبال والمواعيد',
  ),
  CapabilityMeta(
    capability: AppCapability.managePatients,
    titleAr: 'ملفات المرضى',
    descriptionAr: 'تسجيل المرضى وتحديث البيانات والتاريخ المرضي والتنبيهات',
    groupAr: 'الاستقبال والمواعيد',
  ),
  CapabilityMeta(
    capability: AppCapability.viewClinicalNotes,
    titleAr: 'الاطلاع على الملاحظات السريرية (SOAP)',
    descriptionAr: 'عرض ملاحظات الطبيب والوصفات الطبية والمرفقات السريرية',
    groupAr: 'العمل الطبي والأسنان',
  ),
  CapabilityMeta(
    capability: AppCapability.chartOdontogramAndPlans,
    titleAr: 'مخطط الأسنان وخطط العلاج',
    descriptionAr: 'تسجيل حالة الأسنان وبناء واعتماد وتنفيذ خطط العلاج',
    groupAr: 'العمل الطبي والأسنان',
  ),
  CapabilityMeta(
    capability: AppCapability.signSoapAndPrescriptions,
    titleAr: 'توقيع الملاحظات والروشتات',
    descriptionAr: 'اعتماد وتوقيع ملاحظات SOAP وإصدار الروشتات والإقرارات',
    groupAr: 'العمل الطبي والأسنان',
  ),
  CapabilityMeta(
    capability: AppCapability.collectFees,
    titleAr: 'تحصيل الرسوم والمدفوعات',
    descriptionAr: 'تحصيل مدفوعات المرضى والأقساط وإصدار الإيصالات',
    groupAr: 'الماليات والخزائن',
  ),
  CapabilityMeta(
    capability: AppCapability.closeOwnShift,
    titleAr: 'فتح وإغلاق الوردية (Z-Report)',
    descriptionAr: 'فتح وردية على الخزينة المخصصة وإغلاقها بالجرد الأعمى',
    groupAr: 'الماليات والخزائن',
  ),
  CapabilityMeta(
    capability: AppCapability.viewAllCashboxes,
    titleAr: 'الاطلاع على جميع الخزائن',
    descriptionAr: 'مراجعة أرصدة وورديات كافة خزائن العيادة',
    groupAr: 'الماليات والخزائن',
  ),
  CapabilityMeta(
    capability: AppCapability.viewExpectedCashDuringShift,
    titleAr: 'رؤية النقدية المتوقعة أثناء الوردية',
    descriptionAr: 'عرض الرصيد الدفتري المتوقع قبل تنفيذ الجرد الأعمى',
    groupAr: 'الماليات والخزائن',
  ),
  CapabilityMeta(
    capability: AppCapability.voidReceiptOrDiscount,
    titleAr: 'إلغاء الإيصالات والاسترداد والخصومات',
    descriptionAr: 'إلغاء الحركات المالية وإصدار الاستردادات ومنح الخصومات',
    groupAr: 'الماليات والخزائن',
  ),
  CapabilityMeta(
    capability: AppCapability.settleDoctors,
    titleAr: 'تسوية وصرف مستحقات الأطباء',
    descriptionAr: 'حساب وصرف حصص الأطباء ومراجعة حساباتهم',
    groupAr: 'الماليات والخزائن',
  ),
  CapabilityMeta(
    capability: AppCapability.viewFinancialReports,
    titleAr: 'التقارير المالية والتحليلات',
    descriptionAr: 'الوصول إلى تقارير الإيرادات والأطباء ونسب الحضور',
    groupAr: 'الماليات والخزائن',
  ),
  CapabilityMeta(
    capability: AppCapability.manageClinicSetup,
    titleAr: 'إعدادات الأطباء والكراسي والخدمات',
    descriptionAr: 'إدارة جدول الأطباء وكراسي الأسنان وقائمة الخدمات والأسعار',
    groupAr: 'إدارة العيادة والنظام',
  ),
  CapabilityMeta(
    capability: AppCapability.manageCloudAndSystem,
    titleAr: 'إدارة النظام والمستخدمين والأمان',
    descriptionAr: 'إدارة المستخدمين والصلاحيات والنسخ الاحتياطي والربط السحابي',
    groupAr: 'إدارة العيادة والنظام',
  ),
];

class UnauthorizedCashboxAccessException implements Exception {
  const UnauthorizedCashboxAccessException(this.message);
  final String message;

  @override
  String toString() => 'UnauthorizedCashboxAccessException: $message';
}

class InsufficientPermissionException implements Exception {
  const InsufficientPermissionException(this.message);
  final String message;

  @override
  String toString() => 'InsufficientPermissionException: $message';
}

/// Enforces SClinic 6-role RBAC matrix (`SCL-T23` / `RFC-SCL-005`).
class RolePermissionService {
  const RolePermissionService();

  bool hasCapability(UserRole role, AppCapability capability) {
    return switch (role) {
      UserRole.owner => true,
      UserRole.receptionist => switch (capability) {
          AppCapability.manageBookingsAndQueue ||
          AppCapability.managePatients ||
          AppCapability.collectFees ||
          AppCapability.closeOwnShift =>
            true,
          _ => false,
        },
      UserRole.doctor => switch (capability) {
          AppCapability.manageBookingsAndQueue ||
          AppCapability.managePatients ||
          AppCapability.viewClinicalNotes ||
          AppCapability.chartOdontogramAndPlans ||
          AppCapability.signSoapAndPrescriptions =>
            true,
          _ => false,
        },
      UserRole.assistant => switch (capability) {
          AppCapability.manageBookingsAndQueue ||
          AppCapability.managePatients ||
          AppCapability.chartOdontogramAndPlans =>
            true,
          _ => false,
        },
      UserRole.cashier => switch (capability) {
          AppCapability.managePatients ||
          AppCapability.collectFees ||
          AppCapability.closeOwnShift =>
            true,
          _ => false,
        },
      UserRole.accountant => switch (capability) {
          AppCapability.collectFees ||
          AppCapability.viewAllCashboxes ||
          AppCapability.closeOwnShift ||
          AppCapability.viewExpectedCashDuringShift ||
          AppCapability.voidReceiptOrDiscount ||
          AppCapability.settleDoctors ||
          AppCapability.viewFinancialReports =>
            true,
          _ => false,
        },
    };
  }

  void assertCapability(User actor, AppCapability capability, {String? actionLabel}) {
    if (!hasUserCapability(actor, capability)) {
      throw InsufficientPermissionException(
        'ليس لدى المستخدم "${actor.fullName}" صلاحية ${actionLabel ?? capability.name}.',
      );
    }
  }

  /// Ensures cashiers/receptionists can ONLY access their own `assignedCashboxId`,
  /// while clinical-only roles (doctor/assistant) have zero cashbox access.
  void assertCashboxAccess(User actor, int targetCashboxId) {
    final role = UserRole.fromDbValue(actor.role);
    if (role == UserRole.doctor || role == UserRole.assistant) {
      throw const UnauthorizedCashboxAccessException(
        'الدور الطبي ليس لديه صلاحية الوصول للخزائن المالية.',
      );
    }
    if ((role == UserRole.cashier || role == UserRole.receptionist) &&
        actor.assignedCashboxId != targetCashboxId) {
      throw UnauthorizedCashboxAccessException(
        'غير مصرح للمستخدم "${actor.username}" بالوصول لخزينة أخرى (#$targetCashboxId).',
      );
    }
  }

  bool canViewExpectedCash(UserRole role) =>
      hasCapability(role, AppCapability.viewExpectedCashDuringShift);

  bool hasCustomPermissions(User user) =>
      _parseCustomConfig(user.permissionsJson) != null;

  bool hasUserCapability(User user, AppCapability capability) {
    final role = UserRole.fromDbValue(user.role);
    if (role == UserRole.owner) return true;
    final customSet = _parseCustomConfig(user.permissionsJson);
    if (customSet != null) {
      return customSet.contains(capability.name);
    }
    return hasCapability(role, capability);
  }

  Set<AppCapability> effectiveCapabilities(User user) {
    return AppCapability.values
        .where((c) => hasUserCapability(user, c))
        .toSet();
  }

  static String encodeCustomPermissions(Set<AppCapability> capabilities) {
    return jsonEncode({
      'custom': true,
      'capabilities': capabilities.map((e) => e.name).toList(),
    });
  }

  static const String defaultPermissionsJson = '[]';

  Set<String>? _parseCustomConfig(String raw) {
    if (raw.isEmpty || raw == '[]') return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> && decoded['custom'] == true) {
        final list = decoded['capabilities'];
        if (list is List) {
          return list.map((e) => e.toString()).toSet();
        }
      }
    } catch (_) {
      return null;
    }
    return null;
  }
}
