import 'package:flutter/material.dart';

import '../binding/edge_cloud_binding_service.dart';
import '../sync/edge_sync_engine.dart';

class EdgeSyncStatusBanner extends StatelessWidget {
  const EdgeSyncStatusBanner({
    super.key,
    required this.bindingService,
    required this.syncEngine,
    this.onTapConfigure,
  });

  final EdgeCloudBindingService bindingService;
  final EdgeSyncEngine syncEngine;
  final VoidCallback? onTapConfigure;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([bindingService, syncEngine]),
      builder: (context, _) {
        final binding = bindingService.state;
        final snap = syncEngine.status;

        if (binding.isRevoked) {
          return MaterialBanner(
            backgroundColor: Theme.of(context).colorScheme.errorContainer,
            content: const Text(
              'تم إيقاف صلاحية هذا الجهاز من الإدارة السحابية. يرجى إعادة الربط.',
            ),
            actions: [
              TextButton(
                onPressed: onTapConfigure,
                child: const Text('إعادة الربط'),
              ),
            ],
          );
        }

        if (!binding.isLinked) {
          return const SizedBox.shrink();
        }

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: snap.lastError != null
                ? Theme.of(context).colorScheme.errorContainer.withValues(alpha: 0.5)
                : Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(
                snap.isSyncing
                    ? Icons.sync
                    : snap.lastError != null
                        ? Icons.cloud_off
                        : Icons.cloud_done,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  snap.isSyncing
                      ? 'جارٍ المزامنة مع السحابة...'
                      : snap.lastError != null
                          ? 'تعذر المزامنة (${snap.pendingCount} معلق)'
                          : 'متصل: ${binding.tenantName ?? ''} (${snap.pendingCount} معلق)',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              TextButton(
                onPressed: snap.isSyncing ? null : () => syncEngine.syncNow(),
                child: const Text('مزامنة الآن'),
              ),
            ],
          ),
        );
      },
    );
  }
}

