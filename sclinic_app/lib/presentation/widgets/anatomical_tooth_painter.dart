import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../domain/enums/sclinic_enums.dart';

/// Anatomical morphology classes mapped from FDI tooth numbers (`11–48`, `51–85`).
///
/// Mirrors and extends `SBusinessSuite/frontend/src/features/medical/components/ToothGlyph.tsx`.
enum AnatomicalToothKind {
  centralIncisor,
  lateralIncisor,
  canine,
  premolar,
  molar,
}

enum DentalArch { maxillary, mandibular }

/// Rich clinical color palette aligned with SBS `--tooth-*` tokens (`index.css`),
/// extended with 3D enamel gradient stops, root dentin tones, and surface ink.
class ToothVisualPalette {
  const ToothVisualPalette({
    required this.enamelLight,
    required this.enamelMid,
    required this.enamelShadow,
    required this.stroke,
    required this.badgeFill,
    required this.badgeText,
    required this.accent,
  });

  final Color enamelLight;
  final Color enamelMid;
  final Color enamelShadow;
  final Color stroke;
  final Color badgeFill;
  final Color badgeText;
  final Color accent;

  static const Color gingivaTop = Color(0xFFF3BCC5);
  static const Color gingivaMid = Color(0xFFF9D8DF);
  static const Color gingivaEdge = Color(0xFFEDA6B3);
  static const Color rootLight = Color(0xFFF3E6CF);
  static const Color rootMid = Color(0xFFE5D2B3);
  static const Color rootShadow = Color(0xFFCBB18E);
  static const Color cejShadow = Color(0x559B8267);

  static ToothVisualPalette forStatus(ToothStatus status) => switch (status) {
        ToothStatus.sound => const ToothVisualPalette(
            enamelLight: Color(0xFFFFFEFB),
            enamelMid: Color(0xFFF5F0E6),
            enamelShadow: Color(0xFFE2D8C7),
            stroke: Color(0xFF9C9184),
            badgeFill: Color(0xFFF3EFE6),
            badgeText: Color(0xFF475569),
            accent: Color(0xFF0D9488),
          ),
        ToothStatus.carious => const ToothVisualPalette(
            enamelLight: Color(0xFFFFF1F3),
            enamelMid: Color(0xFFFAD1D8),
            enamelShadow: Color(0xFFF0A8B6),
            stroke: Color(0xFFC71E37),
            badgeFill: Color(0xFFFDE2E7),
            badgeText: Color(0xFFB41730),
            accent: Color(0xFFC71E37),
          ),
        ToothStatus.restored => const ToothVisualPalette(
            enamelLight: Color(0xFFF0FAFF),
            enamelMid: Color(0xFFC5ECFD),
            enamelShadow: Color(0xFF93D7F8),
            stroke: Color(0xFF1084BC),
            badgeFill: Color(0xFFDCF4FE),
            badgeText: Color(0xFF0C6B9B),
            accent: Color(0xFF1084BC),
          ),
        ToothStatus.missing => const ToothVisualPalette(
            enamelLight: Color(0xFFF4F6F8),
            enamelMid: Color(0xFFE3E8EE),
            enamelShadow: Color(0xFFD2DAE3),
            stroke: Color(0xFF7A899E),
            badgeFill: Color(0xFFE9EEF3),
            badgeText: Color(0xFF526075),
            accent: Color(0xFF7A899E),
          ),
        ToothStatus.extracted => const ToothVisualPalette(
            enamelLight: Color(0xFFEBEEF3),
            enamelMid: Color(0xFFD5DCE6),
            enamelShadow: Color(0xFFBAC4D3),
            stroke: Color(0xFF41506B),
            badgeFill: Color(0xFFE2E8F0),
            badgeText: Color(0xFF334155),
            accent: Color(0xFFB91C1C),
          ),
        ToothStatus.rootCanal => const ToothVisualPalette(
            enamelLight: Color(0xFFF6F2FF),
            enamelMid: Color(0xFFE1D4FA),
            enamelShadow: Color(0xFFC8B2F5),
            stroke: Color(0xFF5F24C1),
            badgeFill: Color(0xFFEDE5FE),
            badgeText: Color(0xFF5B21B6),
            accent: Color(0xFF7C3AED),
          ),
        ToothStatus.crown => const ToothVisualPalette(
            enamelLight: Color(0xFFFFF7D6),
            enamelMid: Color(0xFFFCE09B),
            enamelShadow: Color(0xFFE5AE42),
            stroke: Color(0xFFBF760D),
            badgeFill: Color(0xFFFEF0C7),
            badgeText: Color(0xFF9A5B06),
            accent: Color(0xFFD97706),
          ),
        ToothStatus.implant => const ToothVisualPalette(
            enamelLight: Color(0xFFEBFBF9),
            enamelMid: Color(0xFFB3EFE8),
            enamelShadow: Color(0xFF7ADAD0),
            stroke: Color(0xFF178C80),
            badgeFill: Color(0xFFD2F7F2),
            badgeText: Color(0xFF0F6B62),
            accent: Color(0xFF0D9488),
          ),
        ToothStatus.bridge => const ToothVisualPalette(
            enamelLight: Color(0xFFEEF1FF),
            enamelMid: Color(0xFFC4CCFA),
            enamelShadow: Color(0xFF99A7F5),
            stroke: Color(0xFF374FD6),
            badgeFill: Color(0xFFE0E5FE),
            badgeText: Color(0xFF2B3FB5),
            accent: Color(0xFF4338CA),
          ),
      };

  static Color surfaceFill(String surfaceStatus) => switch (surfaceStatus) {
        'carious' => const Color(0xFFDC2626),
        'restored' => const Color(0xFF0284C7),
        'crown' => const Color(0xFFD97706),
        'root_canal' => const Color(0xFF7C3AED),
        'implant' => const Color(0xFF0D9488),
        'bridge' => const Color(0xFF4338CA),
        'missing' => const Color(0xFF94A3B8),
        'extracted' => const Color(0xFF475569),
        _ => const Color(0xFFFAF7F0),
      };
}

