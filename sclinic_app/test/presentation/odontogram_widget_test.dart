import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/data/local/database.dart';
import 'package:sclinic_app/domain/enums/sclinic_enums.dart';
import 'package:sclinic_app/presentation/widgets/anatomical_tooth_painter.dart';
import 'package:sclinic_app/presentation/widgets/odontogram_widget.dart';

ToothRecord _fakeRecord({
  required int toothNumber,
  required ToothStatus status,
  String surfacesJson =
      '{"m":"sound","o":"sound","d":"sound","b":"sound","l":"sound"}',
  String? notes,
}) {
  return ToothRecord(
    id: toothNumber,
    uuid: 'uuid-$toothNumber',
    remoteId: null,
    patientId: 1,
    toothNumber: toothNumber,
    isPresent: status != ToothStatus.missing && status != ToothStatus.extracted,
    isPrimary: toothNumber >= 51,
    surfacesJson: surfacesJson,
    toothStatus: status.dbValue,
    notes: notes,
    chartedAt: DateTime(2026, 12, 1),
    isSynced: false,
    updatedAt: DateTime(2026, 12, 1),
    deletedAt: null,
  );
}

void main() {
  test('DentalAnatomy classifies FDI teeth, roots, arches, and Arabic names',
      () {
    expect(DentalAnatomy.kindOf(11), AnatomicalToothKind.centralIncisor);
    expect(DentalAnatomy.kindOf(22), AnatomicalToothKind.lateralIncisor);
    expect(DentalAnatomy.kindOf(13), AnatomicalToothKind.canine);
    expect(DentalAnatomy.kindOf(14), AnatomicalToothKind.premolar);
    expect(DentalAnatomy.kindOf(36), AnatomicalToothKind.molar);
    expect(DentalAnatomy.kindOf(55), AnatomicalToothKind.molar);

    expect(DentalAnatomy.rootCountOf(16), 3);
    expect(DentalAnatomy.rootCountOf(36), 2);
    expect(DentalAnatomy.rootCountOf(14), 2);
    expect(DentalAnatomy.rootCountOf(44), 1);
    expect(DentalAnatomy.rootCountOf(13), 1);

    expect(DentalAnatomy.archOf(18), DentalArch.maxillary);
    expect(DentalAnatomy.archOf(36), DentalArch.mandibular);
    expect(DentalAnatomy.kindLabelAr(AnatomicalToothKind.premolar), 'ضاحك');
    expect(DentalAnatomy.fullNameAr(36), contains('ضرس أول'));
  });

  testWidgets(
      'Select-first workflow: tapping a tooth does NOT auto-save; edits persist only on explicit Save',
      (tester) async {
    int saveCalls = 0;
    int? savedTooth;
    ToothStatus? savedStatus;
    Map<String, String>? savedSurfaces;
    String? savedNotes;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: OdontogramWidget(
              records: const <ToothRecord>[],
              onToothUpdated: (tooth, status, surfaces, notes) async {
                saveCalls++;
                savedTooth = tooth;
                savedStatus = status;
                savedSurfaces = surfaces;
                savedNotes = notes;
              },
            ),
          ),
        ),
      ),
    );

    // Initially no tooth is selected and prompt is shown
    expect(
      find.byKey(const ValueKey('odontogram_empty_selection')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('tooth_36')), findsOneWidget);
    expect(find.byKey(const ValueKey('tooth_55')), findsNothing);

    // Step 1: Tap tooth 36 -> opens diagnosis panel WITHOUT auto-saving
    await tester.ensureVisible(find.byKey(const ValueKey('tooth_36')));
    await tester.tap(find.byKey(const ValueKey('tooth_36')));
    await tester.pump();

    expect(saveCalls, 0);
    expect(find.byKey(const ValueKey('odontogram_inspector')), findsOneWidget);

    // Step 2: Edit surface 'o' and notes in draft -> still zero auto-save
    await tester.ensureVisible(find.byKey(const ValueKey('surface_chip_o')));
    await tester.tap(find.byKey(const ValueKey('surface_chip_o')));
    await tester.pump();

    await tester.enterText(
      find.byKey(const ValueKey('odontogram_notes_field')),
      'تسوس إطباقي عميق',
    );
    await tester.pump();

    expect(saveCalls, 0);
    expect(
      find.byKey(const ValueKey('odontogram_unsaved_badge')),
      findsOneWidget,
    );

    // Step 3: Explicit Save -> persists once and clears dirty badge
    await tester.ensureVisible(find.byKey(const ValueKey('odontogram_save_btn')));
    await tester.tap(find.byKey(const ValueKey('odontogram_save_btn')));
    await tester.pumpAndSettle();

    expect(saveCalls, 1);
    expect(savedTooth, 36);
    expect(savedStatus, ToothStatus.carious);
    expect(savedSurfaces!['o'], 'carious');
    expect(savedNotes, 'تسوس إطباقي عميق');
    expect(find.byKey(const ValueKey('odontogram_saved_badge')), findsOneWidget);

    // Dentition switching still works cleanly
    await tester.ensureVisible(find.text('لبنية (20)'));
    await tester.tap(find.text('لبنية (20)'));
    await tester.pump();
    expect(find.byKey(const ValueKey('tooth_55')), findsOneWidget);
    expect(find.byKey(const ValueKey('tooth_36')), findsNothing);

    await tester.tap(find.text('مختلطة'));
    await tester.pump();
    expect(find.byKey(const ValueKey('tooth_55')), findsOneWidget);
    expect(find.byKey(const ValueKey('tooth_36')), findsOneWidget);
  });

  testWidgets(
      'Switching teeth with unsaved changes prompts confirmation and allows discarding without saving',
      (tester) async {
    int saveCalls = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: OdontogramWidget(
              records: const <ToothRecord>[],
              onToothUpdated: (tooth, status, surfaces, notes) async {
                saveCalls++;
              },
            ),
          ),
        ),
      ),
    );

    // Select tooth 36 and mark as implant in draft (unsaved)
    await tester.ensureVisible(find.byKey(const ValueKey('tooth_36')));
    await tester.tap(find.byKey(const ValueKey('tooth_36')));
    await tester.pump();
    await tester.ensureVisible(
      find.byKey(const ValueKey('status_choice_implant')),
    );
    await tester.tap(find.byKey(const ValueKey('status_choice_implant')));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('odontogram_unsaved_badge')),
      findsOneWidget,
    );
    expect(saveCalls, 0);

    // Try switching to tooth 16 -> confirmation dialog must appear
    await tester.ensureVisible(find.byKey(const ValueKey('tooth_16')));
    await tester.tap(find.byKey(const ValueKey('tooth_16')));
    await tester.pumpAndSettle();

    expect(find.text('تعديلات غير محفوظة على السن #36'), findsOneWidget);

    // Choose discard -> switches to #16 with 0 saves
    await tester.tap(find.text('تجاهل التعديلات'));
    await tester.pumpAndSettle();

    expect(saveCalls, 0);
    expect(find.text('FDI #16'), findsOneWidget);
  });

  testWidgets(
      'Odontogram renders all 9 statuses anatomically and shows recorded findings table',
      (tester) async {
    final seeded = <ToothRecord>[
      _fakeRecord(
        toothNumber: 16,
        status: ToothStatus.carious,
        surfacesJson:
            '{"m":"carious","o":"carious","d":"sound","b":"sound","l":"sound"}',
        notes: 'تسوس عميق',
      ),
      _fakeRecord(toothNumber: 14, status: ToothStatus.restored),
      _fakeRecord(toothNumber: 21, status: ToothStatus.crown),
      _fakeRecord(toothNumber: 26, status: ToothStatus.rootCanal),
      _fakeRecord(toothNumber: 36, status: ToothStatus.implant),
      _fakeRecord(toothNumber: 37, status: ToothStatus.bridge),
      _fakeRecord(toothNumber: 46, status: ToothStatus.extracted),
      _fakeRecord(toothNumber: 48, status: ToothStatus.missing),
    ];

    ToothStatus? savedStatus;
    int? savedTooth;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: OdontogramWidget(
              records: seeded,
              onToothUpdated: (tooth, status, surfaces, notes) async {
                savedTooth = tooth;
                savedStatus = status;
              },
            ),
          ),
        ),
      ),
    );

    expect(find.text('سجل الحالات التشخيصية للأسنان (8)'), findsOneWidget);
    expect(find.text('#16'), findsOneWidget);
    expect(find.text('تسوس عميق'), findsOneWidget);

    // Select tooth 11 -> pick implant in editor -> click Save
    await tester.ensureVisible(find.byKey(const ValueKey('tooth_11')));
    await tester.tap(find.byKey(const ValueKey('tooth_11')));
    await tester.pump();
    expect(savedTooth, isNull);

    await tester.ensureVisible(
      find.byKey(const ValueKey('status_choice_implant')),
    );
    await tester.tap(find.byKey(const ValueKey('status_choice_implant')));
    await tester.pump();

    await tester.ensureVisible(find.byKey(const ValueKey('odontogram_save_btn')));
    await tester.tap(find.byKey(const ValueKey('odontogram_save_btn')));
    await tester.pumpAndSettle();

    expect(savedTooth, 11);
    expect(savedStatus, ToothStatus.implant);
  });
}
