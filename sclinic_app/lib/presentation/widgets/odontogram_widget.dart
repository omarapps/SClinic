import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/utils/arabic_labels.dart';
import '../../data/local/database.dart';
import '../../domain/enums/sclinic_enums.dart';
import 'anatomical_tooth_painter.dart';

enum DentitionMode { permanent, primary, mixed }

/// Interactive Anatomical FDI 4-Quadrant Dental Odontogram (`ADR-SCL-04` / `SCL-T13`).
///
/// Follows a safe **Select-First → Draft-Edit → Explicit-Save** clinical workflow
/// (zero auto-save on click to prevent accidental charting errors):
/// 1. Clicking any tooth selects it and loads its saved record into a local draft.
/// 2. The clinician edits status, 5 surfaces (`M/O/D/B/L`), and diagnosis notes
///    inside the dedicated Diagnosis Panel with a live preview on the arch.
/// 3. Changes are persisted ONLY when the clinician presses **"حفظ التشخيص"**.
/// 4. Switching teeth while unsaved draft changes exist prompts a confirmation dialog.
class OdontogramWidget extends StatefulWidget {
  const OdontogramWidget({
    super.key,
    required this.records,
    required this.onToothUpdated,
    this.onToothSelectedForPlan,
    this.readOnly = false,
  });

  final List<ToothRecord> records;
  final Future<void> Function(
    int toothNumber,
    ToothStatus status,
    Map<String, String> surfaces,
    String? notes,
  ) onToothUpdated;
  final void Function(int toothNumber, String? lastSurface)?
      onToothSelectedForPlan;
  final bool readOnly;

  @override
  State<OdontogramWidget> createState() => _OdontogramWidgetState();
}

class _OdontogramWidgetState extends State<OdontogramWidget> {
  DentitionMode _mode = DentitionMode.permanent;
  bool _showOcclusalRings = true;
  ToothStatus? _highlightFilter;

  int? _selectedTooth;
  int? _hoveredTooth;

  // Isolated draft state for the currently selected tooth (never auto-saved)
  ToothStatus _draftStatus = ToothStatus.sound;
  Map<String, String> _draftSurfaces = _emptySurfaces();
  String _draftNotes = '';
  String _surfaceTool = 'carious'; // 'carious' | 'restored' | 'sound'
  String? _lastEditedSurface;

  // Saved baseline snapshot of the selected tooth for accurate dirty detection
  ToothStatus _baselineStatus = ToothStatus.sound;
  Map<String, String> _baselineSurfaces = _emptySurfaces();
  String _baselineNotes = '';

  bool _isSaving = false;
  int? _justSavedTooth;

  late final TextEditingController _notesController;

  static const _upperRightPerm = [18, 17, 16, 15, 14, 13, 12, 11];
  static const _upperLeftPerm = [21, 22, 23, 24, 25, 26, 27, 28];
  static const _lowerRightPerm = [48, 47, 46, 45, 44, 43, 42, 41];
  static const _lowerLeftPerm = [31, 32, 33, 34, 35, 36, 37, 38];

  static const _upperRightPrim = [55, 54, 53, 52, 51];
  static const _upperLeftPrim = [61, 62, 63, 64, 65];
  static const _lowerRightPrim = [85, 84, 83, 82, 81];
  static const _lowerLeftPrim = [71, 72, 73, 74, 75];

  static const _quickDiagnosisTemplates = [
    'تسوس سطحي',
    'تسوس عميق',
    'التهاب عصب',
    'خراج جذري',
    'كسر بالتاج',
    'حشو تجميلي',
    'علاج جذور',
    'طربوش زيركون',
    'خلع',
    'زراعة سن',
  ];

  static Map<String, String> _emptySurfaces() => {
        'm': 'sound',
        'o': 'sound',
        'd': 'sound',
        'b': 'sound',
        'l': 'sound',
      };

  @override
  void initState() {
    super.initState();
    _notesController = TextEditingController();
  }

