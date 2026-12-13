import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../../core/services/answer_machine_reminder_service.dart';
import '../../../core/services/reminder_template_engine.dart';
import '../../../core/utils/arabic_labels.dart';
import '../../../core/utils/contact_validators.dart';
import '../../../data/local/daos/booking_dao.dart';
import '../../../data/local/daos/clinical_dao.dart';
import '../../../data/local/database.dart';
import '../../../domain/enums/sclinic_enums.dart';

class RemindersRecallsScreen extends StatefulWidget {
  const RemindersRecallsScreen({
    super.key,
    required this.bookingDao,
    required this.clinicalDao,
    required this.reminderService,
    required this.templateEngine,
    this.onBookRecall,
  });

  final BookingDao bookingDao;
  final ClinicalDao clinicalDao;
  final AnswerMachineReminderService reminderService;
  final ReminderTemplateEngine templateEngine;
  final void Function(Recall recall)? onBookRecall;

  @override
  State<RemindersRecallsScreen> createState() => _RemindersRecallsScreenState();
}

class _RemindersRecallsScreenState extends State<RemindersRecallsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  List<AppointmentReminder> _reminders = const [];
  List<Recall> _recalls = const [];
  Map<int, Patient> _patients = const {};
  Map<String, dynamic> _amConfig = const {};
  AnswerMachineRelayConfig? _relayConfig;
  bool _loading = true;

  static const _uuid = Uuid();

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final rems = await widget.bookingDao.listReminders();
    final recs = await widget.bookingDao.listAllRecalls();
    final pats = await widget.clinicalDao.listPatients();
    final amBootstrap = await widget.reminderService.readBootstrapConfig();
    final relay = await widget.reminderService.loadRelayConfig();
    if (!mounted) return;
    setState(() {
      _reminders = rems;
      _recalls = recs;
      _patients = {for (final p in pats) p.id: p};
      _amConfig = amBootstrap;
      _relayConfig = relay;
      _loading = false;
    });
  }

  Future<void> _sendReminderNow(AppointmentReminder r) async {
    final outcome = await widget.reminderService.dispatchReminder(r);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'AnswerMachine (${outcome.mode}): ${ArabicLabels.reminderStatus(outcome.status)}'
          '${outcome.error != null ? ' — ${outcome.error}' : ''}',
        ),
      ),
    );
    await _load();
  }

  Future<void> _sendRecallReminder(Recall rec) async {
    final pat = _patients[rec.patientId];
    if (pat == null || pat.phone.trim().isEmpty) return;
    final text = await widget.templateEngine.render(
      templateCode: 'recall_due',
      patientName: pat.nameAr,
    );
    final uuid = _uuid.v4();
    await widget.bookingDao.insertReminder(
      AppointmentRemindersCompanion.insert(
        uuid: uuid,
        patientId: pat.id,
        recallId: Value(rec.id),
        templateCode: 'recall_due',
        recipient: ContactValidators.normalizeToE164(pat.phone),
        messageText: text,
        scheduledAt: DateTime.now(),
      ),
    );
    final saved = await widget.bookingDao.getReminderByUuid(uuid);
    if (saved != null) {
      await widget.reminderService.dispatchReminder(saved);
    }
    await widget.bookingDao.updateRecall(
      rec.id,
      RecallsCompanion(
        status: Value(RecallStatus.reminded.dbValue),
        updatedAt: Value(DateTime.now()),
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final amConnected =
        (_amConfig['enabled'] == true) || _relayConfig != null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('التذكيرات والمتابعات الدورية (AnswerMachine)'),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Chip(
              avatar: Icon(
                Icons.mark_chat_read_outlined,
                color: amConnected ? Color(0xFF4338CA) : Colors.amber.shade800,
                size: 18,
              ),
              label: Text(
                amConnected
                    ? 'AnswerMachine متصل'
                    : 'وضع الطابور المحلي (AnswerMachine)',
              ),
            ),
          ),
          FilledButton.icon(
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              final count =
                  await widget.reminderService.dispatchDueReminders();
              if (!mounted) return;
              messenger.showSnackBar(
                SnackBar(content: Text('تمت معالجة $count تذكير مستحق')),
              );
              await _load();
            },
            icon: const Icon(Icons.send),
            label: const Text('إرسال المستحق الآن'),
          ),
          const SizedBox(width: 16),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: [
            Tab(text: 'طابور التذكيرات (${_reminders.length})'),
            Tab(text: 'المتابعات الدورية Recalls (${_recalls.length})'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabs,
              children: [
                _buildRemindersList(),
                _buildRecallsList(),
              ],
            ),
    );
  }

  Widget _buildRemindersList() {
    if (_reminders.isEmpty) {
      return const Center(child: Text('لا توجد تذكيرات مجدولة حالياً'));
    }
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _reminders.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (ctx, i) {
        final r = _reminders[i];
        final pat = _patients[r.patientId];
        return Card(
          child: ListTile(
            title: Text(
              '${pat?.nameAr ?? r.recipient} (${r.channelKind}) — ${r.templateCode}',
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.messageText),
                const SizedBox(height: 4),
                Text(
                  'الحالة: ${ArabicLabels.reminderStatus(r.status)}'
                  '${r.dispatchId != null ? ' • Dispatch: ${r.dispatchId}' : ''}'
                  '${r.errorMessage != null ? ' • خطأ: ${r.errorMessage}' : ''}',
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
            ),
            trailing: Wrap(
              spacing: 6,
              children: [
                IconButton(
                  tooltip: 'نسخ الرسالة',
                  icon: const Icon(Icons.copy),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: r.messageText));
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      const SnackBar(content: Text('تم نسخ نص التذكير')),
                    );
                  },
                ),
                if (r.status == 'pending' ||
                    r.status == 'queued' ||
                    r.status == 'failed')
                  FilledButton(
                    onPressed: () => _sendReminderNow(r),
                    child: const Text('إرسال'),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildRecallsList() {
    if (_recalls.isEmpty) {
      return const Center(child: Text('لا توجد متابعات دورية مسجلة'));
    }
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _recalls.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (ctx, i) {
        final rec = _recalls[i];
        final pat = _patients[rec.patientId];
        return Card(
          child: ListTile(
            title: Text('${pat?.nameAr ?? '#${rec.patientId}'} — ${rec.reason}'),
            subtitle: Text(
              'تاريخ الاستحقاق: ${rec.dueDate.year}-${rec.dueDate.month.toString().padLeft(2, '0')}-${rec.dueDate.day.toString().padLeft(2, '0')} • الحالة: ${rec.status}',
            ),
            trailing: Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () => _sendRecallReminder(rec),
                  child: const Text('تذكير AnswerMachine'),
                ),
                if (widget.onBookRecall != null)
                  FilledButton(
                    onPressed: () => widget.onBookRecall!(rec),
                    child: const Text('حجز موعد'),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
