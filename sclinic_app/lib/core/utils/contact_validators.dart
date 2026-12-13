import 'package:sbs_erp_utils/sbs_erp_utils.dart';

/// Validates clinic name, email, and Egyptian/international phone numbers
/// plus E.164 normalization for AnswerMachine dispatch.
abstract final class ContactValidators {
  static String? validateOrganizationName(String? value) =>
      SbsContactValidators.validateOrganizationName(
        value,
        entityLabel: 'العيادة',
      );

  static String? validateEmail(String? value) =>
      SbsContactValidators.validateEmail(value);

  static String? validatePhone(String? value, {bool requiredField = true}) =>
      SbsContactValidators.validatePhone(value, requiredField: requiredField);

  /// Normalizes Egyptian local numbers (`01xxxxxxxxx`) to `+201xxxxxxxxx` for AnswerMachine.
  static String normalizeToE164(String raw) =>
      SbsContactValidators.normalizeToE164(raw);
}
