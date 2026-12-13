import 'package:flutter/material.dart';
import 'package:sbs_erp_ui/sbs_erp_ui.dart';

/// Unified Enterprise Desktop/Tablet Theme for SClinic ERP,
/// adopting SAcademy's Slate/Indigo/Cyan system via [SbsErpTheme].
abstract final class AppTheme {
  static const Color sidebarBg = SbsErpColors.sidebarBg;
  static const Color sidebarActiveBg = SbsErpColors.sidebarActiveBg;
  static const Color primaryIndigo = SbsErpColors.primaryIndigo;
  static const Color accentCyan = SbsErpColors.accentCyan;
  static const Color canvasBg = SbsErpColors.canvasBg;
  static const Color cardBg = SbsErpColors.cardBg;
  static const Color borderColor = SbsErpColors.borderColor;
  static const Color textPrimary = SbsErpColors.textPrimary;
  static const Color textSecondary = SbsErpColors.textSecondary;
  static const Color successGreen = SbsErpColors.successGreen;
  static const Color warningAmber = SbsErpColors.warningAmber;
  static const Color dangerRed = SbsErpColors.dangerRed;

  static ThemeData get desktopTheme => SbsErpTheme.light();

  static ThemeData get darkTheme => SbsErpTheme.dark();
}
