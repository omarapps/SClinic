// ignore_for_file: prefer_initializing_formals
import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/updates/app_update_models.dart';
import '../../../core/updates/app_update_service.dart';

enum AppUpdatePhase {
  idle,
  checking,
  downloading,
  stagedForNextOpen,
  upToDate,
  justUpdated,
  error,
}

class AppUpdateState extends Equatable {
  const AppUpdateState({
    this.phase = AppUpdatePhase.idle,
    this.currentVersion = const AppVersionInfo(version: '1.0.0', build: 1),
    this.availableManifest,
    this.stagedUpdate,
    this.downloadProgress = 0,
    this.justUpdatedVersion,
    this.justUpdatedNotesAr,
    this.lastCheckedAtUtc,
    this.errorMessage,
    this.bannerDismissed = false,
  });

  final AppUpdatePhase phase;
  final AppVersionInfo currentVersion;
  final AppReleaseManifest? availableManifest;
  final StagedUpdateRecord? stagedUpdate;
  final double downloadProgress;
  final String? justUpdatedVersion;
  final String? justUpdatedNotesAr;
  final DateTime? lastCheckedAtUtc;
  final String? errorMessage;
  final bool bannerDismissed;

  bool get isBusy =>
      phase == AppUpdatePhase.checking || phase == AppUpdatePhase.downloading;

  bool get hasStagedUpdate =>
      phase == AppUpdatePhase.stagedForNextOpen && stagedUpdate != null;

  bool get showStagedBanner => hasStagedUpdate && !bannerDismissed;

  bool get showJustUpdatedBanner =>
      phase == AppUpdatePhase.justUpdated &&
      justUpdatedVersion != null &&
      !bannerDismissed;

  AppUpdateState copyWith({
    AppUpdatePhase? phase,
    AppVersionInfo? currentVersion,
    AppReleaseManifest? availableManifest,
    StagedUpdateRecord? stagedUpdate,
    bool clearStagedUpdate = false,
    double? downloadProgress,
    String? justUpdatedVersion,
    String? justUpdatedNotesAr,
    bool clearJustUpdated = false,
    DateTime? lastCheckedAtUtc,
    String? errorMessage,
    bool clearError = false,
    bool? bannerDismissed,
  }) {
    return AppUpdateState(
      phase: phase ?? this.phase,
      currentVersion: currentVersion ?? this.currentVersion,
      availableManifest: availableManifest ?? this.availableManifest,
      stagedUpdate:
          clearStagedUpdate ? null : (stagedUpdate ?? this.stagedUpdate),
      downloadProgress: downloadProgress ?? this.downloadProgress,
      justUpdatedVersion: clearJustUpdated
          ? null
          : (justUpdatedVersion ?? this.justUpdatedVersion),
      justUpdatedNotesAr: clearJustUpdated
          ? null
          : (justUpdatedNotesAr ?? this.justUpdatedNotesAr),
      lastCheckedAtUtc: lastCheckedAtUtc ?? this.lastCheckedAtUtc,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      bannerDismissed: bannerDismissed ?? this.bannerDismissed,
    );
  }

  @override
  List<Object?> get props => [
        phase,
        currentVersion,
        availableManifest,
        stagedUpdate,
        downloadProgress,
        justUpdatedVersion,
        justUpdatedNotesAr,
        lastCheckedAtUtc,
        errorMessage,
        bannerDismissed,
      ];
}

/// Manages silent background update checking & staging while SClinic is
/// running. Updates are **never** installed mid-session; they are prepared and
/// verified in the background so the next reopen applies them cleanly.
class AppUpdateCubit extends Cubit<AppUpdateState> {
  AppUpdateCubit({
    required AppUpdateService service,
    StagedUpdateApplyResult? startupApplyResult,
    Duration initialDelay = const Duration(seconds: 15),
    Duration pollInterval = const Duration(hours: 6),
  })  : _service = service,
        _initialDelay = initialDelay,
        _pollInterval = pollInterval,
        super(_initialStateFromStartup(startupApplyResult));

  final AppUpdateService _service;
  final Duration _initialDelay;
  final Duration _pollInterval;

  Timer? _initialTimer;
  Timer? _periodicTimer;
  bool _watcherStarted = false;
  bool _inFlight = false;

