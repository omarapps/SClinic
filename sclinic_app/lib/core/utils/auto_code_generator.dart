import 'dart:math';

/// Generates collision-resistant automatic internal codes (`PAT-`, `PLN-`, `DR-`, etc.).
abstract final class AutoCodeGenerator {
  static int _counter = 0;
  static final Random _rng = Random();

  static String next(String prefix) {
    _counter = (_counter + 1) % 1000;
    final now = DateTime.now();
    final timePart =
        ((now.millisecondsSinceEpoch ~/ 100) % 100000).toString().padLeft(5, '0');
    final suffix = ((_counter * 10 + _rng.nextInt(10)) % 1000)
        .toString()
        .padLeft(3, '0');
    return '${prefix.toUpperCase()}-$timePart$suffix';
  }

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
