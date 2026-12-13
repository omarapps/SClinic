import 'package:flutter/material.dart';

import '../../../core/lan/lan_sync_coordinator.dart';
import '../../theme/app_theme.dart';

class LanNetworkSettingsScreen extends StatefulWidget {
  const LanNetworkSettingsScreen({
    super.key,
    required this.coordinator,
  });

  final LanSyncCoordinator coordinator;

  @override
  State<LanNetworkSettingsScreen> createState() =>
      _LanNetworkSettingsScreenState();
}

class _LanNetworkSettingsScreenState extends State<LanNetworkSettingsScreen> {
  final _hubUrlCtrl = TextEditingController(text: 'http://192.168.1.10:8585');
  final _pinCtrl = TextEditingController();
  final _nodeNameCtrl = TextEditingController(text: 'RECEPTION-02');

  LanMode _mode = LanMode.standalone;
  String? _generatedPin;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _hubUrlCtrl.dispose();
    _pinCtrl.dispose();
    _nodeNameCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final m = await widget.coordinator.getMode();
    if (!mounted) return;
    setState(() {
      _mode = m;
      _generatedPin = widget.coordinator.server.currentPin;
    });
  }

  Future<void> _switchMode(LanMode mode) async {
    setState(() => _busy = true);
    try {
      await widget.coordinator.setMode(mode);
      if (!mounted) return;
      setState(() => _mode = mode);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم التحويل إلى وضع: ${mode.dbValue}'),
          backgroundColor: AppTheme.primaryIndigo,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تعذر تغيير وضع الشبكة: $e'),
          backgroundColor: AppTheme.dangerRed,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pairClient() async {
    setState(() => _busy = true);
    try {
      final paired = await widget.coordinator.client.pairWithHub(
        hubBaseUrl: _hubUrlCtrl.text.trim(),
        pin: _pinCtrl.text.trim(),
        nodeName: _nodeNameCtrl.text.trim(),
      );
      await widget.coordinator.client.connect(
        hubBaseUrl: _hubUrlCtrl.text.trim(),
        nodeId: paired.nodeId,
        token: paired.token,
      );
      await widget.coordinator.setMode(LanMode.clientNode);
      if (!mounted) return;
      setState(() => _mode = LanMode.clientNode);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم الاقتران بنجاح (${paired.nodeId})!'),
          backgroundColor: AppTheme.successGreen,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('فشل الاقتران: $e'),
          backgroundColor: AppTheme.dangerRed,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final srv = widget.coordinator.server;
    final cli = widget.coordinator.client;

    return Padding(
      padding: const EdgeInsets.all(20),
      child: ListView(
        children: [
          const Row(
            children: [
              Icon(Icons.lan_outlined, size: 26, color: AppTheme.primaryIndigo),
              SizedBox(width: 10),
              Text(
                'مزامنة الشبكة المحلية داخل العيادة (LAN Multi-PC)',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'وضع تشغيل الجهاز الحالي',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  const SizedBox(height: 10),
                  SegmentedButton<LanMode>(
                    selected: {_mode},
                    onSelectionChanged: _busy
                        ? null
                        : (set) => _switchMode(set.first),
                    segments: const [
                      ButtonSegment(
                        value: LanMode.standalone,
                        label: Text('جهاز منفرد'),
                        icon: Icon(Icons.desktop_windows_outlined),
                      ),
                      ButtonSegment(
                        value: LanMode.masterHub,
                        label: Text('خادم العيادة الرئيسي (Hub)'),
                        icon: Icon(Icons.hub_outlined),
                      ),
                      ButtonSegment(
                        value: LanMode.clientNode,
                        label: Text('جهاز فرعي (Reception / Doctor)'),
                        icon: Icon(Icons.devices_outlined),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (_mode == LanMode.masterHub)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        srv.isRunning ? Icons.wifi_tethering : Icons.portable_wifi_off,
                        color: srv.isRunning
                            ? AppTheme.successGreen
                            : AppTheme.dangerRed,
                      ),
                      title: Text(
                        srv.isRunning
                            ? 'الخادم المحلي يعمل على المنفذ ${srv.boundPort}'
                            : 'الخادم المحلي متوقف',
                      ),
                      subtitle: Text(
                        'الأجهزة الفرعية المتصلة حالياً: ${srv.connectedPeerCount}',
                      ),
                      trailing: FilledButton.icon(
                        onPressed: () {
                          setState(() {
                            _generatedPin = srv.generatePairingPin();
                          });
                        },
                        icon: const Icon(Icons.password),
                        label: const Text('توليد PIN لربط جهاز'),
                      ),
                    ),
                    if (_generatedPin != null) ...[
                      const Divider(),
                      Center(
                        child: Text(
                          'رمز الاقتران المؤقت (صالح 10 دقائق): $_generatedPin',
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.primaryIndigo,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          if (_mode == LanMode.clientNode)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cli.isConnected
                          ? 'متصل بالخادم الرئيسي (${cli.nodeId})'
                          : 'غير متصل بالخادم الرئيسي بعد',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: cli.isConnected
                            ? AppTheme.successGreen
                            : AppTheme.warningAmber,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _hubUrlCtrl,
                      decoration: const InputDecoration(
                        labelText: 'عنوان الجهاز الرئيسي (مثال http://192.168.1.10:8585)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _pinCtrl,
                            decoration: const InputDecoration(
                              labelText: 'رمز PIN (6 أرقام)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: _nodeNameCtrl,
                            decoration: const InputDecoration(
                              labelText: 'اسم الجهاز',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: _busy ? null : _pairClient,
                          icon: const Icon(Icons.link),
                          label: const Text('اقتران واتصال'),
                        ),
                        if (cli.isConnected)
                          OutlinedButton.icon(
                            onPressed: _busy
                                ? null
                                : () async {
                                    final messenger =
                                        ScaffoldMessenger.of(context);
                                    final count = await cli.catchUpFromCursor();
                                    if (!mounted) return;
                                    messenger.showSnackBar(
                                      SnackBar(
                                        content: Text('تم جلب $count حركة فائتة.'),
                                      ),
                                    );
                                  },
                            icon: const Icon(Icons.sync),
                            label: const Text('جلب التحديثات الفائتة'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
