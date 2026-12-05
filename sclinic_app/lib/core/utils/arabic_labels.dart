import 'package:flutter/material.dart';

/// Arabic UI labels & badge helpers so raw DB enum strings never leak to users.
abstract final class ArabicLabels {
  static String egp(int minor, {bool withUnit = true}) {
    final val = (minor / 100).toStringAsFixed(2);
    return withUnit ? '$val ج.م' : val;
  }

  static String role(String dbRole) => switch (dbRole) {
        'owner' => 'مدير العيادة',
        'receptionist' => 'موظف استقبال',
        'doctor' => 'طبيب أسنان',
        'assistant' => 'مساعد طبيب',
        'cashier' => 'أمين خزينة',
        'accountant' => 'محاسب',
        _ => dbRole,
      };

  static String specialty(String spec) => switch (spec) {
        'general_dentistry' => 'طب الأسنان العام',
        'oral_surgery' => 'جراحة الفم والأسنان',
        'orthodontics' => 'تقويم الأسنان',
        'endodontics' => 'علاج الجذور والأعصاب',
        'periodontics' => 'طب وجراحة اللثة',
        'prosthodontics' => 'التركيبات السنية',
        'pediatric_dentistry' => 'طب أسنان الأطفال',
        'cosmetic_dentistry' => 'تجميل الأسنان',
        'dental_radiology' => 'أشعة الفم والأسنان',
        'dental_implantology' => 'زراعة الأسنان',
        _ => spec,
      };

  static String appointmentStatus(String status) => switch (status) {
        'scheduled' => 'محجوز',
        'confirmed' => 'مؤكد',
        'checked_in' => 'حضر بالاستقبال',
        'in_progress' => 'بالعيادة الآن',
        'completed' => 'مكتمل',
        'cancelled' => 'ملغي',
        'no_show' => 'لم يحضر',
        _ => status,
      };

  static (String label, Color color) appointmentStatusBadge(String status) =>
      switch (status) {
        'scheduled' => ('محجوز', const Color(0xFF0284C7)),
        'confirmed' => ('مؤكد', const Color(0xFF0F766E)),
        'checked_in' => ('بالانتظار', const Color(0xFFD97706)),
        'in_progress' => ('في الجلسة', const Color(0xFF7C3AED)),
        'completed' => ('مكتمل', const Color(0xFF15803D)),
        'cancelled' => ('ملغي', const Color(0xFFDC2626)),
        'no_show' => ('لم يحضر', const Color(0xFF64748B)),
        _ => (status, Colors.grey),
      };

  static String visitStatus(String status) => switch (status) {
        'waiting' => 'في الانتظار',
        'in_treatment' => 'في الجلسة',
        'finished' => 'انتهت الزيارة',
        'no_show' => 'لم يحضر',
        'cancelled' => 'ملغاة',
        _ => status,
      };

  static String visitType(String type) => switch (type) {
        'first_visit' => 'كشف جديد',
        'follow_up' => 'متابعة',
        'emergency' => 'طوارئ',
        'review' => 'استشارة / مراجعة',
        _ => type,
      };

  static String toothStatus(String status) => switch (status) {
        'sound' => 'سليم',
        'carious' => 'تسوس',
        'restored' => 'حشو',
        'missing' => 'مفقود',
        'extracted' => 'مخلوع',
        'implant' => 'زراعة',
        'crown' => 'طربوش',
        'bridge' => 'جسر',
        'root_canal' => 'علاج جذور',
        _ => status,
      };

  static Color toothStatusColor(String status) => switch (status) {
        'sound' => const Color(0xFFE2E8F0),
        'carious' => const Color(0xFFDC2626),
        'restored' => const Color(0xFF2563EB),
        'missing' => const Color(0xFF94A3B8),
        'extracted' => const Color(0xFF475569),
        'implant' => const Color(0xFF0D9488),
        'crown' => const Color(0xFFD97706),
        'bridge' => const Color(0xFF9333EA),
        'root_canal' => const Color(0xFFEA580C),
        _ => Colors.grey,
      };

  static String paymentMethod(String method) => switch (method) {
        'cash' => 'نقدي (كاش)',
        'card' => 'بطاقة بنكية',
        'mobile_wallet' => 'محفظة إلكترونية',
        _ => method,
      };

  static String transactionCategory(String cat) => switch (cat) {
        'patient_payment' => 'سداد مريض',
        'plan_deposit' => 'مقدم خطة علاج',
        'debt_collection' => 'تحصيل مديونية',
        'refund' => 'استرداد',
        'doctor_payout' => 'صرف مستحقات طبيب',
        'clinic_expense' => 'مصروف عيادة',
        'lab_fee' => 'مصروف معمل أسنان',
        'consumable_sale' => 'بيع مستلزمات',
        'void_reversal' => 'قيد عكسي (إلغاء)',
        _ => cat,
      };

  static String commissionType(String type) => switch (type) {
        'percentage' => 'نسبة مئوية %',
        'fixed_per_procedure' => 'مبلغ ثابت / إجراء',
        'percentage_after_lab_fee' => 'نسبة % بعد خصم المعمل',
        _ => type,
      };

  static String discountBearer(String bearer) => switch (bearer) {
        'pro_rata' => 'تناسب (العيادة والطبيب)',
        'clinic_only' => 'تتحمله العيادة فقط',
        'doctor_only' => 'يتحمله الطبيب فقط',
        _ => bearer,
      };

  static String reminderStatus(String status) => switch (status) {
        'pending' => 'مجدول',
        'queued' => 'في طابور الإرسال',
        'dispatched' => 'تم الإرسال عبر AnswerMachine',
        'sent' => 'تم التسليم',
        'failed' => 'فشل الإرسال',
        'cancelled' => 'ملغي',
        _ => status,
      };

  static String dayOfWeek(int day) => switch (day) {
        DateTime.saturday => 'السبت',
        DateTime.sunday => 'الأحد',
        DateTime.monday => 'الإثنين',
        DateTime.tuesday => 'الثلاثاء',
        DateTime.wednesday => 'الأربعاء',
        DateTime.thursday => 'الخميس',
        DateTime.friday => 'الجمعة',
        _ => '$day',
      };

  static String shiftStatus(String status) => switch (status) {
        'open' => 'مفتوحة',
        'closed' => 'مغلقة',
        'synced' => 'مُرحّلة',
        _ => status,
      };

  static String gender(String dbGender) => switch (dbGender) {
        'male' => 'ذكر',
        'female' => 'أنثى',
        'other' => 'أخرى',
        'prefer_not_to_say' => 'غير محدد',
        _ => dbGender,
      };

  static DateTime? dateOfBirthFromAge(
    int? ageYears, {
    DateTime? referenceDate,
  }) {
    if (ageYears == null || ageYears < 0 || ageYears > 120) return null;
    final ref = referenceDate ?? DateTime.now();
    return DateTime(ref.year - ageYears, ref.month, ref.day);
  }

  static int? ageFromDateOfBirth(
    DateTime? dob, {
    DateTime? referenceDate,
  }) {
    if (dob == null) return null;
    final ref = referenceDate ?? DateTime.now();
    var age = ref.year - dob.year;
    if (ref.month < dob.month ||
        (ref.month == dob.month && ref.day < dob.day)) {
      age--;
    }
    return age < 0 ? 0 : age;
  }

  static String? ageLabel(
    DateTime? dob, {
    DateTime? referenceDate,
  }) {
    final age = ageFromDateOfBirth(dob, referenceDate: referenceDate);
    if (age == null) return null;
    if (age == 0) return 'أقل من سنة';
    return '$age سنة';
  }
}
