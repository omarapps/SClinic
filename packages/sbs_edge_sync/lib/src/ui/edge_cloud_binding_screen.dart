import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../binding/edge_cloud_binding_service.dart';
import '../models/edge_models.dart';

class EdgeCloudBindingScreen extends StatefulWidget {
  const EdgeCloudBindingScreen({
    super.key,
    required this.bindingService,
    this.appVersion,
    this.onLinked,
  });

  final EdgeCloudBindingService bindingService;
  final String? appVersion;
  final VoidCallback? onLinked;

  @override
  State<EdgeCloudBindingScreen> createState() => _EdgeCloudBindingScreenState();
}

class _EdgeCloudBindingScreenState extends State<EdgeCloudBindingScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _baseUrlCtrl = TextEditingController();
  final _workspaceCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _terminalNameCtrl = TextEditingController();
  final _pairingCodeCtrl = TextEditingController();

  EdgeWorkspaceProbeResult? _probe;
  int? _branchId;
  int? _warehouseId;
  int? _cashboxId;

  bool _busy = false;
  String? _error;
  String? _pendingUuid;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _baseUrlCtrl.text =
        widget.bindingService.state.baseUrl ?? widget.bindingService.config.defaultBaseUrl;
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _tabController.dispose();
    _baseUrlCtrl.dispose();
    _workspaceCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _terminalNameCtrl.dispose();
    _pairingCodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleProbe() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final probe = await widget.bindingService.probeWorkspace(
        baseUrl: _baseUrlCtrl.text.trim(),
        workspaceUrl: _workspaceCtrl.text.trim(),
        email: _emailCtrl.text.trim(),
        password: _passwordCtrl.text,
      );
      setState(() {
        _probe = probe;
        _branchId = probe.branches.isNotEmpty ? probe.branches.first.id : null;
        _warehouseId = probe.warehouses.isNotEmpty ? probe.warehouses.first.id : null;
        _cashboxId = probe.cashboxes.isNotEmpty ? probe.cashboxes.first.id : null;
      });
    } on EdgeException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleRegister() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final reg = await widget.bindingService.registerDevice(
        baseUrl: _baseUrlCtrl.text.trim(),
        workspaceUrl: _workspaceCtrl.text.trim(),
        email: _emailCtrl.text.trim(),
        password: _passwordCtrl.text,
        terminalName: _terminalNameCtrl.text.trim(),
        appVersion: widget.appVersion,
        branchId: _branchId,
        warehouseId: widget.bindingService.config.supportsWarehouse ? _warehouseId : null,
        defaultCashboxId: widget.bindingService.config.supportsCashbox ? _cashboxId : null,
      );
      setState(() => _pendingUuid = reg.terminalUuid);
      _startPolling(reg.terminalUuid);
    } on EdgeException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _startPolling(String terminalUuid) {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(widget.bindingService.config.pollInterval, (_) async {
      try {
        final status = await widget.bindingService.pollPendingStatus(
          terminalUuid: terminalUuid,
        );
        if (status.status == 'approved') {
          _pollTimer?.cancel();
          final branchName =
              _probe?.branches.where((b) => b.id == status.branchId).firstOrNull?.name;
          final warehouseName =
              _probe?.warehouses.where((w) => w.id == status.warehouseId).firstOrNull?.name;
          final cashboxName =
              _probe?.cashboxes.where((c) => c.id == status.defaultCashboxId).firstOrNull?.name;

          await widget.bindingService.completeWizardPickup(
            baseUrl: _baseUrlCtrl.text.trim(),
            terminalUuid: terminalUuid,
            terminalName: _terminalNameCtrl.text.trim(),
            branchName: branchName,
            warehouseName: warehouseName,
            defaultCashboxName: cashboxName,
          );
          if (mounted) widget.onLinked?.call();
        } else if (status.status == 'rejected' || status.status == 'expired') {
          _pollTimer?.cancel();
          if (mounted) {
            setState(() {
              _pendingUuid = null;
              _error = 'تم رفض أو انتهاء صلاحية طلب الربط.';
            });
          }
        }
      } catch (_) {}
    });
  }

  Future<void> _handleEnrollCode() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.bindingService.enrollWithPairingCode(
        baseUrl: _baseUrlCtrl.text.trim(),
        pairingCode: _pairingCodeCtrl.text.trim(),
        appVersion: widget.appVersion,
      );
      if (mounted) widget.onLinked?.call();
    } on EdgeException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.bindingService.config;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text('ربط ${config.displayNameAr} مع السحابة'),
          bottom: TabBar(
            controller: _tabController,
            tabs: const [
              Tab(text: 'حساب المالك'),
              Tab(text: 'رمز الربط السريع'),
            ],
          ),
        ),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              TextField(
                controller: _baseUrlCtrl,
                decoration: const InputDecoration(
                  labelText: 'رابط خادم الأعمال (Base URL)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    _error!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildOwnerWizardTab(config),
                    _buildPairingCodeTab(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOwnerWizardTab(dynamic config) {
    if (_pendingUuid != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            const Text('بانتظار موافقة مدير النظام من لوحة التحكم السحابية...'),
            const SizedBox(height: 8),
            Text(_pendingUuid!, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      );
    }

    return ListView(
      children: [
        TextField(
          controller: _workspaceCtrl,
          decoration: const InputDecoration(
            labelText: 'رابط مساحة العمل (مثال: https://company.business.suezat.com)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _emailCtrl,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'البريد الإلكتروني للمالك',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _passwordCtrl,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'كلمة المرور',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        if (_probe == null)
          FilledButton(
            onPressed: _busy ? null : _handleProbe,
            child: Text(_busy ? 'جارٍ التحقق...' : 'التحقق من مساحة العمل'),
          )
        else ...[
          TextField(
            controller: _terminalNameCtrl,
            decoration: const InputDecoration(
              labelText: 'اسم الجهاز / الكاشير',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: _branchId,
            decoration: const InputDecoration(
              labelText: 'الفرع',
              border: OutlineInputBorder(),
            ),
            items: _probe!.branches
                .map((b) => DropdownMenuItem(value: b.id, child: Text(b.nameAr ?? b.name)))
                .toList(),
            onChanged: (v) => setState(() => _branchId = v),
          ),
          if (widget.bindingService.config.supportsWarehouse && _probe!.warehouses.isNotEmpty) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _warehouseId,
              decoration: const InputDecoration(
                labelText: 'المخزن',
                border: OutlineInputBorder(),
              ),
              items: _probe!.warehouses
                  .map((w) => DropdownMenuItem(value: w.id, child: Text(w.name)))
                  .toList(),
              onChanged: (v) => setState(() => _warehouseId = v),
            ),
          ],
          if (widget.bindingService.config.supportsCashbox && _probe!.cashboxes.isNotEmpty) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _cashboxId,
              decoration: const InputDecoration(
                labelText: 'الخزينة الافتراضية',
                border: OutlineInputBorder(),
              ),
              items: _probe!.cashboxes
                  .map((c) => DropdownMenuItem(value: c.id, child: Text(c.nameAr ?? c.name)))
                  .toList(),
              onChanged: (v) => setState(() => _cashboxId = v),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _handleRegister,
            child: Text(_busy ? 'جارٍ الإرسال...' : 'إرسال طلب الربط'),
          ),
        ],
      ],
    );
  }

  Widget _buildPairingCodeTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _pairingCodeCtrl,
          textDirection: TextDirection.ltr,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [
            _EdgePairingCodeInputFormatter(),
          ],
          decoration: const InputDecoration(
            labelText: 'رمز الربط السريع (XXXX-XXXX)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _busy ? null : _handleEnrollCode,
          child: Text(_busy ? 'جارٍ التفعيل...' : 'ربط الجهاز بالرمز'),
        ),
      ],
    );
  }
}

class _EdgePairingCodeInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final raw = newValue.text
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]'), '');
    final clipped = raw.length > 8 ? raw.substring(0, 8) : raw;
    final formatted = clipped.length > 4
        ? '${clipped.substring(0, 4)}-${clipped.substring(4)}'
        : clipped;
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

