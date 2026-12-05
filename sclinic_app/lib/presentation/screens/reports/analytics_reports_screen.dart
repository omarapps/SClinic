import 'package:flutter/material.dart';

import '../../../core/utils/arabic_labels.dart';
import '../../../data/local/daos/clinic_setup_dao.dart';
import '../../../data/local/daos/treasury_dao.dart';
import '../../../data/local/database.dart';

class AnalyticsReportsScreen extends StatefulWidget {
  const AnalyticsReportsScreen({
    super.key,
    required this.setupDao,
    required this.treasuryDao,
  });

  final ClinicSetupDao setupDao;
  final TreasuryDao treasuryDao;

  @override
  State<AnalyticsReportsScreen> createState() => _AnalyticsReportsScreenState();
}

class _AnalyticsReportsScreenState extends State<AnalyticsReportsScreen> {
  List<Provider> _providers = const [];
  final Map<int, int> _revenueByProvider = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final provs = await widget.setupDao.listActiveProviders();
    final map = <int, int>{};
    for (final p in provs) {
      final txs = await widget.treasuryDao.listTransactionsForProvider(p.id);
      map[p.id] = txs.fold<int>(0, (s, t) => s + t.netAmountMinor);
    }
    if (!mounted) return;
    setState(() {
      _providers = provs;
      _revenueByProvider
        ..clear()
        ..addAll(map);
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('التقارير المالية وتحليلات الأداء')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _providers.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (ctx, i) {
                final doc = _providers[i];
                final rev = _revenueByProvider[doc.id] ?? 0;
                return Card(
                  child: ListTile(
                    title: Text(doc.nameAr),
                    subtitle: Text(ArabicLabels.specialty(doc.specialty)),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          'إجمالي التحصيل: ${ArabicLabels.egp(rev)}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'مستحق الطبيب الحالي: ${ArabicLabels.egp(doc.accruedBalanceMinor)}',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
