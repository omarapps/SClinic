import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sbs_edge_sync/sbs_edge_sync.dart' hide CloudBindingStatus;

import '../../blocs/cloud/cloud_sync_bloc.dart';
import '../../theme/app_theme.dart';

/// Unified SClinic Edge Cloud hub wrapping `packages/sbs_edge_sync` binding UI,
/// manual sync controls, Failed Outbox inspector, and Sync Conflicts resolution.
class CloudBindingScreen extends StatefulWidget {
  const CloudBindingScreen({
    super.key,
    required this.bindingService,
    required this.syncEngine,
    this.appVersion = '1.0.0',
  });

  final EdgeCloudBindingService bindingService;
  final EdgeSyncEngine syncEngine;
  final String appVersion;

  @override
  State<CloudBindingScreen> createState() => _CloudBindingScreenState();
}

class _CloudBindingScreenState extends State<CloudBindingScreen> {
  @override
  void initState() {
    super.initState();
    context.read<CloudSyncBloc>().add(const LoadCloudSyncStatus());
  }

  Future<void> _openBindingWizard() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EdgeCloudBindingScreen(
          bindingService: widget.bindingService,
          appVersion: widget.appVersion,
          onLinked: () {
            Navigator.of(context).pop();
            widget.syncEngine.start();
            widget.syncEngine.syncNow(forceBootstrap: true);
            context.read<CloudSyncBloc>().add(const LoadCloudSyncStatus());
          },
        ),
      ),
    );
    if (mounted) {
      context.read<CloudSyncBloc>().add(const LoadCloudSyncStatus());
    }
  }

  String _statusLabel(CloudBindingStatus status) => switch (status) {
        CloudBindingStatus.linked => 'مرتبط ونشط',
        CloudBindingStatus.revoked => 'ملغي من الإدارة (Revoked)',
        CloudBindingStatus.unlinked => 'غير مرتبط — يعمل محلياً',
      };

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: BlocConsumer<CloudSyncBloc, CloudSyncState>(
        listener: (context, state) {
          if (state.errorMessage != null) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(state.errorMessage!),
                backgroundColor: AppTheme.dangerRed,
              ),
            );
          } else if (state.infoMessage != null) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(state.infoMessage!),
                backgroundColor: AppTheme.primaryIndigo,
              ),
            );
          }
        },
        builder: (context, state) {
          final b = state.bindingState;
          return ListView(
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.cloud_sync_outlined,
                    size: 28,
                    color: AppTheme.primaryIndigo,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'الربط السحابي مع SBS-Clinic (Unified Edge)',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'مزامنة المواعيد، الملفات الطبية، الإيصالات، وتذكيرات AnswerMachine',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _openBindingWizard,
                    icon: const Icon(Icons.link),
                    label: Text(
                      b.isLinked ? 'إعادة ربط الجهاز' : 'ربط بالسحابة الآن',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              EdgeSyncStatusBanner(
                bindingService: widget.bindingService,
                syncEngine: widget.syncEngine,
                onTapConfigure: _openBindingWizard,
              ),
              const SizedBox(height: 14),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          state.bindingStatus == CloudBindingStatus.linked
                              ? Icons.cloud_done
                              : state.bindingStatus == CloudBindingStatus.revoked
                                  ? Icons.cloud_off
                                  : Icons.cloud_queue,
                          color: state.bindingStatus == CloudBindingStatus.linked
                              ? AppTheme.successGreen
                              : state.bindingStatus == CloudBindingStatus.revoked
                                  ? AppTheme.dangerRed
                                  : AppTheme.warningAmber,
                          size: 30,
                        ),
                        title: Text('الحالة: ${_statusLabel(state.bindingStatus)}'),
                        subtitle: Text(
                          'الفرع: ${b.branchName ?? '-'} • الخزينة: ${b.defaultCashboxName ?? '-'}'
                          ' • معلق: ${state.pendingCount} • متعثر: ${state.failedCount}',
                        ),
                        trailing: Wrap(
                          spacing: 8,
                          children: [
                            if (b.isLinked) ...[
                              FilledButton.icon(
                                onPressed: state.isLoading
                                    ? null
                                    : () => context.read<CloudSyncBloc>().add(
                                          const TriggerManualSyncRequested(),
                                        ),
                                icon: const Icon(Icons.sync),
                                label: const Text('مزامنة الآن'),
                              ),
                              OutlinedButton.icon(
                                onPressed: state.isLoading
                                    ? null
                                    : () => context.read<CloudSyncBloc>().add(
                                          const TriggerManualSyncRequested(
                                            forceBootstrap: true,
                                          ),
                                        ),
                                icon: const Icon(Icons.download_for_offline),
                                label: const Text('تحديث كامل'),
                              ),
                              TextButton.icon(
                                onPressed: state.isLoading
                                    ? null
                                    : () => context.read<CloudSyncBloc>().add(
                                          const DisconnectCloudRequested(),
                                        ),
                                icon: const Icon(
                                  Icons.link_off,
                                  color: AppTheme.dangerRed,
                                ),
                                label: const Text(
                                  'فصل',
                                  style: TextStyle(color: AppTheme.dangerRed),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              // Sync Conflicts Panel
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'تعارضات المزامنة تحتاج مراجعة (${state.conflictPatients.length + state.conflictAppointments.length})',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (state.conflictPatients.isEmpty &&
                          state.conflictAppointments.isEmpty)
                        const Text(
                          'لا توجد تعارضات حالياً.',
                          style: TextStyle(color: AppTheme.textSecondary),
                        )
                      else ...[
                        for (final p in state.conflictPatients)
                          ListTile(
                            leading: const Icon(
                              Icons.person_outline,
                              color: AppTheme.warningAmber,
                            ),
                            title: Text('تعارض ملف مريض: ${p.nameAr} (${p.patientCode})'),
                            subtitle: Text('الهاتف: ${p.phone}'),
                            trailing: Wrap(
                              spacing: 6,
                              children: [
                                OutlinedButton(
                                  onPressed: () => context.read<CloudSyncBloc>().add(
                                        ResolvePatientConflictRequested(
                                          patientId: p.id,
                                          keepLocal: true,
                                        ),
                                      ),
                                  child: const Text('الإبقاء على المحلي'),
                                ),
                                FilledButton(
                                  onPressed: () => context.read<CloudSyncBloc>().add(
                                        ResolvePatientConflictRequested(
                                          patientId: p.id,
                                          keepLocal: false,
                                        ),
                                      ),
                                  child: const Text('اعتماد السحابي'),
                                ),
                              ],
                            ),
                          ),
                        for (final a in state.conflictAppointments)
                          ListTile(
                            leading: const Icon(
                              Icons.event_busy_outlined,
                              color: AppTheme.warningAmber,
                            ),
                            title: Text('تعارض موعد #${a.id} (${a.status})'),
                            subtitle: Text(
                              'التوقيت: ${a.startAt.toLocal().toIso8601String().substring(0, 16)}',
                            ),
                            trailing: Wrap(
                              spacing: 6,
                              children: [
                                OutlinedButton(
                                  onPressed: () => context.read<CloudSyncBloc>().add(
                                        ResolveAppointmentConflictRequested(
                                          appointmentId: a.id,
                                          keepLocal: true,
                                        ),
                                      ),
                                  child: const Text('الإبقاء على المحلي'),
                                ),
                                FilledButton(
                                  onPressed: () => context.read<CloudSyncBloc>().add(
                                        ResolveAppointmentConflictRequested(
                                          appointmentId: a.id,
                                          keepLocal: false,
                                        ),
                                      ),
                                  child: const Text('اعتماد السحابي'),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              // Failed Outbox Queue Inspector
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'طابور المزامنة المتعثر (${state.failedItems.length})',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (state.failedItems.isEmpty)
                        const Text(
                          'لا توجد حركات مرفوضة أو متعثرة.',
                          style: TextStyle(color: AppTheme.textSecondary),
                        )
                      else
                        for (final item in state.failedItems)
                          ListTile(
                            leading: const Icon(
                              Icons.error_outline,
                              color: AppTheme.dangerRed,
                            ),
                            title: Text(
                              '${item.entityType} • ${item.entityUuid}',
                            ),
                            subtitle: Text(
                              'المحاولات: ${item.attemptCount} • السبب: ${item.lastError ?? 'غير معروف'}',
                            ),
                            trailing: OutlinedButton.icon(
                              onPressed: () => context.read<CloudSyncBloc>().add(
                                    RetryFailedOutboxItemRequested(item.id),
                                  ),
                              icon: const Icon(Icons.refresh),
                              label: const Text('إعادة المحاولة'),
                            ),
                          ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
