/// Validates organization name, email, and Egyptian/international phone numbers
/// plus E.164 normalization for AnswerMachine dispatch.
abstract final class ContactValidators {
  static final RegExp _letterRegex = RegExp(r'[\u0600-\u06FFa-zA-Z]');
  static final RegExp _emailRegex = RegExp(
    r'^[a-zA-Z0-9._%+\-]+@[a-zA-Z0-9.\-]+\.[a-zA-Z]{2,}$',
  );
  static final RegExp _egyptMobileRegex = RegExp(r'^01[0125][0-9]{8}$');
  static final RegExp _egyptLandlineRegex = RegExp(r'^0[2-9][0-9]{7,9}$');
  static final RegExp _intlPhoneRegex = RegExp(r'^(\+|00)[1-9][0-9]{9,14}$');

  static String? validateOrganizationName(String? value) {
    final clean = (value ?? '').trim();
    if (clean.length < 3) {
      return 'يرجى إدخال اسم العيادة (3 أحرف على الأقل)';
    }
    if (clean.length > 120) {
      return 'اسم العيادة طويل جداً (الحد الأقصى 120 حرفاً)';
    }
    final letterMatches = _letterRegex.allMatches(clean).length;
    if (letterMatches < 2) {
      return 'يجب أن يحتوي اسم العيادة على حرفين عربي أو إنجليزي على الأقل';
    }
    return null;
  }

  static String? validateEmail(String? value) {
    final clean = (value ?? '').trim();
    if (clean.isEmpty) {
      return 'يرجى إدخال البريد الإلكتروني';
    }
    if (clean.length > 255 || !_emailRegex.hasMatch(clean)) {
      return 'صيغة البريد الإلكتروني غير صحيحة (مثال: name@domain.com)';
    }
    return null;
  }

  static String? validatePhone(String? value, {bool requiredField = true}) {
    final normalized = (value ?? '').replaceAll(RegExp(r'[\s\-\(\)]+'), '');
    if (normalized.isEmpty) {
      return requiredField ? 'يرجى إدخال رقم الهاتف أو الواتساب' : null;
    }
    if (_egyptMobileRegex.hasMatch(normalized) ||
        _intlPhoneRegex.hasMatch(normalized) ||
        _egyptLandlineRegex.hasMatch(normalized)) {
      return null;
    }
    return 'رقم هاتف غير صالح — أدخل 11 رقماً مصرياً (01xxxxxxxxx) أو رقماً دولياً بـ +';
  }

  /// Normalizes Egyptian local numbers (`01xxxxxxxxx`) to `+201xxxxxxxxx` for AnswerMachine.
  static String normalizeToE164(String raw) {
    final clean = raw.replaceAll(RegExp(r'[\s\-\(\)]+'), '');
    if (clean.isEmpty) return '';
    if (clean.startsWith('00')) return '+${clean.substring(2)}';
    if (clean.startsWith('+')) return clean;
    if (_egyptMobileRegex.hasMatch(clean)) return '+2$clean';
    if (_egyptLandlineRegex.hasMatch(clean)) return '+2$clean';
    return clean;
  }
}
