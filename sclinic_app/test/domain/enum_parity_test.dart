import 'package:flutter_test/flutter_test.dart';
import 'package:sclinic_app/domain/enums/sclinic_enums.dart';

/// Guards byte-for-byte parity between SClinic Dart enums and SBS
/// `App\Domain\Medical\Enums\*` (`ADR-SCL-02`).
void main() {
  test('SBS Medical enum string parity is exact', () {
    expect(
      AppointmentStatus.values.map((e) => e.dbValue).toList(),
      [
        'scheduled',
        'confirmed',
        'checked_in',
        'in_progress',
        'completed',
        'cancelled',
        'no_show',
      ],
    );
    expect(
      VisitStatus.values.map((e) => e.dbValue).toList(),
      ['waiting', 'in_treatment', 'finished', 'no_show', 'cancelled'],
    );
    expect(
      VisitType.values.map((e) => e.dbValue).toList(),
      ['first_visit', 'follow_up', 'emergency', 'review'],
    );
    expect(
      ToothStatus.values.map((e) => e.dbValue).toList(),
      [
        'sound',
        'carious',
        'restored',
        'missing',
        'extracted',
        'implant',
        'crown',
        'bridge',
        'root_canal',
      ],
    );
    expect(
      TreatmentPlanStatus.values.map((e) => e.dbValue).toList(),
      ['draft', 'active', 'completed', 'cancelled'],
    );
    expect(
      TreatmentLineStatus.values.map((e) => e.dbValue).toList(),
      ['planned', 'in_progress', 'completed', 'cancelled'],
    );
    expect(
      PatientSource.values.map((e) => e.dbValue).toList(),
      ['walk_in', 'phone', 'online', 'transfer', 'referral'],
    );
    expect(
      DentalSpecialty.values.map((e) => e.dbValue).toList(),
      [
        'general_dentistry',
        'oral_surgery',
        'orthodontics',
        'endodontics',
        'periodontics',
        'prosthodontics',
        'pediatric_dentistry',
        'cosmetic_dentistry',
        'dental_radiology',
        'dental_implantology',
      ],
    );
    expect(
      Gender.values.map((e) => e.dbValue).toList(),
      ['male', 'female', 'other', 'prefer_not_to_say'],
    );
    expect(
      BloodType.values.map((e) => e.dbValue).toList(),
      ['none', 'A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'],
    );
    expect(
      FundingType.values.map((e) => e.dbValue).toList(),
      ['cash', 'insurance', 'corporate'],
    );
    expect(
      SmokerStatus.values.map((e) => e.dbValue).toList(),
      ['never', 'former', 'current'],
    );
    expect(
      DiabetesStatus.values.map((e) => e.dbValue).toList(),
      ['none', 'type_1', 'type_2', 'gestational', 'prediabetes'],
    );
    expect(
      AsaStatus.values.map((e) => e.dbValue).toList(),
      ['I', 'II', 'III', 'IV', 'V', 'VI'],
    );
    expect(
      Laterality.values.map((e) => e.dbValue).toList(),
      ['NA', 'OD', 'OS', 'OU', 'LEFT', 'RIGHT', 'BILATERAL'],
    );
  });
}