  @override
  void didUpdateWidget(covariant OdontogramWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Keep baseline synced with refreshed DB records when no local draft is dirty.
    if (_selectedTooth != null && !_hasUnsavedChanges && !_isSaving) {
      _loadToothIntoDraft(_selectedTooth!, updateController: true);
    }
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Map<int, ToothRecord> get _byNumber =>
      {for (final r in widget.records) r.toothNumber: r};

  Map<ToothStatus, int> get _statusCounts {
    final counts = <ToothStatus, int>{};
    for (final rec in widget.records) {
      final st = ToothStatus.fromDbValue(rec.toothStatus);
      if (st == ToothStatus.sound) continue;
      counts[st] = (counts[st] ?? 0) + 1;
    }
    return counts;
  }

  List<ToothRecord> get _recordedFindings {
    final list = widget.records.where((r) {
      final hasNotes = r.notes != null && r.notes!.trim().isNotEmpty;
      return r.toothStatus != ToothStatus.sound.dbValue || hasNotes;
    }).toList();
    list.sort((a, b) => a.toothNumber.compareTo(b.toothNumber));
    return list;
  }

  bool get _hasUnsavedChanges {
    if (_selectedTooth == null) return false;
    if (_draftStatus != _baselineStatus) return true;
    if (_draftNotes.trim() != _baselineNotes.trim()) return true;
    for (final key in const ['m', 'o', 'd', 'b', 'l']) {
      if ((_draftSurfaces[key] ?? 'sound') !=
          (_baselineSurfaces[key] ?? 'sound')) {
        return true;
      }
    }
    return false;
  }

  Map<String, String> _decodeSurfaces(ToothRecord? rec) {
    if (rec == null) return _emptySurfaces();
    try {
      final decoded = jsonDecode(rec.surfacesJson);
      if (decoded is Map) {
        return {
          'm': (decoded['m'] ?? 'sound').toString(),
          'o': (decoded['o'] ?? 'sound').toString(),
          'd': (decoded['d'] ?? 'sound').toString(),
          'b': (decoded['b'] ?? 'sound').toString(),
          'l': (decoded['l'] ?? 'sound').toString(),
        };
      }
    } catch (_) {}
    return _emptySurfaces();
  }

  void _loadToothIntoDraft(int toothNumber, {bool updateController = true}) {
    final rec = _byNumber[toothNumber];
    final status = rec != null
        ? ToothStatus.fromDbValue(rec.toothStatus)
        : ToothStatus.sound;
    final surfaces = _decodeSurfaces(rec);
    final notes = rec?.notes ?? '';

    _selectedTooth = toothNumber;
    _baselineStatus = status;
    _baselineSurfaces = Map<String, String>.from(surfaces);
    _baselineNotes = notes;

    _draftStatus = status;
    _draftSurfaces = Map<String, String>.from(surfaces);
    _draftNotes = notes;
    _lastEditedSurface = null;

    if (updateController && _notesController.text != notes) {
      _notesController.text = notes;
      _notesController.selection =
          TextSelection.collapsed(offset: notes.length);
    }
  }

  /// Step 1: Select a tooth without mutating or auto-saving anything.
  /// If another tooth has unsaved draft edits, prompts the clinician first.
  Future<void> _requestSelectTooth(int toothNumber) async {
    if (_selectedTooth == toothNumber) return;

    if (_selectedTooth != null && _hasUnsavedChanges && !widget.readOnly) {
      final decision = await _confirmUnsavedChanges(_selectedTooth!);
      if (!mounted || decision == _UnsavedAction.stay) return;
      if (decision == _UnsavedAction.save) {
        final ok = await _saveDraft();
        if (!ok || !mounted) return;
      }
    }

    setState(() {
      _justSavedTooth = null;
      _loadToothIntoDraft(toothNumber);
    });
  }

  Future<void> _requestCloseEditor() async {
    if (_selectedTooth == null) return;
    if (_hasUnsavedChanges && !widget.readOnly) {
      final decision = await _confirmUnsavedChanges(_selectedTooth!);
      if (!mounted || decision == _UnsavedAction.stay) return;
      if (decision == _UnsavedAction.save) {
        final ok = await _saveDraft();
        if (!ok || !mounted) return;
      }
    }
    setState(() {
      _selectedTooth = null;
      _justSavedTooth = null;
    });
  }

  Future<_UnsavedAction> _confirmUnsavedChanges(int toothNumber) async {
    final result = await showDialog<_UnsavedAction>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: Color(0xFFD97706)),
            const SizedBox(width: 8),
            Expanded(
              child: Text('تعديلات غير محفوظة على السن #$toothNumber'),
            ),
          ],
        ),
        content: const Text(
          'قمت بتعديل بيانات التشخيص لهذا السن ولم تضغط على "حفظ التشخيص" بعد. ماذا تريد أن تفعل؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(_UnsavedAction.stay),
            child: const Text('البقاء للتعديل'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(_UnsavedAction.discard),
            child: const Text('تجاهل التعديلات'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(ctx).pop(_UnsavedAction.save),
            icon: const Icon(Icons.save_outlined, size: 18),
            label: const Text('حفظ والانتقال'),
          ),
        ],
      ),
    );
    return result ?? _UnsavedAction.stay;
  }

  /// Updates the draft status in memory only (no DB write until explicit Save).
  void _setDraftStatus(ToothStatus status) {
    if (widget.readOnly || _selectedTooth == null) return;
    setState(() {
      _justSavedTooth = null;
      _draftStatus = status;
      if (status == ToothStatus.sound) {
        _draftSurfaces = _emptySurfaces();
      } else if (status == ToothStatus.carious) {
        _surfaceTool = 'carious';
      } else if (status == ToothStatus.restored) {
        _surfaceTool = 'restored';
      }
    });
  }

  /// Toggles a single surface (`m/o/d/b/l`) inside the local draft only.
  void _toggleDraftSurface(String surfaceKey) {
    if (widget.readOnly || _selectedTooth == null) return;
    if (_draftStatus == ToothStatus.missing ||
        _draftStatus == ToothStatus.extracted) {
      return;
    }
    setState(() {
      _justSavedTooth = null;
      final current = _draftSurfaces[surfaceKey] ?? 'sound';
      final next = (_surfaceTool == 'sound' || current == _surfaceTool)
          ? 'sound'
          : _surfaceTool;
      _draftSurfaces = Map<String, String>.from(_draftSurfaces)
        ..[surfaceKey] = next;
      _lastEditedSurface = surfaceKey.toUpperCase();

      // Roll up overall status when tooth is sound/carious/restored;
      // preserve prosthetic/endo status (crown/bridge/implant/rootCanal).
      if (_draftStatus == ToothStatus.sound ||
          _draftStatus == ToothStatus.carious ||
          _draftStatus == ToothStatus.restored) {
        _draftStatus = _rollupToothStatus(_draftSurfaces);
      }
    });
  }

  void _appendQuickDiagnosis(String template) {
    if (widget.readOnly || _selectedTooth == null) return;
    final current = _notesController.text.trim();
    if (current.contains(template)) return;
    final updated = current.isEmpty ? template : '$current — $template';
    setState(() {
      _justSavedTooth = null;
      _draftNotes = updated;
      _notesController.text = updated;
      _notesController.selection =
          TextSelection.collapsed(offset: updated.length);
    });
  }

  void _resetDraftToSound() {
    if (widget.readOnly || _selectedTooth == null) return;
    setState(() {
      _justSavedTooth = null;
      _draftStatus = ToothStatus.sound;
      _draftSurfaces = _emptySurfaces();
      _draftNotes = '';
      _notesController.clear();
    });
  }

  void _discardDraftChanges() {
    if (_selectedTooth == null) return;
    setState(() {
      _justSavedTooth = null;
      _loadToothIntoDraft(_selectedTooth!);
    });
  }

  /// Explicit Save — the ONLY path that writes changes via `widget.onToothUpdated`.
  Future<bool> _saveDraft() async {
    final tooth = _selectedTooth;
    if (tooth == null || widget.readOnly || _isSaving) return false;

    final statusToSave = _draftStatus;
    final surfacesToSave = Map<String, String>.from(_draftSurfaces);
    final trimmedNotes = _draftNotes.trim();
    final notesToSave = trimmedNotes.isEmpty ? null : trimmedNotes;

    setState(() => _isSaving = true);
    try {
      await widget.onToothUpdated(
        tooth,
        statusToSave,
        surfacesToSave,
        notesToSave,
      );
      if (!mounted) return true;
      setState(() {
        _isSaving = false;
        _baselineStatus = statusToSave;
        _baselineSurfaces = Map<String, String>.from(surfacesToSave);
        _baselineNotes = notesToSave ?? '';
        _draftNotes = notesToSave ?? '';
        _justSavedTooth = tooth;
      });
      return true;
    } catch (_) {
      if (mounted) {
        setState(() => _isSaving = false);
      }
      rethrow;
    }
  }

  ToothStatus _rollupToothStatus(Map<String, String> surfaces) {
    final vals = surfaces.values.toSet();
    if (vals.contains(ToothStatus.carious.dbValue)) return ToothStatus.carious;
    if (vals.contains(ToothStatus.restored.dbValue)) return ToothStatus.restored;
    return ToothStatus.sound;
  }

  @override
  Widget build(BuildContext context) {
    final counts = _statusCounts;
    final findings = _recordedFindings;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildTopControlAndLegendBar(context, counts),
        const SizedBox(height: 14),
        _buildDentalArchCard(context),
        const SizedBox(height: 14),
        if (_selectedTooth != null)
          _buildClinicalDiagnosisEditor(context, _selectedTooth!)
        else
          _buildSelectToothPromptCard(),
        const SizedBox(height: 14),
        _buildRecordedFindingsCard(context, findings),
      ],
    );
  }

  Widget _buildTopControlAndLegendBar(
    BuildContext context,
    Map<ToothStatus, int> counts,
  ) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SegmentedButton<DentitionMode>(
                segments: const [
                  ButtonSegment(
                    value: DentitionMode.permanent,
                    label: Text('دائمة (32)'),
                  ),
                  ButtonSegment(
                    value: DentitionMode.primary,
                    label: Text('لبنية (20)'),
                  ),
                  ButtonSegment(
                    value: DentitionMode.mixed,
                    label: Text('مختلطة'),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (s) => setState(() => _mode = s.first),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilterChip(
                    avatar: Icon(
                      _showOcclusalRings
                          ? Icons.donut_large_rounded
                          : Icons.donut_large_outlined,
                      size: 16,
                      color: _showOcclusalRings
                          ? const Color(0xFF0F766E)
                          : const Color(0xFF64748B),
                    ),
                    label: const Text('حلقات الأسطح (M/O/D/B/L)'),
                    selected: _showOcclusalRings,
                    onSelected: (v) => setState(() => _showOcclusalRings = v),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0FDFA),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFF99F6E4)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          size: 15,
                          color: Color(0xFF0F766E),
                        ),
                        SizedBox(width: 6),
                        Text(
                          'حفظ يدوي آمن — اختر السن أولاً ثم عدّل واحفظ',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F766E),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Divider(height: 1, color: Color(0xFFE2E8F0)),
          ),
          // Status Legend & Highlight Filter (read-only visual filter — never paints teeth!)
          Wrap(
            spacing: 7,
            runSpacing: 7,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'دليل الحالات (تصفية عرض):',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF475569),
                ),
              ),
              ...ToothStatus.values.map((st) {
                final palette = ToothVisualPalette.forStatus(st);
                final count = counts[st] ?? 0;
                final isFiltered = _highlightFilter == st;
                return FilterChip(
                  selected: isFiltered,
                  showCheckmark: false,
                  backgroundColor: Colors.white,
                  selectedColor: palette.badgeFill,
                  side: BorderSide(
                    color:
                        isFiltered ? palette.stroke : const Color(0xFFE2E8F0),
                    width: isFiltered ? 1.5 : 1.0,
                  ),
                  avatar: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: st == ToothStatus.sound
                          ? palette.enamelMid
                          : palette.accent,
                      shape: BoxShape.circle,
                      border: Border.all(color: palette.stroke, width: 1.3),
                    ),
                  ),
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        ArabicLabels.toothStatus(st.dbValue),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              isFiltered ? FontWeight.w800 : FontWeight.w500,
                          color: isFiltered
                              ? palette.badgeText
                              : const Color(0xFF334155),
                        ),
                      ),
                      if (count > 0) ...[
                        const SizedBox(width: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: palette.stroke.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '$count',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: palette.badgeText,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  onSelected: (_) => setState(() {
                    _highlightFilter = _highlightFilter == st ? null : st;
                  }),
                );
              }),
              if (_highlightFilter != null)
                TextButton.icon(
                  onPressed: () => setState(() => _highlightFilter = null),
                  icon: const Icon(Icons.clear, size: 15),
                  label: const Text('إظهار الكل'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDentalArchCard(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final availW =
            constraints.maxWidth.isFinite ? constraints.maxWidth : 800.0;
        final scale = ((availW - 48) / 720.0).clamp(0.95, 1.24);

        return Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFFFFFFF), Color(0xFFF8FAFC), Color(0xFFFFFFFF)],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFE2E8F0)),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
            child: Column(
              children: [
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _orientationPill('يمين المريض (Q1/Q4)'),
                          const Text(
                            'الفك العلوي • Maxillary',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F766E),
                            ),
                          ),
                          _orientationPill('يسار المريض (Q2/Q3)'),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: math.max(0, availW - 26),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildArchSection(
                            arch: DentalArch.maxillary,
                            children: [
                              if (_mode == DentitionMode.permanent ||
                                  _mode == DentitionMode.mixed)
                                _buildJawRow(
                                  rightSide: _upperRightPerm,
                                  leftSide: _upperLeftPerm,
                                  arch: DentalArch.maxillary,
                                  scale: scale,
                                ),
                              if (_mode == DentitionMode.primary ||
                                  _mode == DentitionMode.mixed) ...[
                                if (_mode == DentitionMode.mixed)
                                  const SizedBox(height: 6),
                                _buildJawRow(
                                  rightSide: _upperRightPrim,
                                  leftSide: _upperLeftPrim,
                                  arch: DentalArch.maxillary,
                                  scale: scale,
                                ),
                              ],
                            ],
                          ),
                          _buildOcclusalPlaneDivider(),
                          _buildArchSection(
                            arch: DentalArch.mandibular,
                            children: [
                              if (_mode == DentitionMode.primary ||
                                  _mode == DentitionMode.mixed) ...[
                                _buildJawRow(
                                  rightSide: _lowerRightPrim,
                                  leftSide: _lowerLeftPrim,
                                  arch: DentalArch.mandibular,
                                  scale: scale,
                                ),
                                if (_mode == DentitionMode.mixed)
                                  const SizedBox(height: 6),
                              ],
                              if (_mode == DentitionMode.permanent ||
                                  _mode == DentitionMode.mixed)
                                _buildJawRow(
                                  rightSide: _lowerRightPerm,
                                  leftSide: _lowerLeftPerm,
                                  arch: DentalArch.mandibular,
                                  scale: scale,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'الفك السفلي • Mandibular',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F766E),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _orientationPill(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: Color(0xFF475569),
        ),
      ),
    );
  }

  Widget _buildArchSection({
    required DentalArch arch,
    required List<Widget> children,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: CustomPaint(
        painter: DentalArchGingivaPainter(arch: arch),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: children,
          ),
        ),
      ),
    );
  }

  Widget _buildOcclusalPlaneDivider() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 180, height: 1.2, color: const Color(0xFFCBD5E1)),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 10),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFFF0FDFA),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF99F6E4)),
            ),
            child: const Text(
              'خط الإطباق • Occlusal Plane',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: Color(0xFF0F766E),
              ),
            ),
          ),
          Container(width: 180, height: 1.2, color: const Color(0xFFCBD5E1)),
        ],
      ),
    );
  }

  Widget _buildJawRow({
    required List<int> rightSide,
    required List<int> leftSide,
    required DentalArch arch,
    required double scale,
  }) {
    final halfCount = rightSide.length;
    final isPrimaryRow = DentalAnatomy.isPrimary(rightSide.first);
    final maxLift = isPrimaryRow ? 8.0 : 14.0;
    final maxDeg = isPrimaryRow ? 6.0 : 9.0;

    return Padding(
      padding: EdgeInsets.only(
        top: arch == DentalArch.maxillary ? 2 : maxLift,
        bottom: arch == DentalArch.maxillary ? maxLift : 2,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: arch == DentalArch.maxillary
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < rightSide.length; i++)
            _buildToothTile(
              toothNumber: rightSide[i],
              arch: arch,
              indexFromMidline: (rightSide.length - 1) - i,
              halfCount: halfCount,
              isLeftSide: false,
              scale: scale,
              maxLift: maxLift,
              maxDeg: maxDeg,
            ),
          Container(
            width: 2,
            height: (isPrimaryRow ? 74 : 92) * scale,
            margin: EdgeInsets.symmetric(horizontal: 7 * scale),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  const Color(0xFF14B8A6).withValues(alpha: 0.15),
                  const Color(0xFF0D9488).withValues(alpha: 0.75),
                  const Color(0xFF14B8A6).withValues(alpha: 0.15),
                ],
              ),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          for (var i = 0; i < leftSide.length; i++)
            _buildToothTile(
              toothNumber: leftSide[i],
              arch: arch,
              indexFromMidline: i,
              halfCount: halfCount,
              isLeftSide: true,
              scale: scale,
              maxLift: maxLift,
              maxDeg: maxDeg,
            ),
        ],
      ),
    );
  }

  Widget _buildToothTile({
    required int toothNumber,
    required DentalArch arch,
    required int indexFromMidline,
    required int halfCount,
    required bool isLeftSide,
    required double scale,
    required double maxLift,
    required double maxDeg,
  }) {
    final isSelected = _selectedTooth == toothNumber;
    final isHovered = _hoveredTooth == toothNumber;
    final isDirtySelected = isSelected && _hasUnsavedChanges;

    // Show live draft preview on the selected tooth; saved state on all other teeth.
    final rec = _byNumber[toothNumber];
    final ToothStatus status;
    final Map<String, String> surfaces;
    final String? notes;
    if (isSelected) {
      status = _draftStatus;
      surfaces = _draftSurfaces;
      notes = _draftNotes.trim().isEmpty ? null : _draftNotes.trim();
    } else {
      status = rec != null
          ? ToothStatus.fromDbValue(rec.toothStatus)
          : ToothStatus.sound;
      surfaces = _decodeSurfaces(rec);
      notes = rec?.notes;
    }

    final palette = ToothVisualPalette.forStatus(status);
    final isPrimary = DentalAnatomy.isPrimary(toothNumber);
    final isDimmedByFilter =
        _highlightFilter != null && status != _highlightFilter && !isSelected;

    final tileWidth = DentalAnatomy.baseWidthOf(toothNumber) * scale;
    final toothHeight = (isPrimary ? 56.0 : 68.0) * scale;
    final ringSize = (isPrimary ? 21.0 : 24.0) * scale;

    final curve = DentalAnatomy.archCurve(
      indexFromMidline: indexFromMidline,
      halfCount: halfCount,
      arch: arch,
      isLeftSide: isLeftSide,
      maxLift: maxLift,
      maxDeg: maxDeg,
    );

    final affectedSurfaces = surfaces.entries
        .where((e) => e.value != 'sound')
        .map((e) => e.key.toUpperCase())
        .join(', ');
    final tooltipText =
        'سن $toothNumber — ${DentalAnatomy.fullNameAr(toothNumber)}\n'
        'الحالة: ${ArabicLabels.toothStatus(status.dbValue)}'
        '${isDirtySelected ? ' (غير محفوظ)' : ''}'
        '${affectedSurfaces.isNotEmpty ? ' ($affectedSurfaces)' : ''}'
        '${notes != null && notes.isNotEmpty ? '\nتشخيص: $notes' : ''}\n'
        'انقر لتحديد السن وفتح لوحة التشخيص';

    final fdiBadge = AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: isDirtySelected
            ? const Color(0xFFD97706)
            : isSelected
                ? const Color(0xFF0D9488)
                : (status == ToothStatus.sound
                    ? Colors.white.withValues(alpha: 0.85)
                    : palette.badgeFill),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: isDirtySelected
              ? const Color(0xFFB45309)
              : isSelected
                  ? const Color(0xFF0F766E)
                  : (status == ToothStatus.sound
                      ? const Color(0xFFCBD5E1)
                      : palette.stroke.withValues(alpha: 0.7)),
          width: isSelected ? 1.5 : 0.9,
        ),
      ),
      child: Text(
        isDirtySelected ? '$toothNumber*' : '$toothNumber',
        style: TextStyle(
          fontSize: (10.5 * scale).clamp(9.5, 12.0),
          fontWeight: FontWeight.w800,
          color: isSelected
              ? Colors.white
              : (status == ToothStatus.sound
                  ? const Color(0xFF334155)
                  : palette.badgeText),
        ),
      ),
    );

    final anatomicalDrawing = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hoveredTooth = toothNumber),
      onExit: (_) {
        if (_hoveredTooth == toothNumber) {
          setState(() => _hoveredTooth = null);
        }
      },
      child: GestureDetector(
        key: ValueKey('tooth_$toothNumber'),
        behavior: HitTestBehavior.opaque,
        onTap: () => _requestSelectTooth(toothNumber),
        child: Transform.rotate(
          angle: curve.angleRad,
          child: AnimatedScale(
            scale: isHovered ? 1.07 : (isSelected ? 1.05 : 1.0),
            duration: const Duration(milliseconds: 130),
            child: CustomPaint(
              size: Size(tileWidth, toothHeight),
              painter: AnatomicalToothPainter(
                toothNumber: toothNumber,
                wholeStatus: status,
                surfaces: surfaces,
                isSelected: isSelected,
                isHovered: isHovered,
              ),
            ),
          ),
        ),
      ),
    );

    final occlusalRing = GestureDetector(
      key: ValueKey('tooth_ring_$toothNumber'),
      onTap: () => _requestSelectTooth(toothNumber),
      child: CustomPaint(
        size: Size(ringSize, ringSize),
        painter: OcclusalSurfaceRingPainter(
          wholeStatus: status,
          surfaces: surfaces,
          isSelected: isSelected,
        ),
      ),
    );

    return Tooltip(
      message: tooltipText,
      waitDuration: const Duration(milliseconds: 350),
      child: AnimatedOpacity(
        opacity: isDimmedByFilter ? 0.28 : 1.0,
        duration: const Duration(milliseconds: 160),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 1.5 * scale),
          child: Transform.translate(
            offset: Offset(0, curve.offsetY),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: arch == DentalArch.maxillary
                  ? [
                      fdiBadge,
                      const SizedBox(height: 3),
                      anatomicalDrawing,
                      if (_showOcclusalRings) ...[
                        const SizedBox(height: 3),
                        occlusalRing,
                      ],
                    ]
                  : [
                      if (_showOcclusalRings) ...[
                        occlusalRing,
                        const SizedBox(height: 3),
                      ],
                      anatomicalDrawing,
                      const SizedBox(height: 3),
                      fdiBadge,
                    ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSelectToothPromptCard() {
    return Container(
      key: const ValueKey('odontogram_empty_selection'),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFCBD5E1)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFCCFBF1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.touch_app_rounded,
              color: Color(0xFF0F766E),
              size: 22,
            ),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'اختر سناً أو ضرساً من المخطط أولاً لبدء التشخيص',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
                SizedBox(height: 3),
                Text(
                  'لن يتم تعديل أو حفظ أي بيانات بمجرد النقر — اختر السن، عدّل الحالة والأسطح والملاحظات، ثم اضغط "حفظ التشخيص".',
                  style: TextStyle(fontSize: 12, color: Color(0xFF475569)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClinicalDiagnosisEditor(BuildContext context, int toothNumber) {
    final palette = ToothVisualPalette.forStatus(_draftStatus);
    final kind = DentalAnatomy.kindOf(toothNumber);
    final isAbsent = _draftStatus == ToothStatus.missing ||
        _draftStatus == ToothStatus.extracted;
    final hasUnsaved = _hasUnsavedChanges;
    final justSaved = _justSavedTooth == toothNumber && !hasUnsaved;

    return Container(
      key: const ValueKey('odontogram_inspector'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: hasUnsaved
              ? const Color(0xFFF59E0B)
              : const Color(0xFF5EEAD4),
          width: 1.6,
        ),
        boxShadow: [
          BoxShadow(
            color: (hasUnsaved
                    ? const Color(0xFFD97706)
                    : const Color(0xFF0D9488))
                .withValues(alpha: 0.08),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Selected Tooth Identity & Draft State Banner
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: hasUnsaved
                          ? const Color(0xFFD97706)
                          : const Color(0xFF0D9488),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'FDI #$toothNumber',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        DentalAnatomy.fullNameAr(toothNumber),
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      Text(
                        'النوع: ${DentalAnatomy.kindLabelAr(kind)} • عدد الجذور: ${DentalAnatomy.rootCountOf(toothNumber)}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (hasUnsaved)
                    Container(
                      key: const ValueKey('odontogram_unsaved_badge'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFFF59E0B)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.edit_note_rounded,
                            size: 15,
                            color: Color(0xFFB45309),
                          ),
                          SizedBox(width: 4),
                          Text(
                            'تعديلات غير محفوظة',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFB45309),
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (justSaved)
                    Container(
                      key: const ValueKey('odontogram_saved_badge'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDCFCE7),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFF16A34A)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.check_circle_outline,
                            size: 15,
                            color: Color(0xFF15803D),
                          ),
                          SizedBox(width: 4),
                          Text(
                            'تم حفظ التشخيص',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF15803D),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: palette.badgeFill,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: palette.stroke),
                    ),
                    child: Text(
                      ArabicLabels.toothStatus(_draftStatus.dbValue),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: palette.badgeText,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: 'إغلاق لوحة التشخيص',
                    onPressed: _requestCloseEditor,
                    icon: const Icon(Icons.close, size: 19),
                  ),
                ],
              ),
            ],
          ),

          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1, color: Color(0xFFE2E8F0)),
          ),

          // 2. Main Interactive Diagnosis Form (Live Visual Preview + Status + Surfaces + Notes)
          Wrap(
            spacing: 20,
            runSpacing: 16,
            crossAxisAlignment: WrapCrossAlignment.start,
            children: [
              // Column A: Enlarged Live Anatomical Preview + 5-Surface Interactive Dial
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Live anatomical preview
                        SizedBox(
                          width: 84,
                          height: 120,
                          child: CustomPaint(
                            painter: AnatomicalToothPainter(
                              toothNumber: toothNumber,
                              wholeStatus: _draftStatus,
                              surfaces: _draftSurfaces,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        // Enlarged 5-surface occlusal dial
                        Column(
                          children: [
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: GestureDetector(
                                key: const ValueKey('inspector_occlusal_dial'),
                                onTapUp: widget.readOnly || isAbsent
                                    ? null
                                    : (details) {
                                        final surface =
                                            OcclusalSurfaceRingPainter
                                                .hitTestSurface(
                                          details.localPosition,
                                          const Size(114, 114),
                                        );
                                        _toggleDraftSurface(surface);
                                      },
                                child: CustomPaint(
                                  size: const Size(114, 114),
                                  painter: OcclusalSurfaceRingPainter(
                                    wholeStatus: _draftStatus,
                                    surfaces: _draftSurfaces,
                                    showLabels: true,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              isAbsent
                                  ? 'الأسطح غير متاحة للسن المفقود/المخلوع'
                                  : 'انقر على سطح (M/O/D/B/L) للتعديل',
                              style: const TextStyle(
                                fontSize: 10.5,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    if (!isAbsent && !widget.readOnly) ...[
                      const SizedBox(height: 12),
                      // Surface edit tool selector (Caries / Restored / Clear)
                      SegmentedButton<String>(
                        style: const ButtonStyle(
                          visualDensity: VisualDensity.compact,
                        ),
                        segments: const [
                          ButtonSegment(
                            value: 'carious',
                            label: Text('تسوس سطح'),
                          ),
                          ButtonSegment(
                            value: 'restored',
                            label: Text('حشو سطح'),
                          ),
                          ButtonSegment(
                            value: 'sound',
                            label: Text('مسح السطح'),
                          ),
                        ],
                        selected: {_surfaceTool},
                        onSelectionChanged: (s) =>
                            setState(() => _surfaceTool = s.first),
                      ),
                      const SizedBox(height: 8),
                      // Explicit labeled 5-surface chips for fast one-click selection
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        children: const ['m', 'o', 'd', 'b', 'l'].map((k) {
                          return _buildSurfaceChip(k);
                        }).toList(),
                      ),
                    ],
                  ],
                ),
              ),

              // Column B: Tooth Status Selector + Structured Diagnosis & Clinical Notes
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 300, maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      '1. حالة السن / الضرس:',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF1E293B),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: ToothStatus.values.map((st) {
                        final p = ToothVisualPalette.forStatus(st);
                        final isSelectedStatus = _draftStatus == st;
                        return ChoiceChip(
                          key: ValueKey('status_choice_${st.dbValue}'),
                          selected: isSelectedStatus,
                          showCheckmark: true,
                          checkmarkColor: p.badgeText,
                          backgroundColor: const Color(0xFFF8FAFC),
                          selectedColor: p.badgeFill,
                          side: BorderSide(
                            color: isSelectedStatus
                                ? p.stroke
                                : const Color(0xFFCBD5E1),
                            width: isSelectedStatus ? 1.6 : 1.0,
                          ),
                          avatar: isSelectedStatus
                              ? null
                              : Container(
                                  width: 11,
                                  height: 11,
                                  decoration: BoxDecoration(
                                    color: st == ToothStatus.sound
                                        ? p.enamelMid
                                        : p.accent,
                                    shape: BoxShape.circle,
                                    border:
                                        Border.all(color: p.stroke, width: 1.2),
                                  ),
                                ),
                          label: Text(
                            ArabicLabels.toothStatus(st.dbValue),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: isSelectedStatus
                                  ? FontWeight.w800
                                  : FontWeight.w500,
                              color: isSelectedStatus
                                  ? p.badgeText
                                  : const Color(0xFF334155),
                            ),
                          ),
                          onSelected: widget.readOnly
                              ? null
                              : (_) => _setDraftStatus(st),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      '2. التشخيص السريع والملاحظات الإكلينيكية:',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF1E293B),
                      ),
                    ),
                    if (!widget.readOnly) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: _quickDiagnosisTemplates.map((tpl) {
                          return ActionChip(
                            visualDensity: VisualDensity.compact,
                            backgroundColor: const Color(0xFFF1F5F9),
                            side: const BorderSide(color: Color(0xFFCBD5E1)),
                            label: Text(
                              '+ $tpl',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF334155),
                              ),
                            ),
                            onPressed: () => _appendQuickDiagnosis(tpl),
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextField(
                      key: const ValueKey('odontogram_notes_field'),
                      controller: _notesController,
                      readOnly: widget.readOnly,
                      minLines: 2,
                      maxLines: 4,
                      onChanged: (val) => setState(() {
                        _justSavedTooth = null;
                        _draftNotes = val;
                      }),
                      decoration: const InputDecoration(
                        labelText: 'كتابة التشخيص والملاحظات الطبية على السن',
                        hintText:
                            'اكتب التشخيص التفصيلي، عمق التسوس، حساسية العصب، أو الإجراء المطلوب...',
                        border: OutlineInputBorder(),
                        alignLabelWithHint: true,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Divider(height: 1, color: Color(0xFFE2E8F0)),
          ),

          // 3. Explicit Save / Discard / Reset Action Bar
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    key: const ValueKey('odontogram_save_btn'),
                    onPressed: (!widget.readOnly && !_isSaving && hasUnsaved)
                        ? _saveDraft
                        : null,
                    icon: _isSaving
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.save_rounded, size: 18),
                    label: Text(_isSaving ? 'جارٍ الحفظ...' : 'حفظ التشخيص'),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('odontogram_discard_btn'),
                    onPressed: (!widget.readOnly && !_isSaving && hasUnsaved)
                        ? _discardDraftChanges
                        : null,
                    icon: const Icon(Icons.undo_rounded, size: 18),
                    label: const Text('إلغاء التعديلات'),
                  ),
                  TextButton.icon(
                    key: const ValueKey('odontogram_reset_btn'),
                    onPressed: (!widget.readOnly &&
                            !_isSaving &&
                            (_draftStatus != ToothStatus.sound ||
                                _draftNotes.trim().isNotEmpty))
                        ? _resetDraftToSound
                        : null,
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: const Text('إعادة كسليم'),
                  ),
                ],
              ),
              if (widget.onToothSelectedForPlan != null)
                OutlinedButton.icon(
                  onPressed: () => widget.onToothSelectedForPlan
                      ?.call(toothNumber, _lastEditedSurface),
                  icon: const Icon(Icons.playlist_add, size: 18),
                  label: const Text('إضافة السن إلى خطة العلاج'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSurfaceChip(String surfaceKey) {
    final st = _draftSurfaces[surfaceKey] ?? 'sound';
    final isMarked = st != 'sound';
    final fill = ToothVisualPalette.surfaceFill(st);
    return InkWell(
      key: ValueKey('surface_chip_$surfaceKey'),
      borderRadius: BorderRadius.circular(8),
      onTap: () => _toggleDraftSurface(surfaceKey),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: isMarked ? fill.withValues(alpha: 0.16) : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isMarked ? fill : const Color(0xFFCBD5E1),
            width: isMarked ? 1.4 : 1.0,
          ),
        ),
        child: Text(
          DentalAnatomy.surfaceNameAr(surfaceKey),
          style: TextStyle(
            fontSize: 11,
            fontWeight: isMarked ? FontWeight.w800 : FontWeight.w600,
            color: isMarked ? fill : const Color(0xFF475569),
          ),
        ),
      ),
    );
  }

  Widget _buildRecordedFindingsCard(
    BuildContext context,
    List<ToothRecord> findings,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Row(
              children: [
                const Icon(
                  Icons.assignment_outlined,
                  size: 18,
                  color: Color(0xFF0F766E),
                ),
                const SizedBox(width: 8),
                Text(
                  'سجل الحالات التشخيصية للأسنان (${findings.length})',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFE2E8F0)),
          if (findings.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20, horizontal: 16),
              child: Center(
                child: Text(
                  'جميع الأسنان سليمة حتى الآن — انقر على أي سن في المخطط لفتح لوحة التشخيص وتسجيل الحالة.',
                  style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: findings.length,
              separatorBuilder: (_, _) =>
                  const Divider(height: 1, color: Color(0xFFF1F5F9)),
              itemBuilder: (context, index) {
                final rec = findings[index];
                final status = ToothStatus.fromDbValue(rec.toothStatus);
                final palette = ToothVisualPalette.forStatus(status);
                final surfaces = _decodeSurfaces(rec);
                final affected = surfaces.entries
                    .where((e) => e.value != 'sound')
                    .toList();
                final isCurrentlySelected = _selectedTooth == rec.toothNumber;

                return InkWell(
                  onTap: () => _requestSelectTooth(rec.toothNumber),
                  child: Container(
                    color: isCurrentlySelected
                        ? const Color(0xFFF0FDFA)
                        : Colors.transparent,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: palette.badgeFill,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: palette.stroke),
                          ),
                          child: Text(
                            '#${rec.toothNumber}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: palette.badgeText,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                DentalAnatomy.fullNameAr(rec.toothNumber),
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              if (rec.notes != null &&
                                  rec.notes!.trim().isNotEmpty)
                                Text(
                                  rec.notes!,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: palette.badgeFill,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            ArabicLabels.toothStatus(status.dbValue),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: palette.badgeText,
                            ),
                          ),
                        ),
                        if (affected.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Wrap(
                            spacing: 4,
                            children: affected.map((e) {
                              final c =
                                  ToothVisualPalette.surfaceFill(e.value);
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: c.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: c.withValues(alpha: 0.6),
                                  ),
                                ),
                                child: Text(
                                  e.key.toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: c,
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ],
                        const SizedBox(width: 8),
                        const Icon(
                          Icons.edit_outlined,
                          size: 16,
                          color: Color(0xFF94A3B8),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

enum _UnsavedAction { stay, discard, save }