/// FDI anatomical metadata helpers (quadrant, arch, tooth kind, root count, Arabic names).
abstract final class DentalAnatomy {
  static bool isPrimary(int fdi) => fdi >= 51 && fdi <= 85;

  static int quadrant(int fdi) => fdi ~/ 10;

  static int positionInQuadrant(int fdi) => fdi % 10;

  static DentalArch archOf(int fdi) {
    final q = quadrant(fdi);
    return (q == 1 || q == 2 || q == 5 || q == 6)
        ? DentalArch.maxillary
        : DentalArch.mandibular;
  }

  /// True for patient's left side (`2x`, `3x`, `6x`, `7x`) — viewer's right side.
  static bool isPatientLeft(int fdi) {
    final q = quadrant(fdi);
    return q == 2 || q == 3 || q == 6 || q == 7;
  }

  static AnatomicalToothKind kindOf(int fdi) {
    final pos = positionInQuadrant(fdi);
    if (isPrimary(fdi)) {
      if (pos == 1) return AnatomicalToothKind.centralIncisor;
      if (pos == 2) return AnatomicalToothKind.lateralIncisor;
      if (pos == 3) return AnatomicalToothKind.canine;
      return AnatomicalToothKind.molar; // 4, 5 are primary molars
    }
    if (pos == 1) return AnatomicalToothKind.centralIncisor;
    if (pos == 2) return AnatomicalToothKind.lateralIncisor;
    if (pos == 3) return AnatomicalToothKind.canine;
    if (pos == 4 || pos == 5) return AnatomicalToothKind.premolar;
    return AnatomicalToothKind.molar; // 6, 7, 8
  }

  /// Anatomical root count for realistic buccal/labial silhouette.
  static int rootCountOf(int fdi) {
    final kind = kindOf(fdi);
    final arch = archOf(fdi);
    final pos = positionInQuadrant(fdi);
    if (isPrimary(fdi)) {
      if (kind == AnatomicalToothKind.molar) {
        return arch == DentalArch.maxillary ? 3 : 2;
      }
      return 1;
    }
    switch (kind) {
      case AnatomicalToothKind.molar:
        return arch == DentalArch.maxillary ? 3 : 2;
      case AnatomicalToothKind.premolar:
        return (arch == DentalArch.maxillary && pos == 4) ? 2 : 1;
      case AnatomicalToothKind.canine:
      case AnatomicalToothKind.centralIncisor:
      case AnatomicalToothKind.lateralIncisor:
        return 1;
    }
  }

  /// Base anatomical width ratio per tooth position so molars are wider than incisors.
  static double baseWidthOf(int fdi) {
    if (isPrimary(fdi)) {
      return switch (positionInQuadrant(fdi)) {
        5 => 42,
        4 => 39,
        3 => 34,
        2 => 31,
        _ => 34,
      };
    }
    return switch (positionInQuadrant(fdi)) {
      8 => 42,
      7 => 44,
      6 => 45,
      5 => 36,
      4 => 36,
      3 => 35,
      2 => 32,
      _ => 36,
    };
  }

  static String kindLabelAr(AnatomicalToothKind kind) => switch (kind) {
        AnatomicalToothKind.centralIncisor => 'قاطع مركزي',
        AnatomicalToothKind.lateralIncisor => 'قاطع جانبي',
        AnatomicalToothKind.canine => 'ناب',
        AnatomicalToothKind.premolar => 'ضاحك',
        AnatomicalToothKind.molar => 'ضرس',
      };

  static String fullNameAr(int fdi) {
    final pos = positionInQuadrant(fdi);
    final archStr = archOf(fdi) == DentalArch.maxillary ? 'علوي' : 'سفلي';
    final sideStr = isPatientLeft(fdi) ? 'أيسر' : 'أيمن';
    if (isPrimary(fdi)) {
      final tooth = switch (pos) {
        1 => 'قاطع مركزي لبني',
        2 => 'قاطع جانبي لبني',
        3 => 'ناب لبني',
        4 => 'ضرس لبني أول',
        5 => 'ضرس لبني ثانٍ',
        _ => 'سن لبني',
      };
      return '$tooth $archStr $sideStr';
    }
    final tooth = switch (pos) {
      1 => 'قاطع مركزي',
      2 => 'قاطع جانبي',
      3 => 'ناب',
      4 => 'ضاحك أول',
      5 => 'ضاحك ثانٍ',
      6 => 'ضرس أول',
      7 => 'ضرس ثانٍ',
      8 => 'ضرس العقل',
      _ => 'سن',
    };
    return '$tooth $archStr $sideStr';
  }

  static String surfaceNameAr(String key) => switch (key.toLowerCase()) {
        'm' => 'إنسي (M)',
        'o' => 'إطباقي (O)',
        'd' => 'وحشي (D)',
        'b' => 'شدقي (B)',
        'l' => 'لساني (L)',
        _ => key.toUpperCase(),
      };

  /// Parabolic arch curve layout (offsetY + gentle anatomical fan tilt in radians).
  /// Mirrors SBS `archLayout` (`ToothChartPage.tsx`) tuned for clean non-overlapping rows.
  static ({double offsetY, double angleRad}) archCurve({
    required int indexFromMidline,
    required int halfCount,
    required DentalArch arch,
    required bool isLeftSide,
    double maxLift = 16.0,
    double maxDeg = 10.0,
  }) {
    final denom = math.max(1, halfCount - 1);
    final t = (indexFromMidline / denom).clamp(0.0, 1.0);
    final curve = t * t;
    final offsetY =
        arch == DentalArch.maxillary ? curve * maxLift : -curve * maxLift;
    final deg = t * maxDeg;
    final signedDeg = arch == DentalArch.maxillary
        ? (isLeftSide ? -deg : deg)
        : (isLeftSide ? deg : -deg);
    return (offsetY: offsetY, angleRad: signedDeg * math.pi / 180.0);
  }
}

