import 'package:flutter/material.dart';

import '../../data/local/database.dart';
import '../../domain/usecases/upsert_medical_history_usecase.dart';

/// Persistent high-visibility red alert banner shown across patient views and
/// booking dialogs whenever critical systemic risks exist (`SCL-T12`).
class MedicalAlertBanner extends StatelessWidget {
  const MedicalAlertBanner({super.key, required this.history});

  final MedicalHistory? history;

  @override
  Widget build(BuildContext context) {
    final alerts = MedicalHistoryAlertEvaluator.extractAlerts(history);
    if (alerts.isEmpty) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        border: Border.all(color: Colors.red.shade400, width: 1.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, color: Colors.red.shade700, size: 26),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'تنبيهات طبية حرجة',
                  style: TextStyle(
                    color: Colors.red.shade900,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                ...alerts.map(
                  (a) => Text(
                    '• $a',
                    style: TextStyle(color: Colors.red.shade800, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
