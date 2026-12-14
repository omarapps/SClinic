/// Core domain enums for SClinic.
///
/// Clinical and booking enum `.dbValue` strings are byte-identical to
/// `SBusinessSuite/backend/app/Domain/Medical/Enums/*.php` (`ADR-SCL-02`).
library;

enum AppointmentStatus {
  scheduled('scheduled'),
  confirmed('confirmed'),
  checkedIn('checked_in'),
  inProgress('in_progress'),
  completed('completed'),
  cancelled('cancelled'),
  noShow('no_show');

  const AppointmentStatus(this.dbValue);
  final String dbValue;

  bool get isActiveSlot =>
      this == scheduled ||
      this == confirmed ||
      this == checkedIn ||
      this == inProgress;

  static AppointmentStatus fromDbValue(String value) {
    return AppointmentStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => throw ArgumentError('Unknown AppointmentStatus: $value'),
    );
  }
}

enum VisitStatus {
  waiting('waiting'),
  inTreatment('in_treatment'),
  finished('finished'),
  noShow('no_show'),
  cancelled('cancelled');

  const VisitStatus(this.dbValue);
  final String dbValue;

  static VisitStatus fromDbValue(String value) {
    return VisitStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => throw ArgumentError('Unknown VisitStatus: $value'),
    );
  }
}

enum VisitType {
  firstVisit('first_visit'),
  followUp('follow_up'),
  emergency('emergency'),
  review('review');

  const VisitType(this.dbValue);
  final String dbValue;

  static VisitType fromDbValue(String value) {
    return VisitType.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => throw ArgumentError('Unknown VisitType: $value'),
    );
  }
}

enum ToothStatus {
  sound('sound'),
  carious('carious'),
  restored('restored'),
  missing('missing'),
  extracted('extracted'),
  implant('implant'),
  crown('crown'),
  bridge('bridge'),
  rootCanal('root_canal');

  const ToothStatus(this.dbValue);
  final String dbValue;

  static ToothStatus fromDbValue(String value) {
    return ToothStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => throw ArgumentError('Unknown ToothStatus: $value'),
    );
  }
}

enum TreatmentPlanStatus {
  draft('draft'),
  active('active'),
  completed('completed'),
  cancelled('cancelled');

  const TreatmentPlanStatus(this.dbValue);
  final String dbValue;

  static TreatmentPlanStatus fromDbValue(String value) {
    return TreatmentPlanStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => throw ArgumentError('Unknown TreatmentPlanStatus: $value'),
    );
  }
}

enum TreatmentLineStatus {
  planned('planned'),
  inProgress('in_progress'),
  completed('completed'),
  cancelled('cancelled');

  const TreatmentLineStatus(this.dbValue);
  final String dbValue;

  static TreatmentLineStatus fromDbValue(String value) {
    return TreatmentLineStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => throw ArgumentError('Unknown TreatmentLineStatus: $value'),
    );
  }
}

enum PatientSource {
  walkIn('walk_in'),
  phone('phone'),
  online('online'),
  transfer('transfer'),
  referral('referral');

  const PatientSource(this.dbValue);
  final String dbValue;

  static PatientSource fromDbValue(String value) {
    return PatientSource.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => throw ArgumentError('Unknown PatientSource: $value'),
    );
  }
}

/// Dental subset of SBS `ProviderSpecialtyEnum`.
enum DentalSpecialty {
  generalDentistry('general_dentistry'),
  oralSurgery('oral_surgery'),
  orthodontics('orthodontics'),
  endodontics('endodontics'),
  periodontics('periodontics'),
  prosthodontics('prosthodontics'),
  pediatricDentistry('pediatric_dentistry'),
  cosmeticDentistry('cosmetic_dentistry'),
  dentalRadiology('dental_radiology'),
  dentalImplantology('dental_implantology');

  const DentalSpecialty(this.dbValue);
  final String dbValue;

  static DentalSpecialty fromDbValue(String value) {
    return DentalSpecialty.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => throw ArgumentError('Unknown DentalSpecialty: $value'),
    );
  }
}

enum Gender {
  male('male'),
  female('female'),
  other('other'),
  preferNotToSay('prefer_not_to_say');

  const Gender(this.dbValue);
  final String dbValue;

  static Gender fromDbValue(String value) {
    return Gender.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => throw ArgumentError('Unknown Gender: $value'),
    );
  }
}

