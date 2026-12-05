import 'package:drift/drift.dart';

import 'booking_tables.dart';
import 'clinic_setup_tables.dart';
import 'clinical_tables.dart';

/// Domain D — Treasury, Multi-Cashier Shifts, Doctor Settlements & Consumables (6 Tables).

@DataClassName('Cashbox')
class Cashboxes extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  TextColumn get code => text().unique()();
  TextColumn get name => text()();
  IntColumn get assignedUserId => integer().nullable().references(Users, #id)();
  IntColumn get currentBalanceMinor =>
      integer().withDefault(const Constant(0))();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

class Shifts extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  IntColumn get cashboxId => integer().references(Cashboxes, #id)();
  IntColumn get userId => integer().references(Users, #id)();
  DateTimeColumn get openedAt => dateTime()();
  DateTimeColumn get closedAt => dateTime().nullable()();
  IntColumn get openingCashMinor => integer()();
  IntColumn get expectedCashMinor => integer().withDefault(const Constant(0))();
  IntColumn get countedCashMinor => integer().nullable()();
  IntColumn get discrepancyMinor => integer().nullable()();
  IntColumn get totalCashInMinor => integer().withDefault(const Constant(0))();
  IntColumn get totalCardInMinor => integer().withDefault(const Constant(0))();
  IntColumn get totalWalletInMinor =>
      integer().withDefault(const Constant(0))();
  IntColumn get totalExpensesOutMinor =>
      integer().withDefault(const Constant(0))();
  IntColumn get totalDoctorPayoutsOutMinor =>
      integer().withDefault(const Constant(0))();
  TextColumn get status => text().withDefault(const Constant('open'))();
  TextColumn get closingNotes => text().nullable()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

@TableIndex(name: 'idx_ctx_shift', columns: {#shiftId})
@TableIndex(name: 'idx_ctx_provider', columns: {#providerId})
@TableIndex(name: 'idx_ctx_patient', columns: {#patientId})
class ClinicTransactions extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  TextColumn get receiptNumber => text().unique()();
  IntColumn get shiftId => integer().references(Shifts, #id)();
  IntColumn get cashboxId => integer().references(Cashboxes, #id)();
  IntColumn get userId => integer().references(Users, #id)();
  TextColumn get direction => text()(); // in | out
  TextColumn get category => text()();
  TextColumn get paymentMethod => text()(); // cash | card | mobile_wallet
  IntColumn get grossAmountMinor => integer()();
  IntColumn get discountMinor => integer().withDefault(const Constant(0))();
  TextColumn get discountBearer =>
      text().withDefault(const Constant('pro_rata'))();
  IntColumn get labFeeMinor => integer().withDefault(const Constant(0))();
  IntColumn get netAmountMinor => integer()();
  IntColumn get clinicShareMinor => integer().withDefault(const Constant(0))();
  IntColumn get doctorShareMinor => integer().withDefault(const Constant(0))();
  IntColumn get providerId =>
      integer().nullable().references(Providers, #id)();
  IntColumn get patientId => integer().nullable().references(Patients, #id)();
  IntColumn get planId =>
      integer().nullable().references(TreatmentPlans, #id)();
  IntColumn get visitId => integer().nullable().references(Visits, #id)();
  IntColumn get remoteExpenseAccountId => integer().nullable()();
  TextColumn get referenceNumber => text().nullable()();
  TextColumn get voidedByClientUuid => text().nullable()();
  BoolColumn get isVoided => boolean().withDefault(const Constant(false))();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

@TableIndex(name: 'idx_dsettle_provider', columns: {#providerId})
class DoctorSettlements extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  TextColumn get settlementNumber => text().unique()();
  IntColumn get providerId => integer().references(Providers, #id)();
  IntColumn get shiftId => integer().references(Shifts, #id)();
  IntColumn get userId => integer().references(Users, #id)();
  IntColumn get transactionId =>
      integer().references(ClinicTransactions, #id)();
  DateTimeColumn get periodFrom => dateTime()();
  DateTimeColumn get periodTo => dateTime()();
  IntColumn get grossCollectedMinor => integer()();
  IntColumn get discountsMinor => integer()();
  IntColumn get clinicCommissionMinor => integer()();
  IntColumn get labFeeDeductionMinor =>
      integer().withDefault(const Constant(0))();
  IntColumn get netPayableMinor => integer()();
  IntColumn get paidNowMinor => integer()();
  IntColumn get carryoverBalanceMinor => integer()();
  TextColumn get paymentMethod => text()();
  TextColumn get notes => text().nullable()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

class ConsumableItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  IntColumn get remoteProductId => integer().nullable()();
  TextColumn get sku => text().nullable()();
  TextColumn get barcode => text().unique()();
  TextColumn get nameAr => text()();
  TextColumn get unitName => text().withDefault(const Constant('قطعة'))();
  IntColumn get costPriceMinor => integer().withDefault(const Constant(0))();
  IntColumn get salePriceMinor => integer().withDefault(const Constant(0))();
  IntColumn get stockOnHand => integer().withDefault(const Constant(0))();
  IntColumn get minReorderLevel => integer().withDefault(const Constant(5))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

@TableIndex(name: 'idx_cissue_visit', columns: {#visitId})
class ConsumableIssues extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  IntColumn get remoteId => integer().nullable()();
  IntColumn get itemId => integer().references(ConsumableItems, #id)();
  IntColumn get visitId => integer().nullable().references(Visits, #id)();
  IntColumn get providerId =>
      integer().nullable().references(Providers, #id)();
  IntColumn get quantity => integer()();
  IntColumn get unitCostMinor => integer().withDefault(const Constant(0))();
  IntColumn get issuedByUserId => integer().references(Users, #id)();
  DateTimeColumn get issuedAt => dateTime().withDefault(currentDateAndTime)();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}
