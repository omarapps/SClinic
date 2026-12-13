import 'package:sbs_erp_utils/sbs_erp_utils.dart';

/// Generates collision-resistant automatic internal codes (`PAT-`, `PLN-`, `DR-`, etc.).
abstract final class AutoCodeGenerator {
  static String next(String prefix) => SbsAutoCodeGenerator.next(prefix);

  static String patientCode() => next('PAT');
  static String planCode() => next('PLN');
  static String providerCode() => next('DR');
  static String chairCode() => next('CHR');
  static String serviceCode() => next('SRV');
  static String cashboxCode() => next('CB');
  static String receiptNumber() => next('RCP');
  static String settlementNumber() => next('STL');
  static String rxNumber() => next('RX');
}