enum BloodType {
  none('none'),
  aPositive('A+'),
  aNegative('A-'),
  bPositive('B+'),
  bNegative('B-'),
  abPositive('AB+'),
  abNegative('AB-'),
  oPositive('O+'),
  oNegative('O-');

  const BloodType(this.dbValue);
  final String dbValue;

  static BloodType fromDbValue(String value) {
    return BloodType.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => throw ArgumentError('Unknown BloodType: $value'),
    );
  }
}

enum FundingType {
  cash('cash'),
  insurance('insurance'),
  corporate('corporate');

  const FundingType(this.dbValue);
  final String dbValue;

  static FundingType fromDbValue(String value) {
    return FundingType.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => throw ArgumentError('Unknown FundingType: $value'),
    );
  }
}

enum SmokerStatus {
  never('never'),
  former('former'),
  current('current');

  const SmokerStatus(this.dbValue);
  final String dbValue;

  static SmokerStatus fromDbValue(String value) {
    return SmokerStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => throw ArgumentError('Unknown SmokerStatus: $value'),
    );
  }
}

enum DiabetesStatus {
  none('none'),
  type1('type_1'),
  type2('type_2'),
  gestational('gestational'),
  prediabetes('prediabetes');

  const DiabetesStatus(this.dbValue);
  final String dbValue;

  static DiabetesStatus fromDbValue(String value) {
    return DiabetesStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => throw ArgumentError('Unknown DiabetesStatus: $value'),
    );
  }
}

enum AsaStatus {
  i('I'),
  ii('II'),
  iii('III'),
  iv('IV'),
  v('V'),
  vi('VI');

  const AsaStatus(this.dbValue);
  final String dbValue;

  static AsaStatus fromDbValue(String value) {
    return AsaStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => throw ArgumentError('Unknown AsaStatus: $value'),
    );
  }
}

enum Laterality {
  na('NA'),
  od('OD'),
  os('OS'),
  ou('OU'),
  left('LEFT'),
  right('RIGHT'),
  bilateral('BILATERAL');

  const Laterality(this.dbValue);
  final String dbValue;

  static Laterality fromDbValue(String value) {
    return Laterality.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => throw ArgumentError('Unknown Laterality: $value'),
    );
  }
}

enum DosageForm {
  tablet('tablet'),
  capsule('capsule'),
  syrup('syrup'),
  injection('injection'),
  drops('drops'),
  ointment('ointment'),
  gel('gel'),
  mouthwash('mouthwash'),
  spray('spray'),
  other('other');

  const DosageForm(this.dbValue);
  final String dbValue;

  static DosageForm fromDbValue(String value) {
    return DosageForm.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => DosageForm.other,
    );
  }
}

enum ContactType {
  emergency('emergency'),
  guardian('guardian'),
  spouse('spouse'),
  parent('parent'),
  other('other');

  const ContactType(this.dbValue);
  final String dbValue;

  static ContactType fromDbValue(String value) {
    return ContactType.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => ContactType.other,
    );
  }
}

enum TransactionCategory {
  patientPayment('patient_payment'),
  planDeposit('plan_deposit'),
  debtCollection('debt_collection'),
  refund('refund'),
  doctorPayout('doctor_payout'),
  clinicExpense('clinic_expense'),
  labFee('lab_fee'),
  consumableSale('consumable_sale'),
  voidReversal('void_reversal');

  const TransactionCategory(this.dbValue);
  final String dbValue;

  static TransactionCategory fromDbValue(String value) {
    return TransactionCategory.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => throw ArgumentError('Unknown TransactionCategory: $value'),
    );
  }
}

enum PaymentMethod {
  cash('cash'),
  card('card'),
  mobileWallet('mobile_wallet');

  const PaymentMethod(this.dbValue);
  final String dbValue;

  static PaymentMethod fromDbValue(String value) {
    return PaymentMethod.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => throw ArgumentError('Unknown PaymentMethod: $value'),
    );
  }
}

enum CommissionType {
  percentage('percentage'),
  fixedPerProcedure('fixed_per_procedure'),
  percentageAfterLabFee('percentage_after_lab_fee');

  const CommissionType(this.dbValue);
  final String dbValue;

  static CommissionType fromDbValue(String value) {
    return CommissionType.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => throw ArgumentError('Unknown CommissionType: $value'),
    );
  }
}

enum DiscountBearer {
  proRata('pro_rata'),
  clinicOnly('clinic_only'),
  doctorOnly('doctor_only');

  const DiscountBearer(this.dbValue);
  final String dbValue;