/// High-detail anatomical buccal/labial tooth renderer with realistic 3D enamel shading,
/// distinct crown/cusp/root morphology per FDI tooth, gingival margin shadow, and
/// distinct clinical overlays for all 9 `ToothStatus` values + surface caries/restorations.
class AnatomicalToothPainter extends CustomPainter {
  const AnatomicalToothPainter({
    required this.toothNumber,
    required this.wholeStatus,
    required this.surfaces,
    this.isSelected = false,
    this.isHovered = false,
  });

  final int toothNumber;
  final ToothStatus wholeStatus;
  final Map<String, String> surfaces;
  final bool isSelected;
  final bool isHovered;

  @override
  void paint(Canvas canvas, Size size) {
    final arch = DentalAnatomy.archOf(toothNumber);
    final kind = DentalAnatomy.kindOf(toothNumber);
    final rootCount = DentalAnatomy.rootCountOf(toothNumber);
    final isPrimary = DentalAnatomy.isPrimary(toothNumber);
    final isLeft = DentalAnatomy.isPatientLeft(toothNumber);
    final palette = ToothVisualPalette.forStatus(wholeStatus);

    canvas.save();

    // Scale into a normalized 60 x 104 anatomical coordinate system (neutral = crown UP, roots DOWN).
    const baseW = 60.0;
    const baseH = 104.0;
    final sx = size.width / baseW;
    final sy = size.height / baseH;
    final scale = math.min(sx, sy);
    final dx = (size.width - baseW * scale) / 2;
    final dy = (size.height - baseH * scale) / 2;
    canvas.translate(dx, dy);
    canvas.scale(scale, scale);

    // Subtle selection/hover aura behind tooth
    if (isSelected || isHovered) {
      final auraPaint = Paint()
        ..color = (isSelected
                ? const Color(0xFF0D9488)
                : palette.accent)
            .withValues(alpha: isSelected ? 0.16 : 0.09)
        ..style = PaintingStyle.fill;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(2, 2, baseW - 4, baseH - 4),
          const Radius.circular(14),
        ),
        auraPaint,
      );
    }

    // Flip vertically for maxillary teeth (roots UP into upper gingiva, crown DOWN toward occlusal plane)
    if (arch == DentalArch.maxillary) {
      canvas.translate(0, baseH);
      canvas.scale(1, -1);
    }

    // Mirror horizontally on patient's left side so roots & cusps incline naturally toward midline
    if (isLeft) {
      canvas.translate(baseW, 0);
      canvas.scale(-1, 1);
    }

    // Slightly compact scale for deciduous/primary teeth
    if (isPrimary) {
      canvas.translate(baseW * 0.07, baseH * 0.08);
      canvas.scale(0.86, 0.86);
    }

    final crownPath = _buildCrownPath(kind);
    final rootPaths = _buildRootPaths(kind, rootCount);

    // 1. MISSING: dashed anatomical ghost outline
    if (wholeStatus == ToothStatus.missing) {
      final ghostFill = Paint()
        ..color = palette.enamelMid.withValues(alpha: 0.35)
        ..style = PaintingStyle.fill;
      for (final rp in rootPaths) {
        canvas.drawPath(rp, ghostFill);
        _drawDashedPath(
          canvas,
          rp,
          Paint()
            ..color = palette.stroke.withValues(alpha: 0.65)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
          dashLength: 4.5,
          gapLength: 3.5,
        );
      }
      canvas.drawPath(crownPath, ghostFill);
      _drawDashedPath(
        canvas,
        crownPath,
        Paint()
          ..color = palette.stroke.withValues(alpha: 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.9,
        dashLength: 5.0,
        gapLength: 3.5,
      );
      canvas.restore();
      return;
    }

    // 2. ROOTS (or Implant titanium screw fixture)
    if (wholeStatus == ToothStatus.implant) {
      _drawImplantFixture(canvas, kind);
    } else {
      _drawRoots(canvas, rootPaths, palette, isExtracted: wholeStatus == ToothStatus.extracted);
    }

    // 3. BRIDGE horizontal pontic connector wings (behind crown edge)
    if (wholeStatus == ToothStatus.bridge) {
      _drawBridgeConnectors(canvas, palette);
    }

    // 4. CROWN with realistic 3D enamel shading + CEJ + specular reflection + anatomical grooves
    _drawCrown(
      canvas,
      crownPath,
      kind,
      palette,
      isGoldCrown: wholeStatus == ToothStatus.crown,
      isImplant: wholeStatus == ToothStatus.implant,
      isExtracted: wholeStatus == ToothStatus.extracted,
    );

    // 5. SURFACE LESIONS / RESTORATIONS rendered directly on anatomical crown zones
    if (wholeStatus == ToothStatus.sound ||
        wholeStatus == ToothStatus.carious ||
        wholeStatus == ToothStatus.restored) {
      _drawSurfaceOverlaysOnCrown(canvas, crownPath, kind);
    }

    // 6. ROOT CANAL endodontic pulp chamber & gutta-percha canal traces inside roots
    if (wholeStatus == ToothStatus.rootCanal) {
      _drawEndoCanals(canvas, kind, rootCount);
    }

    // 7. EXTRACTED bold diagonal clinical X strike across crown & root
    if (wholeStatus == ToothStatus.extracted) {
      _drawExtractionCross(canvas);
    }

    // 8. Selected crisp outer focus contour
    if (isSelected) {
      final selPaint = Paint()
        ..color = const Color(0xFF0D9488)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4;
      canvas.drawPath(crownPath, selPaint);
    }

    canvas.restore();
  }

  /// Crown geometry in neutral orientation (occlusal/incisal edge UP at y=8..20, cervical neck at y=50..54).
  Path _buildCrownPath(AnatomicalToothKind kind) {
    final p = Path();
    switch (kind) {
      case AnatomicalToothKind.molar:
        // Broad bicuspid/multicuspid molar crown with clear buccal developmental groove
        p.moveTo(11, 51);
        p.cubicTo(6, 40, 5, 22, 11, 13);
        p.cubicTo(16, 7, 24, 8, 30, 14); // mesial cusp -> central occlusal groove
        p.cubicTo(36, 8, 44, 7, 49, 13); // distal cusp
        p.cubicTo(55, 22, 54, 40, 49, 51);
        p.cubicTo(42, 55, 35, 53, 30, 52);
        p.cubicTo(25, 53, 18, 55, 11, 51);
        p.close();
      case AnatomicalToothKind.premolar:
        // Rounded bicuspid crown with sculpted buccal cusp
        p.moveTo(15, 51);
        p.cubicTo(11, 40, 11, 22, 16, 14);
        p.cubicTo(21, 8, 26, 7, 30, 10);
        p.cubicTo(34, 7, 39, 8, 44, 14);
        p.cubicTo(49, 22, 49, 40, 45, 51);
        p.cubicTo(39, 55, 21, 55, 15, 51);
        p.close();
      case AnatomicalToothKind.canine:
        // Tall pointed single cusp (cuspid) with pronounced shoulder slopes
        p.moveTo(16, 51);
        p.cubicTo(13, 39, 13, 24, 19, 15);
        p.cubicTo(24, 8, 28, 5, 30, 5);
        p.cubicTo(32, 5, 36, 8, 41, 15);
        p.cubicTo(47, 24, 47, 39, 44, 51);
        p.cubicTo(38, 55, 22, 55, 16, 51);
        p.close();
      case AnatomicalToothKind.centralIncisor:
        // Broad shovel-shaped central incisor with flat incisal edge & gentle distoincisal rounding
        p.moveTo(15, 51);
        p.cubicTo(12, 39, 12, 18, 14, 10);
        p.cubicTo(16, 7, 42, 7, 45, 10);
        p.cubicTo(48, 17, 47, 39, 45, 51);
        p.cubicTo(39, 55, 21, 55, 15, 51);
        p.close();
      case AnatomicalToothKind.lateralIncisor:
        // Slender, more softly rounded lateral incisor
        p.moveTo(18, 51);
        p.cubicTo(15, 39, 15, 20, 18, 12);
        p.cubicTo(21, 8, 39, 8, 42, 12);
        p.cubicTo(45, 20, 45, 39, 42, 51);
        p.cubicTo(37, 55, 23, 55, 18, 51);
        p.close();
    }
    return p;
  }

  /// Anatomical root paths extending from cervical neck (y≈48) to root apex (y≈94..98).
  List<Path> _buildRootPaths(AnatomicalToothKind kind, int rootCount) {
    if (rootCount == 3) {
      // Maxillary molar: palatal center root (drawn behind) + mesial & distal buccal roots
      final palatal = Path()
        ..moveTo(23, 47)
        ..cubicTo(24, 65, 26, 82, 30, 96)
        ..cubicTo(34, 82, 36, 65, 37, 47)
        ..close();
      final mesial = Path()
        ..moveTo(12, 48)
        ..cubicTo(10, 66, 12, 83, 17, 94)
        ..cubicTo(22, 84, 24, 70, 27, 55)
        ..lineTo(27, 48)
        ..close();
      final distal = Path()
        ..moveTo(48, 48)
        ..cubicTo(50, 66, 48, 83, 43, 93)
        ..cubicTo(38, 83, 36, 70, 33, 55)
        ..lineTo(33, 48)
        ..close();
      return [palatal, mesial, distal];
    }

    if (rootCount == 2) {
      if (kind == AnatomicalToothKind.premolar) {
        // Upper 1st premolar bifurcated slender roots
        final r1 = Path()
          ..moveTo(16, 48)
          ..cubicTo(15, 67, 18, 82, 22, 93)
          ..cubicTo(25, 83, 27, 70, 30, 58)
          ..lineTo(30, 48)
          ..close();
        final r2 = Path()
          ..moveTo(44, 48)
          ..cubicTo(45, 67, 42, 82, 38, 93)
          ..cubicTo(35, 83, 33, 70, 30, 58)
          ..lineTo(30, 48)
          ..close();
        return [r1, r2];
      }
      // Mandibular molar: two robust curved roots with clear furcation arch
      final mesial = Path()
        ..moveTo(12, 48)
        ..cubicTo(10, 67, 13, 84, 19, 95)
        ..cubicTo(24, 85, 26, 71, 29, 59)
        ..lineTo(30, 48)
        ..close();
      final distal = Path()
        ..moveTo(48, 48)
        ..cubicTo(50, 67, 47, 84, 42, 94)
        ..cubicTo(36, 84, 34, 71, 31, 59)
        ..lineTo(30, 48)
        ..close();
      return [mesial, distal];
    }

    // Single conical tapered root (longer for canine)
    final double apexY = switch (kind) {
      AnatomicalToothKind.canine => 99.0,
      AnatomicalToothKind.premolar => 93.0,
      AnatomicalToothKind.centralIncisor => 93.0,
      AnatomicalToothKind.lateralIncisor => 90.0,
      AnatomicalToothKind.molar => 92.0,
    };
    final double halfNeck = switch (kind) {
      AnatomicalToothKind.lateralIncisor => 11.0,
      AnatomicalToothKind.canine => 13.0,
      _ => 14.0,
    };
    final single = Path()
      ..moveTo(30 - halfNeck, 48)
      ..cubicTo(30 - halfNeck * 0.9, 68, 25, apexY - 8, 30.5, apexY)
      ..cubicTo(35.5, apexY - 8, 30 + halfNeck * 0.9, 68, 30 + halfNeck, 48)
      ..close();
    return [single];
  }

  void _drawRoots(
    Canvas canvas,
    List<Path> rootPaths,
    ToothVisualPalette palette, {
    required bool isExtracted,
  }) {
    final rootGradient = ui.Gradient.linear(
      const Offset(12, 48),
      const Offset(48, 96),
      isExtracted
          ? [const Color(0xFFDCE2EA), const Color(0xFFC2CBD7), const Color(0xFFA7B3C4)]
          : [
              ToothVisualPalette.rootLight,
              ToothVisualPalette.rootMid,
              ToothVisualPalette.rootShadow,
            ],
      const [0.0, 0.55, 1.0],
    );
    final rootFill = Paint()
      ..shader = rootGradient
      ..style = PaintingStyle.fill;

    final rootStroke = Paint()
      ..color = palette.stroke.withValues(alpha: isExtracted ? 0.55 : 0.72)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeJoin = StrokeJoin.round;

    for (var i = 0; i < rootPaths.length; i++) {
      final path = rootPaths[i];
      // Slight darkening on back palatal root of 3-rooted molar for realistic depth
      if (rootPaths.length == 3 && i == 0) {
        canvas.drawPath(
          path,
          Paint()
            ..color = isExtracted
                ? const Color(0xFFB5BFCF)
                : const Color(0xFFD5BE9E)
            ..style = PaintingStyle.fill,
        );
      } else {
        canvas.drawPath(path, rootFill);
      }
      canvas.drawPath(path, rootStroke);
    }
  }

  void _drawCrown(
    Canvas canvas,
    Path crownPath,
    AnatomicalToothKind kind,
    ToothVisualPalette palette, {
    required bool isGoldCrown,
    required bool isImplant,
    required bool isExtracted,
  }) {
    // 1. Soft drop shadow underneath crown to lift it from root/gingiva
    canvas.save();
    canvas.translate(0, 1.2);
    canvas.drawPath(
      crownPath,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.08)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.8),
    );
    canvas.restore();

    // 2. 3D Enamel gradient fill
    final enamelShader = isGoldCrown
        ? ui.Gradient.linear(
            const Offset(10, 8),
            const Offset(50, 52),
            const [
              Color(0xFFFFF6CC),
              Color(0xFFF6C65B),
              Color(0xFFD68D18),
              Color(0xFFFBE197),
            ],
            const [0.0, 0.38, 0.78, 1.0],
          )
        : ui.Gradient.linear(
            const Offset(12, 8),
            const Offset(50, 54),
            [
              palette.enamelLight,
              palette.enamelMid,
              palette.enamelShadow,
            ],
            const [0.0, 0.52, 1.0],
          );

    canvas.drawPath(
      crownPath,
      Paint()
        ..shader = enamelShader
        ..style = PaintingStyle.fill,
    );

    // 3. Clipped internal 3D enamel contours (specular sheen, CEJ shadow, anatomical grooves)
    canvas.save();
    canvas.clipPath(crownPath);

    // Cervical (gum-edge) soft shade band for cylindrical volume
    final cejPaint = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(30, 42),
        const Offset(30, 55),
        [
          Colors.transparent,
          isGoldCrown
              ? const Color(0x558B4D00)
              : ToothVisualPalette.cejShadow,
        ],
      );
    canvas.drawRect(const Rect.fromLTWH(4, 41, 52, 16), cejPaint);

    // Glossy enamel specular highlight on mesial-buccal face
    final highlightPath = Path();
    if (kind == AnatomicalToothKind.molar) {
      highlightPath
        ..moveTo(15, 16)
        ..cubicTo(19, 13, 24, 15, 25, 22)
        ..cubicTo(24, 34, 21, 41, 17, 43)
        ..cubicTo(13, 37, 13, 24, 15, 16)
        ..close();
    } else {
      highlightPath
        ..moveTo(19, 15)
        ..cubicTo(23, 13, 27, 15, 27, 23)
        ..cubicTo(26, 34, 23, 41, 19, 42)
        ..cubicTo(16, 36, 16, 23, 19, 15)
        ..close();
    }
    canvas.drawPath(
      highlightPath,
      Paint()
        ..color = Colors.white.withValues(alpha: isExtracted ? 0.25 : 0.62)
        ..style = PaintingStyle.fill,
    );

    // Secondary metallic diagonal sheen for gold/zirconia prosthetic crown
    if (isGoldCrown) {
      final sheen = Path()
        ..moveTo(18, 6)
        ..lineTo(28, 6)
        ..lineTo(14, 56)
        ..lineTo(5, 56)
        ..close();
      canvas.drawPath(
        sheen,
        Paint()..color = Colors.white.withValues(alpha: 0.42),
      );
    }

    // Anatomical developmental grooves & cusp anatomy lines
    final groovePaint = Paint()
      ..color = palette.stroke.withValues(alpha: 0.34)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.round;

    switch (kind) {
      case AnatomicalToothKind.molar:
        // Central buccal developmental groove + mesial/distal cusp contour
        canvas.drawPath(
          Path()
            ..moveTo(30, 14)
            ..quadraticBezierTo(30, 25, 30, 34),
          groovePaint,
        );
        canvas.drawPath(
          Path()
            ..moveTo(18, 22)
            ..quadraticBezierTo(30, 26, 42, 22),
          groovePaint..strokeWidth = 0.9,
        );
      case AnatomicalToothKind.premolar:
        // Subtle vertical labial ridge & cusp indentation
        canvas.drawPath(
          Path()
            ..moveTo(30, 11)
            ..quadraticBezierTo(30, 22, 30, 31),
          groovePaint..strokeWidth = 1.0,
        );
      case AnatomicalToothKind.canine:
        // Labial vertical canine eminence ridge
        canvas.drawPath(
          Path()
            ..moveTo(30, 9)
            ..quadraticBezierTo(30, 26, 30, 40),
          Paint()
            ..color = Colors.white.withValues(alpha: 0.48)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0
            ..strokeCap = StrokeCap.round,
        );
      case AnatomicalToothKind.centralIncisor:
      case AnatomicalToothKind.lateralIncisor:
        // Subtle labial developmental lobe grooves near incisal third
        canvas.drawLine(
          const Offset(24, 13),
          const Offset(24, 25),
          groovePaint..strokeWidth = 0.85,
        );
        canvas.drawLine(
          const Offset(36, 13),
          const Offset(36, 25),
          groovePaint..strokeWidth = 0.85,
        );
    }

    // Implant ceramic crown cervical abutment collar
    if (isImplant) {
      canvas.drawLine(
        const Offset(12, 50),
        const Offset(48, 50),
        Paint()
          ..color = const Color(0xFF0F766E)
          ..strokeWidth = 3.0,
      );
    }

    canvas.restore();

    // 4. Crisp outer crown enamel stroke
    canvas.drawPath(
      crownPath,
      Paint()
        ..color = palette.stroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = isGoldCrown ? 2.1 : 1.7
        ..strokeJoin = StrokeJoin.round,
    );
  }

  /// Renders realistic surface caries spots or composite restoration patches directly
  /// on the anatomical crown so dentists immediately spot affected zones (`m/o/d/b/l`).
  void _drawSurfaceOverlaysOnCrown(
    Canvas canvas,
    Path crownPath,
    AnatomicalToothKind kind,
  ) {
    final isWide = kind == AnatomicalToothKind.molar;
    final spots = <String, Offset>{
      'o': const Offset(30, 17),
      'b': const Offset(30, 31),
      'l': const Offset(30, 44),
      'm': Offset(isWide ? 14 : 18, 29),
      'd': Offset(isWide ? 46 : 42, 29),
    };

    canvas.save();
    canvas.clipPath(crownPath);

    for (final entry in spots.entries) {
      final st = surfaces[entry.key] ?? 'sound';
      if (st != 'carious' && st != 'restored') continue;
      final center = entry.value;
      if (st == 'carious') {
        // Organic carious lesion: soft rose demineralization halo + deep crimson cavity core
        canvas.drawCircle(
          center,
          isWide ? 8.2 : 6.8,
          Paint()..color = const Color(0x45DC2626),
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: center,
            width: isWide ? 10.5 : 8.5,
            height: isWide ? 8.5 : 7.0,
          ),
          Paint()..color = const Color(0xFFB91C1C),
        );
        canvas.drawCircle(
          center + const Offset(-1.2, -1.0),
          2.2,
          Paint()..color = const Color(0xFF6B0F1A),
        );
      } else {
        // Glossy composite/amalgam restoration patch
        final rect = Rect.fromCenter(
          center: center,
          width: isWide ? 11.5 : 9.0,
          height: isWide ? 8.5 : 7.2,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(3.5)),
          Paint()
            ..shader = ui.Gradient.linear(
              rect.topLeft,
              rect.bottomRight,
              const [Color(0xFF38BDF8), Color(0xFF0284C7)],
            ),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(3.5)),
          Paint()
            ..color = const Color(0xFF0369A1)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0,
        );
      }
    }

    canvas.restore();
  }

  /// Threaded titanium implant screw fixture embedded where roots would sit.
  void _drawImplantFixture(Canvas canvas, AnatomicalToothKind kind) {
    final screwW = kind == AnatomicalToothKind.molar ? 20.0 : 15.0;
    final left = 30 - screwW / 2;
    final right = 30 + screwW / 2;

    // Abutment neck
    final abutment = Path()
      ..moveTo(left + 1.5, 49)
      ..lineTo(right - 1.5, 49)
      ..lineTo(right - 0.5, 57)
      ..lineTo(left + 0.5, 57)
      ..close();
    canvas.drawPath(
      abutment,
      Paint()..color = const Color(0xFF0F766E),
    );

    // Tapered metallic titanium screw body
    final body = Path()
      ..moveTo(left, 57)
      ..lineTo(right, 57)
      ..lineTo(right - 2.8, 90)
      ..quadraticBezierTo(30, 95, left + 2.8, 90)
      ..close();

    canvas.drawPath(
      body,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(left, 57),
          Offset(right, 57),
          const [
            Color(0xFF0F766E),
            Color(0xFF99F6E4),
            Color(0xFF14B8A6),
            Color(0xFF115E59),
          ],
          const [0.0, 0.35, 0.7, 1.0],
        ),
    );
    canvas.drawPath(
      body,
      Paint()
        ..color = const Color(0xFF0F5751)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    // Crisp horizontal titanium screw threads
    final threadPaint = Paint()
      ..color = const Color(0xFF064E49)
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    final threadLight = Paint()
      ..color = const Color(0xCCFFFFFF)
      ..strokeWidth = 0.8;

    for (var i = 0; i < 6; i++) {
      final y = 62.0 + i * 5.0;
      final inset = i * 0.45;
      canvas.drawLine(
        Offset(left - 1.2 + inset, y),
        Offset(right + 1.2 - inset, y + 1.4),
        threadPaint,
      );
      canvas.drawLine(
        Offset(left + inset, y - 0.8),
        Offset(right - inset, y + 0.6),
        threadLight,
      );
    }
  }

  /// Endodontic pulp chamber and gutta-percha canal traces running down every root.
  void _drawEndoCanals(Canvas canvas, AnatomicalToothKind kind, int rootCount) {
    final canalGlow = Paint()
      ..color = const Color(0x457C3AED)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.6
      ..strokeCap = StrokeCap.round;
    final canalLine = Paint()
      ..color = const Color(0xFF6D28D9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;

    // Pulp chamber inside crown
    final chamber = Rect.fromCenter(
      center: const Offset(30, 39),
      width: kind == AnatomicalToothKind.molar ? 14 : 9,
      height: 11,
    );
    canvas.drawOval(chamber, Paint()..color = const Color(0xFF7C3AED));

    final canals = <Path>[];
    if (rootCount == 3) {
      canals.add(Path()
        ..moveTo(25, 42)
        ..quadraticBezierTo(18, 66, 17, 90));
      canals.add(Path()
        ..moveTo(30, 42)
        ..lineTo(30, 92));
      canals.add(Path()
        ..moveTo(35, 42)
        ..quadraticBezierTo(42, 66, 43, 89));
    } else if (rootCount == 2) {
      final spread = kind == AnatomicalToothKind.premolar ? 7.0 : 10.5;
      canals.add(Path()
        ..moveTo(27, 42)
        ..quadraticBezierTo(30 - spread, 68, 30 - spread + 1, 90));
      canals.add(Path()
        ..moveTo(33, 42)
        ..quadraticBezierTo(30 + spread, 68, 30 + spread - 1, 90));
    } else {
      canals.add(Path()
        ..moveTo(30, 42)
        ..lineTo(30, 90));
    }

    for (final c in canals) {
      canvas.drawPath(c, canalGlow);
      canvas.drawPath(c, canalLine);
    }
  }

  /// Horizontal mesial/distal pontic connector bars for dental bridge units.
  void _drawBridgeConnectors(Canvas canvas, ToothVisualPalette palette) {
    final barPaint = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, 26),
        const Offset(0, 36),
        [palette.enamelLight, palette.accent, palette.stroke],
        const [0.0, 0.5, 1.0],
      );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 26, 60, 9),
        const Radius.circular(3),
      ),
      barPaint,
    );
    canvas.drawRect(
      const Rect.fromLTWH(0, 26, 60, 9),
      Paint()
        ..color = palette.stroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  void _drawExtractionCross(Canvas canvas) {
    final halo = Paint()
      ..color = Colors.white.withValues(alpha: 0.72)
      ..strokeWidth = 6.2
      ..strokeCap = StrokeCap.round;
    final xPaint = Paint()
      ..color = const Color(0xFFDC2626)
      ..strokeWidth = 3.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(11, 14), const Offset(49, 86), halo);
    canvas.drawLine(const Offset(49, 14), const Offset(11, 86), halo);
    canvas.drawLine(const Offset(11, 14), const Offset(49, 86), xPaint);
    canvas.drawLine(const Offset(49, 14), const Offset(11, 86), xPaint);
  }

  void _drawDashedPath(
    Canvas canvas,
    Path path,
    Paint paint, {
    required double dashLength,
    required double gapLength,
  }) {
    for (final metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final next = math.min(distance + dashLength, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance = next + gapLength;
      }
    }
  }

  @override
  bool shouldRepaint(covariant AnatomicalToothPainter oldDelegate) =>
      oldDelegate.toothNumber != toothNumber ||
      oldDelegate.wholeStatus != wholeStatus ||
      oldDelegate.isSelected != isSelected ||
      oldDelegate.isHovered != isHovered ||
      !_mapsEqual(oldDelegate.surfaces, surfaces);

  bool _mapsEqual(Map<String, String> a, Map<String, String> b) {
    if (a.length != b.length) return false;
    for (final k in a.keys) {
      if (a[k] != b[k]) return false;
    }
    return true;
  }
}