  static AppUpdateState _initialStateFromStartup(
    StagedUpdateApplyResult? startupResult,
  ) {
    if (startupResult != null &&
        startupResult.status ==
            StagedUpdateApplyStatus.alreadyUpToDateCleanedUp &&
        startupResult.updatedToVersion != null) {
      return AppUpdateState(
        phase: AppUpdatePhase.justUpdated,
        justUpdatedVersion: startupResult.updatedToVersion,
        justUpdatedNotesAr: startupResult.releaseNotesAr,
      );
    }
    return const AppUpdateState();
  }

  /// Loads current version & any already-staged update, then starts the
  /// low-impact background polling loop.
  Future<void> initialize({bool startWatcher = true}) async {
    final current = await _service.getCurrentVersion();
    final staged = await _service.readStagedUpdate();

    if (isClosed) return;

    if (staged != null && staged.versionInfo.isNewerThan(current)) {
      emit(
        state.copyWith(
          currentVersion: current,
          phase: AppUpdatePhase.stagedForNextOpen,
          stagedUpdate: staged,
          downloadProgress: 1.0,
          clearError: true,
        ),
      );
    } else {
      emit(state.copyWith(currentVersion: current));
    }

    if (startWatcher && !_watcherStarted) {
      _watcherStarted = true;
      _initialTimer = Timer(_initialDelay, () {
        unawaited(checkAndStage(silent: true));
      });
      _periodicTimer = Timer.periodic(_pollInterval, (_) {
        unawaited(checkAndStage(silent: true));
      });
    }
  }

  /// Checks `latest.json`, downloads in background, verifies SHA-256, and
  /// stages `pending_update.json` for application on the next reopen.
  Future<void> checkAndStage({bool silent = false}) async {
    if (_inFlight || isClosed) return;
    _inFlight = true;

    if (!silent) {
      emit(
        state.copyWith(
          phase: AppUpdatePhase.checking,
          downloadProgress: 0,
          clearError: true,
          clearJustUpdated: true,
          bannerDismissed: false,
        ),
      );
    }

    try {
      final result = await _service.checkAndStageInBackground(
        onDownloadProgress: (progress) {
          if (isClosed) return;
          if (!silent || progress > 0) {
            emit(
              state.copyWith(
                phase: AppUpdatePhase.downloading,
                downloadProgress: progress,
                clearError: true,
              ),
            );
          }
        },
      );

      if (isClosed) return;

      final now = DateTime.now().toUtc();
      if (result.hasUpdate && result.stagedUpdate != null) {
        emit(
          state.copyWith(
            phase: AppUpdatePhase.stagedForNextOpen,
            currentVersion: result.currentVersion,
            availableManifest: result.manifest,
            stagedUpdate: result.stagedUpdate,
            downloadProgress: 1.0,
            lastCheckedAtUtc: now,
            clearError: true,
            clearJustUpdated: true,
            bannerDismissed: false,
          ),
        );
      } else {
        emit(
          state.copyWith(
            phase: state.phase == AppUpdatePhase.justUpdated && silent
                ? AppUpdatePhase.justUpdated
                : AppUpdatePhase.upToDate,
            currentVersion: result.currentVersion,
            availableManifest: result.manifest,
            clearStagedUpdate: true,
            downloadProgress: 0,
            lastCheckedAtUtc: now,
            clearError: true,
          ),
        );
      }
    } on AppUpdateException catch (e) {
      if (isClosed) return;
      if (!silent) {
        emit(
          state.copyWith(
            phase: AppUpdatePhase.error,
            errorMessage: e.message,
            lastCheckedAtUtc: DateTime.now().toUtc(),
          ),
        );
      }
    } catch (e) {
      if (isClosed) return;
      if (!silent) {
        emit(
          state.copyWith(
            phase: AppUpdatePhase.error,
            errorMessage: 'تعذر التحقق من التحديثات: $e',
            lastCheckedAtUtc: DateTime.now().toUtc(),
          ),
        );
      }
    } finally {
      _inFlight = false;
    }
  }

  void dismissBanner() {
    if (isClosed) return;
    emit(state.copyWith(bannerDismissed: true));
  }

  @override
  Future<void> close() {
    _initialTimer?.cancel();
    _periodicTimer?.cancel();
    return super.close();
  }
}
