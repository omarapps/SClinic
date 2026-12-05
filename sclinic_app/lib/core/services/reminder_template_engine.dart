import 'dart:convert';

import '../../data/local/daos/clinic_setup_dao.dart';

/// Renders Arabic/English appointment and recall notification templates
/// for AnswerMachine dispatch (`ADR-SCL-12`).
class ReminderTemplateEngine {
  const ReminderTemplateEngine(this._setupDao);

  final ClinicSetupDao _setupDao;

  static const Map<String, String> defaultTemplates = {
    'appointment_confirmation':
        'أهلاً {patient_name}، تم تأكيد حجز موعدك في {clinic_name} مع {doctor_name} يوم {date} الساعة {time}. نسعد بخدمتك.',
    'appointment_reminder_24h':
        'تذكير من {clinic_name}: موعدك غداً {date} الساعة {time} مع {doctor_name} ({service_name}). في حال الرغبة في التعديل يرجى التواصل معنا.',
    'appointment_reminder_2h':
        'تذكير بموعدك اليوم في {clinic_name} الساعة {time} مع {doctor_name}. نرجو الحضور قبل الموعد بـ 10 دقائق.',
    'appointment_rescheduled':
        'أهلاً {patient_name}، تم تعديل موعدك في {clinic_name} ليصبح يوم {date} الساعة {time} مع {doctor_name}.',
    'appointment_cancelled':
        'أهلاً {patient_name}، تم إلغاء موعدك في {clinic_name} بتاريخ {date}. يمكنك الحجز مجدداً في أي وقت.',
    'recall_due':
        'أهلاً {patient_name}، حان موعد الفحص الدوري وتنظيف الأسنان في {clinic_name} للحفاظ على صحة ابتسامتك. تواصل معنا لتحديد الموعد.',
    'post_op_care':
        'تعليمات ما بعد الإجراء من {clinic_name}: يرجى العض على الشاش 45 دقيقة وتجنب المشروبات الساخنة والالتزام بالوصفة الطبية.',
  };

  Future<Map<String, String>> loadTemplates() async {
    final raw = await _setupDao.getSetting('am_templates_json');
    if (raw == null || raw.trim().isEmpty) {
      return Map<String, String>.from(defaultTemplates);
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final merged = Map<String, String>.from(defaultTemplates);
        for (final entry in decoded.entries) {
          merged[entry.key.toString()] = entry.value.toString();
        }
        return merged;
      }
    } catch (_) {
      // Fallback to built-in templates.
    }
    return Map<String, String>.from(defaultTemplates);
  }

  Future<String> render({
    required String templateCode,
    required String patientName,
    String doctorName = '',
    DateTime? dateTime,
    String serviceName = '',
    String? clinicNameOverride,
  }) async {
    final templates = await loadTemplates();
    final template = templates[templateCode] ??
        defaultTemplates[templateCode] ??
        defaultTemplates['appointment_confirmation']!;

    final clinicName = clinicNameOverride ??
        await _setupDao.getSetting('clinic_name_ar') ??
        'عيادة سويزات لطب الأسنان';

    final dt = dateTime;
    final dateStr = dt == null
        ? ''
        : '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    final timeStr = dt == null ? '' : _formatTime12h(dt);

    return template
        .replaceAll('{patient_name}', patientName)
        .replaceAll('{doctor_name}', doctorName.isEmpty ? 'الطبيب' : doctorName)
        .replaceAll('{clinic_name}', clinicName)
        .replaceAll('{date}', dateStr)
        .replaceAll('{time}', timeStr)
        .replaceAll('{service_name}', serviceName.isEmpty ? 'كشف' : serviceName);
  }

  static String _formatTime12h(DateTime dt) {
    final hour24 = dt.hour;
    final minute = dt.minute.toString().padLeft(2, '0');
    final suffix = hour24 >= 12 ? 'م' : 'ص';
    final hour12 = hour24 == 0 ? 12 : (hour24 > 12 ? hour24 - 12 : hour24);
    return '$hour12:$minute $suffix';
  }
}