/// Rounded anatomical 5-surface occlusal diagram (`M`, `O`, `D`, `B`, `L`).
/// Used both in compact form beside every tooth and enlarged in the Clinical Inspector.
class OcclusalSurfaceRingPainter extends CustomPainter {
  const OcclusalSurfaceRingPainter({
    required this.wholeStatus,
    required this.surfaces,
    this.showLabels = false,
    this.isSelected = false,
  });

  final ToothStatus wholeStatus;
  final Map<String, String> surfaces;
  final bool showLabels;
  final bool isSelected;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final outerR = math.min(cx, cy) - 1.5;
    final innerR = outerR * 0.44;
    final center = Offset(cx, cy);

    final isAbsent = wholeStatus == ToothStatus.missing ||
        wholeStatus == ToothStatus.extracted;
    final palette = ToothVisualPalette.forStatus(wholeStatus);

    if (isAbsent) {
      canvas.drawCircle(
        center,
        outerR,
        Paint()..color = palette.enamelMid.withValues(alpha: 0.45),
      );
      canvas.drawCircle(
        center,
        outerR,
        Paint()
          ..color = palette.stroke.withValues(alpha: 0.65)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
      if (wholeStatus == ToothStatus.extracted) {
        final xPaint = Paint()
          ..color = const Color(0xFFDC2626)
          ..strokeWidth = showLabels ? 2.6 : 1.6
          ..strokeCap = StrokeCap.round;
        final d = outerR * 0.55;
        canvas.drawLine(Offset(cx - d, cy - d), Offset(cx + d, cy + d), xPaint);
        canvas.drawLine(Offset(cx + d, cy - d), Offset(cx - d, cy + d), xPaint);
      }
      return;
    }

    // 4 curved annular sectors: Top=b (-135°..-45°), Right=d (-45°..45°),
    // Bottom=l (45°..135°), Left=m (135°..225°)
    final sectors = <({String key, double startDeg, double sweepDeg, Offset labelOffset})>[
      (key: 'b', startDeg: -135, sweepDeg: 90, labelOffset: Offset(0, -(outerR + innerR) / 2)),
      (key: 'd', startDeg: -45, sweepDeg: 90, labelOffset: Offset((outerR + innerR) / 2, 0)),
      (key: 'l', startDeg: 45, sweepDeg: 90, labelOffset: Offset(0, (outerR + innerR) / 2)),
      (key: 'm', startDeg: 135, sweepDeg: 90, labelOffset: Offset(-(outerR + innerR) / 2, 0)),
    ];

    final borderPaint = Paint()
      ..color = const Color(0xFF64748B)
      ..style = PaintingStyle.stroke
      ..strokeWidth = showLabels ? 1.4 : 0.9;

    final outerRect = Rect.fromCircle(center: center, radius: outerR);
    final innerRect = Rect.fromCircle(center: center, radius: innerR);

    for (final s in sectors) {
      final start = s.startDeg * math.pi / 180;
      final sweep = s.sweepDeg * math.pi / 180;
      final path = Path()
        ..arcTo(outerRect, start, sweep, false)
        ..arcTo(innerRect, start + sweep, -sweep, false)
        ..close();

      final st = surfaces[s.key] ?? 'sound';
      canvas.drawPath(
        path,
        Paint()..color = ToothVisualPalette.surfaceFill(st),
      );
      canvas.drawPath(path, borderPaint);

      if (showLabels) {
        _drawSurfaceLetter(
          canvas,
          s.key.toUpperCase(),
          center + s.labelOffset,
          isHighlighted: st != 'sound',
        );
      }
    }

    // Center occlusal circle ('o')
    final oStatus = surfaces['o'] ?? 'sound';
    canvas.drawCircle(
      center,
      innerR,
      Paint()..color = ToothVisualPalette.surfaceFill(oStatus),
    );
    canvas.drawCircle(center, innerR, borderPaint);

    if (showLabels) {
      _drawSurfaceLetter(
        canvas,
        'O',
        center,
        isHighlighted: oStatus != 'sound',
      );
    }

    // Whole-tooth status halo ring for crown / implant / bridge / rootCanal
    if (wholeStatus == ToothStatus.crown ||
        wholeStatus == ToothStatus.implant ||
        wholeStatus == ToothStatus.bridge ||
        wholeStatus == ToothStatus.rootCanal) {
      canvas.drawCircle(
        center,
        outerR,
        Paint()
          ..color = palette.stroke
          ..style = PaintingStyle.stroke
          ..strokeWidth = showLabels ? 3.2 : 2.1,
      );
    } else if (isSelected) {
      canvas.drawCircle(
        center,
        outerR,
        Paint()
          ..color = const Color(0xFF0D9488)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    }
  }

  void _drawSurfaceLetter(
    Canvas canvas,
    String text,
    Offset center, {
    required bool isHighlighted,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: isHighlighted ? Colors.white : const Color(0xFF334155),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  /// Maps a tap point on the circular occlusal diagram to `m`, `o`, `d`, `b`, or `l`.
  static String hitTestSurface(Offset pos, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final dx = pos.dx - cx;
    final dy = pos.dy - cy;
    final dist = math.sqrt(dx * dx + dy * dy);
    final innerR = (math.min(cx, cy) - 1.5) * 0.44;
    if (dist <= innerR) return 'o';
    if (dy.abs() > dx.abs()) {
      return dy < 0 ? 'b' : 'l';
    }
    return dx < 0 ? 'm' : 'd';
  }

  @override
  bool shouldRepaint(covariant OcclusalSurfaceRingPainter oldDelegate) =>
      oldDelegate.wholeStatus != wholeStatus ||
      oldDelegate.showLabels != showLabels ||
      oldDelegate.isSelected != isSelected ||
      oldDelegate.surfaces.toString() != surfaces.toString();
}

/// Soft anatomical pink gingival mucosa arch backdrop painted behind upper & lower jaw roots.
class DentalArchGingivaPainter extends CustomPainter {
  const DentalArchGingivaPainter({required this.arch});

  final DentalArch arch;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path();

    if (arch == DentalArch.maxillary) {
      // Dome-shaped upper gingiva fading softly toward occlusal plane
      path
        ..moveTo(0, 0)
        ..lineTo(w, 0)
        ..lineTo(w, h * 0.54)
        ..quadraticBezierTo(w * 0.5, h * 0.28, 0, h * 0.54)
        ..close();

      canvas.drawPath(
        path,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(w / 2, 0),
            Offset(w / 2, h * 0.56),
            [
              ToothVisualPalette.gingivaTop.withValues(alpha: 0.48),
              ToothVisualPalette.gingivaMid.withValues(alpha: 0.28),
              Colors.transparent,
            ],
            const [0.0, 0.55, 1.0],
          ),
      );
      canvas.drawPath(
        Path()
          ..moveTo(12, h * 0.50)
          ..quadraticBezierTo(w * 0.5, h * 0.26, w - 12, h * 0.50),
        Paint()
          ..color = ToothVisualPalette.gingivaEdge.withValues(alpha: 0.42)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    } else {
      // Bowl-shaped lower gingiva cradling mandibular roots
      path
        ..moveTo(0, h)
        ..lineTo(w, h)
        ..lineTo(w, h * 0.46)
        ..quadraticBezierTo(w * 0.5, h * 0.72, 0, h * 0.46)
        ..close();

      canvas.drawPath(
        path,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(w / 2, h),
            Offset(w / 2, h * 0.44),
            [
              ToothVisualPalette.gingivaTop.withValues(alpha: 0.48),
              ToothVisualPalette.gingivaMid.withValues(alpha: 0.28),
              Colors.transparent,
            ],
            const [0.0, 0.55, 1.0],
          ),
      );
      canvas.drawPath(
        Path()
          ..moveTo(12, h * 0.50)
          ..quadraticBezierTo(w * 0.5, h * 0.74, w - 12, h * 0.50),
        Paint()
          ..color = ToothVisualPalette.gingivaEdge.withValues(alpha: 0.42)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }
  }

  @override
  bool shouldRepaint(covariant DentalArchGingivaPainter oldDelegate) =>
      oldDelegate.arch != arch;
}
