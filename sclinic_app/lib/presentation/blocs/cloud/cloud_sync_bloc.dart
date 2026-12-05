import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sbs_edge_sync/sbs_edge_sync.dart';

import '../../../data/local/daos/sync_dao.dart';
import '../../../data/local/database.dart';

enum CloudBindingStatus {
  unlinked,
  linked,
  revoked,
}

sealed class CloudSyncEvent extends Equatable {
  const CloudSyncEvent();

  @override
  List<Object?> get props => [];
}

class LoadCloudSyncStatus extends CloudSyncEvent {
  const LoadCloudSyncStatus();
}

class TriggerManualSyncRequested extends CloudSyncEvent {
  const TriggerManualSyncRequested({this.forceBootstrap = false});
  final bool forceBootstrap;

  @override
  List<Object?> get props => [forceBootstrap];
}

class RetryFailedOutboxItemRequested extends CloudSyncEvent {
  const RetryFailedOutboxItemRequested(this.itemId);
  final int itemId;

  @override
  List<Object?> get props => [itemId];
}

class ResolvePatientConflictRequested extends CloudSyncEvent {
  const ResolvePatientConflictRequested({
    required this.patientId,
    required this.keepLocal,
  });
  final int patientId;
  final bool keepLocal;

  @override
  List<Object?> get props => [patientId, keepLocal];
}

class ResolveAppointmentConflictRequested extends CloudSyncEvent {
  const ResolveAppointmentConflictRequested({
    required this.appointmentId,
    required this.keepLocal,
  });
  final int appointmentId;
  final bool keepLocal;

  @override
  List<Object?> get props => [appointmentId, keepLocal];
}

class DisconnectCloudRequested extends CloudSyncEvent {
  const DisconnectCloudRequested();
}

class CloudSyncState extends Equatable {
  const CloudSyncState({
    this.isLoading = false,
    this.bindingStatus = CloudBindingStatus.unlinked,
    this.bindingState = const EdgeBindingState.unlinked(),
    this.pendingCount = 0,
    this.failedCount = 0,
    this.failedItems = const [],
    this.conflictPatients = const [],
    this.conflictAppointments = const [],
    this.lastSyncAt,
    this.errorMessage,
    this.infoMessage,
  });

  final bool isLoading;
  final CloudBindingStatus bindingStatus;
  final EdgeBindingState bindingState;
  final int pendingCount;
  final int failedCount;
  final List<SyncQueueData> failedItems;
  final List<Patient> conflictPatients;
  final List<Appointment> conflictAppointments;
  final DateTime? lastSyncAt;
  final String? errorMessage;
  final String? infoMessage;

  CloudSyncState copyWith({
    bool? isLoading,
    CloudBindingStatus? bindingStatus,
    EdgeBindingState? bindingState,
    int? pendingCount,
    int? failedCount,
    List<SyncQueueData>? failedItems,
    List<Patient>? conflictPatients,
    List<Appointment>? conflictAppointments,
    DateTime? lastSyncAt,
    String? errorMessage,
    String? infoMessage,
  }) {
    return CloudSyncState(
      isLoading: isLoading ?? this.isLoading,
      bindingStatus: bindingStatus ?? this.bindingStatus,
      bindingState: bindingState ?? this.bindingState,
      pendingCount: pendingCount ?? this.pendingCount,
      failedCount: failedCount ?? this.failedCount,
      failedItems: failedItems ?? this.failedItems,
      conflictPatients: conflictPatients ?? this.conflictPatients,
      conflictAppointments: conflictAppointments ?? this.conflictAppointments,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      errorMessage: errorMessage,
      infoMessage: infoMessage,
    );
  }

  @override
  List<Object?> get props => [
        isLoading,
        bindingStatus,
        bindingState.isLinked,
        bindingState.isRevoked,
        pendingCount,
        failedCount,
        failedItems.length,
        conflictPatients.length,
        conflictAppointments.length,
        lastSyncAt,
        errorMessage,
        infoMessage,
      ];
}

