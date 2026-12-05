class DentalConsentTemplate {
  const DentalConsentTemplate({
    required this.key,
    required this.titleAr,
    required this.titleEn,
    required this.bodyAr,
  });

  final String key;
  final String titleAr;
  final String titleEn;
  final String bodyAr;
}

class DentalDrugPreset {
  const DentalDrugPreset({
    required this.name,
    required this.dosageForm,
    required this.strength,
    required this.defaultFrequency,
    required this.defaultDurationDays,
    required this.instructions,
  });

  final String name;
  final String dosageForm;
  final String strength;
  final String defaultFrequency;
  final String defaultDurationDays;
  final String instructions;
}

abstract final class DentalConsentCatalog {
  static const List<DentalConsentTemplate> templates = [
    DentalConsentTemplate(
      key: 'general_dental',
      titleAr: 'إقرار موافقة مستنيرة عام لعلاج الأسنان',
      titleEn: 'General Dental Treatment Informed Consent',
      bodyAr:
          'أقر أنا الموقع أدناه بموافقتي المستنيرة على إجراء الفحوصات السنية والأشعة التشخيصية وإجراءات علاج الأسنان الموضحة لي من الطبيب المعالج، بعد أن تم شرح الفوائد والمخاطر المحتملة والبدائل العلاجية.',
    ),
    DentalConsentTemplate(
      key: 'extraction_surgery',
      titleAr: 'إقرار موافقة مستنيرة — الخلع وجراحة الفم والأسنان',
      titleEn: 'Oral Surgery & Tooth Extraction Informed Consent',
      bodyAr:
          'أقر بأنني قد فُحصت وشُرحت لي خطوات الخلع الجراحي/البسيط والمضاعفات المحتملة مثل التورم المؤقت أو النزيف أو التهاب السنخ الجاف أو تأثر العصب القريب، وأوافق على التخدير الموضعي والإجراء الجراحي.',
    ),
    DentalConsentTemplate(
      key: 'root_canal',
      titleAr: 'إقرار موافقة مستنيرة — علاج الجذور والأعصاب (Endodontics)',
      titleEn: 'Root Canal Therapy Informed Consent',
      bodyAr:
          'أقر بأن الطبيب شرح لي خطة علاج الجذور واحتمالية الحاجة لأكثر من جلسة أو تركيب تاج لاحقاً لحماية الضرس من الكسر، والمخاطر النادرة مثل تكلس القنوات أو كسر الأدوات الدقيقة.',
    ),
    DentalConsentTemplate(
      key: 'dental_implant',
      titleAr: 'إقرار موافقة مستنيرة — زراعة الأسنان (Dental Implant)',
      titleEn: 'Dental Implant Placement Informed Consent',
      bodyAr:
          'أقر بموافقتي على إجراء غرسة الأسنان الجراحية وفهمي لفترة الالتئام العظمي المطلوبة قبل التركيب النهائي وأهمية الالتزام بتعليمات النظافة الفموية والمتابعة الدورية.',
    ),
    DentalConsentTemplate(
      key: 'orthodontics',
      titleAr: 'إقرار موافقة مستنيرة — تقويم الأسنان',
      titleEn: 'Orthodontic Treatment Informed Consent',
      bodyAr:
          'أقر بفهمي لمدة خطة تقويم الأسنان وأهمية الالتزام بالجلسات الشهرية والمحافظة على الأجهزة التقويمية ونظافة الفم وارتداء المثبت بعد انتهاء العلاج.',
    ),
  ];

  static const List<DentalDrugPreset> commonDentalDrugs = [
    DentalDrugPreset(
      name: 'Augmentin (Amoxicillin + Clavulanate)',
      dosageForm: 'tablet',
      strength: '1g',
      defaultFrequency: 'قرص كل 12 ساعة',
      defaultDurationDays: '7 أيام',
      instructions: 'بعد الأكل',
    ),
    DentalDrugPreset(
      name: 'Flagyl (Metronidazole)',
      dosageForm: 'tablet',
      strength: '500mg',
      defaultFrequency: 'قرص كل 8 ساعات',
      defaultDurationDays: '5 أيام',
      instructions: 'بعد الأكل',
    ),
    DentalDrugPreset(
      name: 'Clindamycin (Dalacin C)',
      dosageForm: 'capsule',
      strength: '300mg',
      defaultFrequency: 'كبسولة كل 8 ساعات',
      defaultDurationDays: '5 أيام',
      instructions: 'عند الحساسية للبنسلين',
    ),
    DentalDrugPreset(
      name: 'Cataflam (Diclofenac Potassium)',
      dosageForm: 'tablet',
      strength: '50mg',
      defaultFrequency: 'قرص عند اللزوم أو كل 8 ساعات',
      defaultDurationDays: '5 أيام',
      instructions: 'بعد الأكل — مسكن ومضاد للالتهاب',
    ),
    DentalDrugPreset(
      name: 'Brufen (Ibuprofen)',
      dosageForm: 'tablet',
      strength: '400mg',
      defaultFrequency: 'قرص كل 8 ساعات',
      defaultDurationDays: '5 أيام',
      instructions: 'بعد الأكل',
    ),
    DentalDrugPreset(
      name: 'Panadol Extra / Paracetamol',
      dosageForm: 'tablet',
      strength: '500mg',
      defaultFrequency: 'قرصان كل 6-8 ساعات عند الألم',
      defaultDurationDays: '5 أيام',
      instructions: 'آمن لمرضى المعدة والحمل بعد استشارة الطبيب',
    ),
    DentalDrugPreset(
      name: 'Hexitol / Chlorhexidine 0.12% Mouthwash',
      dosageForm: 'mouthwash',
      strength: '0.12%',
      defaultFrequency: 'مضمضة مرتين يومياً',
      defaultDurationDays: '7 أيام',
      instructions: 'بدون بلع بعد تفريش الأسنان بـ 30 دقيقة',
    ),
    DentalDrugPreset(
      name: 'Alphintern',
      dosageForm: 'tablet',
      strength: '300mg',
      defaultFrequency: 'قرص قبل الأكل بساعة 3 مرات يومياً',
      defaultDurationDays: '5 أيام',
      instructions: 'مضاد للتورم والالتهاب',
    ),
  ];
}
