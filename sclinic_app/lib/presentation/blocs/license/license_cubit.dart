import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/security/lead_telemetry_service.dart';
import '../../../core/security/license_api_client.dart';
import '../../../core/security/license_manager.dart';
import '../../../core/security/license_models.dart';
import '../../../data/local/database.dart';

class LicenseState extends Equatable {
  const LicenseState({
    this.evaluation = const LicenseEvaluation(status: LicenseStatus.unlicensed),
    this.isBusy = false,
    this.errorMessage,
    this.successMessage,
    this.mobileQrUrl,
    this.manualRequestCode,
    this.portalBaseUrl = 'https://activation.suezat.com',
    this.savedTrialProfile,
  });

  final LicenseEvaluation evaluation;
  final bool isBusy;
  final String? errorMessage;
  final String? successMessage;
  final String? mobileQrUrl;
  final String? manualRequestCode;
  final String portalBaseUrl;
  final TrialLeadProfile? savedTrialProfile;

  bool get isOperational => evaluation.isOperational;
  bool get isReadOnlyExpired => evaluation.isReadOnlyExpired;
  bool get requiresActivationScreen => evaluation.requiresActivationScreen;

  LicenseState copyWith({
    LicenseEvaluation? evaluation,
    bool? isBusy,
    String? errorMessage,
    bool clearError = false,
    String? successMessage,
    bool clearSuccess = false,
    String? mobileQrUrl,
    String? manualRequestCode,
    String? portalBaseUrl,
    TrialLeadProfile? savedTrialProfile,
  }) {
    return LicenseState(
      evaluation: evaluation ?? this.evaluation,
      isBusy: isBusy ?? this.isBusy,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      successMessage:
          clearSuccess ? null : (successMessage ?? this.successMessage),
      mobileQrUrl: mobileQrUrl ?? this.mobileQrUrl,
      manualRequestCode: manualRequestCode ?? this.manualRequestCode,
      portalBaseUrl: portalBaseUrl ?? this.portalBaseUrl,
      savedTrialProfile: savedTrialProfile ?? this.savedTrialProfile,
    );
  }

  @override
  List<Object?> get props => [
        evaluation.status,
        evaluation.daysRemaining,
        evaluation.messageAr,
        isBusy,
        errorMessage,
        successMessage,
        mobileQrUrl,
        manualRequestCode,
        portalBaseUrl,
        savedTrialProfile?.organizationName,
      ];
}

class LicenseCubit extends Cubit<LicenseState> {
  LicenseCubit({
    required this._manager,
    this._db,
  }) : super(const LicenseState());

  final LicenseManager _manager;
  AppDatabase? _db;

  void attachDatabase(AppDatabase db) => _db = db;

  Future<void> initialize({LicenseEvaluation? preEvaluated}) async {
    final portalUrl = await _manager.getPortalBaseUrl();
    final qrUrl = await _manager.buildMobileQrActivationUrl(
      portalBaseUrl: portalUrl,
    );
    final reqCode = await _manager.buildManualRequestCode();
    final savedProfile = await _manager.readSavedTrialProfile();
    final eval = preEvaluated ??
        await _manager.evaluate(db: _db, syncDao: _db?.syncDao);
    emit(
      state.copyWith(
        evaluation: eval,
        portalBaseUrl: portalUrl,
        mobileQrUrl: qrUrl,
        manualRequestCode: reqCode,
        savedTrialProfile: savedProfile,
      ),
    );
  }

  Future<bool> startTrialWithProfile({
    required String organizationName,
    required String email,
    required String phone,
    required int expectedDevices,
  }) async {
    emit(state.copyWith(isBusy: true, clearError: true, clearSuccess: true));
    try {
      final eval = await _manager.startTrialWithProfile(
        organizationName: organizationName,
        email: email,
        phone: phone,
        expectedDevices: expectedDevices,
      );
      final savedProfile = await _manager.readSavedTrialProfile();
      emit(
        state.copyWith(
          isBusy: false,
          evaluation: eval,
          savedTrialProfile: savedProfile,
          successMessage: 'تم بدء الفترة التجريبية المجانية (14 يوماً)!',
        ),
      );
      return true;
    } catch (e) {
      emit(state.copyWith(isBusy: false, errorMessage: 'تعذر بدء التجربة: $e'));
      return false;
    }
  }

  Future<bool> activateOnline({
    required String serverBaseUrl,
    required String licenseKey,
  }) async {
    emit(state.copyWith(isBusy: true, clearError: true, clearSuccess: true));
    try {
      final eval = await _manager.activateOnline(
        serverBaseUrl: serverBaseUrl,
        licenseKey: licenseKey,
        db: _db,
        syncDao: _db?.syncDao,
      );
      emit(
        state.copyWith(
          isBusy: false,
          evaluation: eval,
          portalBaseUrl: serverBaseUrl,
          successMessage: 'تم تفعيل البرنامج بنجاح!',
        ),
      );
      return true;
    } on LicenseApiException catch (e) {
      emit(state.copyWith(isBusy: false, errorMessage: e.message));
      return false;
    } catch (e) {
      emit(state.copyWith(isBusy: false, errorMessage: 'تعذر التفعيل: $e'));
      return false;
    }
  }

  Future<bool> activateFromCodeOrFileContent(String rawInput) async {
    emit(state.copyWith(isBusy: true, clearError: true, clearSuccess: true));
    try {
      final eval = await _manager.activateFromTokenOrCode(
        input: rawInput,
        db: _db,
        syncDao: _db?.syncDao,
      );
      emit(
        state.copyWith(
          isBusy: false,
          evaluation: eval,
          successMessage: 'تم التحقق من الشهادة وتفعيل النظام بنجاح!',
        ),
      );
      return true;
    } on FormatException catch (e) {
      emit(state.copyWith(isBusy: false, errorMessage: e.message));
      return false;
    } catch (e) {
      emit(state.copyWith(isBusy: false, errorMessage: 'تعذر التفعيل: $e'));
      return false;
    }
  }

  Future<void> refreshEvaluation() async {
    final eval = await _manager.evaluate(db: _db, syncDao: _db?.syncDao);
    emit(state.copyWith(evaluation: eval));
  }
}
