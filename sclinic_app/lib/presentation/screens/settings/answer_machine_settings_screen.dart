import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../core/services/answer_machine_reminder_service.dart';
import '../../../core/services/reminder_template_engine.dart';
import '../../../data/local/daos/clinic_setup_dao.dart';
import '../../theme/app_theme.dart';

/// Configures AnswerMachine appointment & recall delivery:
/// - Mode A: Via SBS Edge Outbox (`clinic.reminder_dispatch`, default when cloud-linked)
/// - Mode B: Direct AnswerMachine relay URL + token saved ONLY in `FlutterSecureStorage`
/// - Mode C: Offline queue fallback + manual copy
/// Plus editable Arabic message templates with live preview.
class AnswerMachineSettingsScreen extends StatefulWidget {
  const AnswerMachineSettingsScreen({
    super.key,
    required this.reminderService,
    required this.templateEngine,
    required this.setupDao,
  });

  final AnswerMachineReminderService reminderService;
  final ReminderTemplateEngine templateEngine;
  final ClinicSetupDao setupDao;

  @override
  State<AnswerMachineSettingsScreen> createState() =>
      _AnswerMachineSettingsScreenState();
}

class _AnswerMachineSettingsScreenState
    extends State<AnswerMachineSettingsScreen> {
  final _relayUrlCtrl = TextEditingController();
  final _relayTokenCtrl = TextEditingController();
  final _channelIdCtrl = TextEditingController();
  final Map<String, TextEditingController> _templateCtrls = {};

  String _channelKind = 'whatsapp';
  Map<String, dynamic> _bootstrapConfig = const {};
  String _selectedPreviewKey = 'appointment_reminder_24h';
  String _livePreview = '';
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _relayUrlCtrl.dispose();
    _relayTokenCtrl.dispose();
    _channelIdCtrl.dispose();
    for (final c in _templateCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final relay = await widget.reminderService.loadRelayConfig();
    final bootstrap = await widget.reminderService.readBootstrapConfig();
    final templates = await widget.templateEngine.loadTemplates();
    if (!mounted) return;

    _relayUrlCtrl.text = relay?.baseUrl ?? '';
    _relayTokenCtrl.text = relay?.bearerToken ?? '';
    _channelIdCtrl.text = relay?.defaultChannelId ?? '';
    _channelKind = relay?.defaultChannelKind ?? 'whatsapp';

    for (final entry in templates.entries) {
      final ctrl = _templateCtrls.putIfAbsent(
        entry.key,
        () => TextEditingController(text: entry.value),
      );
      ctrl.text = entry.value;
    }

    _bootstrapConfig = bootstrap;
    await _refreshPreview();
    if (!mounted) return;
    setState(() => _loading = false);
  }

  Future<void> _refreshPreview() async {
    final text = await widget.templateEngine.render(
      templateCode: _selectedPreviewKey,
      patientName: 'سارة علي',
      doctorName: 'د. أحمد محمود',
      dateTime: DateTime.now().add(const Duration(days: 1)),
      serviceName: 'تنظيف جير وتلميع',
    );
    if (!mounted) return;
    setState(() => _livePreview = text);
  }

  Future<void> _saveAll() async {
    setState(() => _saving = true);
    try {
      final url = _relayUrlCtrl.text.trim();
      final token = _relayTokenCtrl.text.trim();
      if (url.isNotEmpty && token.isNotEmpty) {
        await widget.reminderService.saveRelayConfig(
          AnswerMachineRelayConfig(
            baseUrl: url,
            bearerToken: token,
            defaultChannelKind: _channelKind,
            defaultChannelId: _channelIdCtrl.text.trim().isEmpty
                ? null
                : _channelIdCtrl.text.trim(),
          ),
        );
      } else if (url.isEmpty && token.isEmpty) {
        await widget.reminderService.clearRelayConfig();
      }

      final updatedTemplates = {
        for (final entry in _templateCtrls.entries)
          entry.key: entry.value.text.trim(),
      };
      await widget.setupDao.setSetting(
        'am_templates_json',
        jsonEncode(updatedTemplates),
      );
      await _refreshPreview();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تم حفظ إعدادات وقوالب AnswerMachine بنجاح'),
          backgroundColor: AppTheme.successGreen,
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return Padding(
      padding: const EdgeInsets.all(20),
      child: ListView(
        children: [
          Row(
            children: [
              const Icon(
                Icons.mark_chat_read_outlined,
                size: 26,
                color: AppTheme.primaryIndigo,
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'إعدادات تذكيرات AnswerMachine',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'الإرسال التلقائي عبر بوابة SBS Edge عند الربط، أو مرحّل AnswerMachine المباشر (اختياري)',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: _saving ? null : _saveAll,
                icon: const Icon(Icons.save_outlined),
                label: const Text('حفظ التغييرات'),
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
                    '1. القناة وإعدادات المرحّل الاختياري (Mode B)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _bootstrapConfig.isNotEmpty
                        ? 'وضع السحابة المفعّل من SBS Bootstrap: قناة ${_bootstrapConfig['channel_kind'] ?? 'whatsapp'}'
                        : 'في حال الربط بسحابة SBS، يتم الإرسال عبر `clinic.reminder_dispatch` تلقائياً دون أي مفاتيح محلية. للعمل المستقل يمكنك إدخال بيانات المرحّل هنا (تُحفظ مشفرة محلياً).',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _channelKind,
                          decoration: const InputDecoration(
                            labelText: 'نوع القناة الافتراضية',
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'whatsapp',
                              child: Text('WhatsApp'),
                            ),
                            DropdownMenuItem(
                              value: 'telegram',
                              child: Text('Telegram'),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _channelKind = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _channelIdCtrl,
                          decoration: const InputDecoration(
                            labelText: 'معرف القناة Channel ID (اختياري)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _relayUrlCtrl,
                    decoration: const InputDecoration(
                      labelText: 'رابط خادم AnswerMachine أو المرحّل (اختياري)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _relayTokenCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'رمز Bearer Token للمرحّل (يحفظ في SecureStorage)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '2. قوالب رسائل التذكير والاستدعاء (معاينة فورية)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'المتغيرات المتاحة: {patient_name} · {doctor_name} · {clinic_name} · {date} · {time} · {service_name}',
                    style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryIndigo.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppTheme.primaryIndigo.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Text(
                      'معاينة ($_selectedPreviewKey): $_livePreview',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final entry in _templateCtrls.entries) ...[
                    TextField(
                      controller: entry.value,
                      maxLines: 2,
                      onTap: () {
                        setState(() => _selectedPreviewKey = entry.key);
                        _refreshPreview();
                      },
                      decoration: InputDecoration(
                        labelText: entry.key,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