class CloudSyncBloc extends Bloc<CloudSyncEvent, CloudSyncState> {
  CloudSyncBloc({
    required this._bindingService,
    required this._syncEngine,
    required this._syncDao,
  }) : super(const CloudSyncState()) {
    on<LoadCloudSyncStatus>(_onLoad);
    on<TriggerManualSyncRequested>(_onManualSync);
    on<RetryFailedOutboxItemRequested>(_onRetryItem);
    on<ResolvePatientConflictRequested>(_onResolvePatientConflict);
    on<ResolveAppointmentConflictRequested>(_onResolveAppointmentConflict);
    on<DisconnectCloudRequested>(_onDisconnect);
  }

  final EdgeCloudBindingService _bindingService;
  final EdgeSyncEngine _syncEngine;
  final SyncDao _syncDao;

  Future<CloudSyncState> _snapshotState({
    bool isLoading = false,
    String? errorMessage,
    String? infoMessage,
  }) async {
    final binding = _bindingService.state;
    final CloudBindingStatus status;
    if (binding.isRevoked) {
      status = CloudBindingStatus.revoked;
    } else if (binding.isLinked) {
      status = CloudBindingStatus.linked;
    } else {
      status = CloudBindingStatus.unlinked;
    }

    final pending = await _syncDao.countPendingOutbox();
    final failed = await _syncDao.countFailedOutbox();
    final failedItems = await _syncDao.getFailedOutboxItems();
    final conflictPatients = await _syncDao.listConflictPatients();
    final conflictAppts = await _syncDao.listConflictAppointments();

    return CloudSyncState(
      isLoading: isLoading,
      bindingStatus: status,
      bindingState: binding,
      pendingCount: pending,
      failedCount: failed,
      failedItems: failedItems,
      conflictPatients: conflictPatients,
      conflictAppointments: conflictAppts,
      lastSyncAt: _syncEngine.status.lastSyncAt,
      errorMessage: errorMessage,
      infoMessage: infoMessage,
    );
  }

  Future<void> _onLoad(
    LoadCloudSyncStatus event,
    Emitter<CloudSyncState> emit,
  ) async {
    emit(await _snapshotState());
  }

  Future<void> _onManualSync(
    TriggerManualSyncRequested event,
    Emitter<CloudSyncState> emit,
  ) async {
    emit(state.copyWith(isLoading: true));
    final report =
        await _syncEngine.syncNow(forceBootstrap: event.forceBootstrap);
    final info = report.revoked
        ? null
        : 'تمت المزامنة: ${report.pushedEvents} أحداث، ${report.pushedShifts} ورديات، ${report.duplicates} مكرر، ${report.rejected} مرفوض.';
    emit(
      await _snapshotState(
        errorMessage: report.errorMessage,
        infoMessage: info,
      ),
    );
  }

  Future<void> _onRetryItem(
    RetryFailedOutboxItemRequested event,
    Emitter<CloudSyncState> emit,
  ) async {
    await _syncDao.resetFailedItem(event.itemId);
    emit(
      await _snapshotState(
        infoMessage: 'تمت إعادة جدولة العنصر #${event.itemId} للمحاولة مجدداً.',
      ),
    );
  }

  Future<void> _onResolvePatientConflict(
    ResolvePatientConflictRequested event,
    Emitter<CloudSyncState> emit,
  ) async {
    await _syncDao.resolvePatientConflict(
      event.patientId,
      keepLocal: event.keepLocal,
    );
    emit(
      await _snapshotState(
        infoMessage: event.keepLocal
            ? 'تم الاحتفاظ ببيانات المريض المحلية.'
            : 'تم اعتماد تحديث السحابة للمريض.',
      ),
    );
  }

  Future<void> _onResolveAppointmentConflict(
    ResolveAppointmentConflictRequested event,
    Emitter<CloudSyncState> emit,
  ) async {
    await _syncDao.resolveAppointmentConflict(
      event.appointmentId,
      keepLocal: event.keepLocal,
    );
    emit(
      await _snapshotState(
        infoMessage: event.keepLocal
            ? 'تم الاحتفاظ ببيانات الموعد المحلية.'
            : 'تم اعتماد تحديث السحابة للموعد.',
      ),
    );
  }

  Future<void> _onDisconnect(
    DisconnectCloudRequested event,
    Emitter<CloudSyncState> emit,
  ) async {
    _syncEngine.stop();
    await _bindingService.clearBinding();
    emit(await _snapshotState(infoMessage: 'تم فك ربط الجهاز بالسحابة.'));
  }
}