  static DiscountBearer fromDbValue(String value) {
    return DiscountBearer.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => throw ArgumentError('Unknown DiscountBearer: $value'),
    );
  }
}

enum TransactionDirection {
  inflow('in'),
  outflow('out');

  const TransactionDirection(this.dbValue);
  final String dbValue;

  static TransactionDirection fromDbValue(String value) {
    return TransactionDirection.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => throw ArgumentError('Unknown TransactionDirection: $value'),
    );
  }
}

enum ShiftStatus {
  open('open'),
  closed('closed'),
  synced('synced');

  const ShiftStatus(this.dbValue);
  final String dbValue;

  static ShiftStatus fromDbValue(String value) {
    return ShiftStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => throw ArgumentError('Unknown ShiftStatus: $value'),
    );
  }
}

enum UserRole {
  owner('owner'),
  receptionist('receptionist'),
  doctor('doctor'),
  assistant('assistant'),
  cashier('cashier'),
  accountant('accountant');

  const UserRole(this.dbValue);
  final String dbValue;

  static UserRole fromDbValue(String value) {
    return UserRole.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => throw ArgumentError('Unknown UserRole: $value'),
    );
  }
}

enum ReminderStatus {
  pending('pending'),
  queued('queued'),
  dispatched('dispatched'),
  sent('sent'),
  failed('failed'),
  cancelled('cancelled');

  const ReminderStatus(this.dbValue);
  final String dbValue;

  static ReminderStatus fromDbValue(String value) {
    return ReminderStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => ReminderStatus.pending,
    );
  }
}

enum RecallStatus {
  pending('pending'),
  reminded('reminded'),
  booked('booked'),
  completed('completed'),
  dismissed('dismissed');

  const RecallStatus(this.dbValue);
  final String dbValue;

  static RecallStatus fromDbValue(String value) {
    return RecallStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => RecallStatus.pending,
    );
  }
}

enum AppointmentPriority {
  normal('normal'),
  urgent('urgent');

  const AppointmentPriority(this.dbValue);
  final String dbValue;

  static AppointmentPriority fromDbValue(String value) {
    return AppointmentPriority.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => AppointmentPriority.normal,
    );
  }
}

/// Hospital facility scale profile matching SBS `FacilityProfileEnum`.
enum FacilityProfile {
  singleClinic('single_clinic'),
  polyclinic('polyclinic'),
  hospital('hospital');

  const FacilityProfile(this.dbValue);
  final String dbValue;

  String get labelAr => switch (this) {
        FacilityProfile.singleClinic => 'عيادة فردية',
        FacilityProfile.polyclinic => 'مجمع عيادات تخصصية',
        FacilityProfile.hospital => 'مستشفى متكامل',
      };

  List<MedicalSubModule> get defaultSubModules => switch (this) {
        FacilityProfile.singleClinic => const [],
        FacilityProfile.polyclinic => const [
            MedicalSubModule.lab,
            MedicalSubModule.radiology,
            MedicalSubModule.pharmacy,
          ],
        FacilityProfile.hospital => MedicalSubModule.values,
      };

  static FacilityProfile fromDbValue(String value) {
    return FacilityProfile.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => FacilityProfile.singleClinic,
    );
  }
}

/// Hospital clinical support sub-modules matching SBS `MedicalSubModuleEnum`.
enum MedicalSubModule {
  lab('lab'),
  radiology('radiology'),
  pharmacy('pharmacy'),
  orSurgery('or_surgery'),
  inpatient('inpatient'),
  emergency('emergency');

  const MedicalSubModule(this.dbValue);
  final String dbValue;

  static MedicalSubModule fromDbValue(String value) {
    return MedicalSubModule.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => throw ArgumentError('Unknown MedicalSubModule: $value'),
    );
  }
}

/// Canonical clinical specialty root keys across Hospital HIS.
enum ProviderSpecialty {
  dental('dental'),
  ophthalmology('ophthalmology'),
  general('general'),
  internalMedicine('internal_medicine'),
  cardiology('cardiology'),
  pediatrics('pediatrics'),
  obgyn('obgyn'),
  orthopedics('orthopedics'),
  generalSurgery('general_surgery'),
  ent('ent'),
  dermatology('dermatology'),
  neurology('neurology'),
  urology('urology');

  const ProviderSpecialty(this.dbValue);
  final String dbValue;

  static ProviderSpecialty fromDbValue(String value) {
    return ProviderSpecialty.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => ProviderSpecialty.general,
    );
  }
}
