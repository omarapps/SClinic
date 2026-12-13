import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../../core/security/database_key_vault.dart';
import '../../../core/services/backup_service.dart';
import '../../../core/services/year_end_archive_service.dart';
import '../../../data/local/database.dart';
import '../../../domain/usecases/restore_database_usecase.dart';
import '../../theme/app_theme.dart';

class BackupRestoreScreen extends StatefulWidget {
  const BackupRestoreScreen({
    super.key,
    required this.backupService,
    required this.restoreUseCase,
    required this.archiveService,
    required this.keyVault,
    required this.dataDirPath,
    required this.actorUserId,
    this.activeDekHex,
  });

  final BackupService backupService;
  final RestoreDatabaseUseCase restoreUseCase;
  final YearEndArchiveService archiveService;
  final DatabaseKeyVault keyVault;
  final String dataDirPath;
  final int actorUserId;
  final String? activeDekHex;

  @override
  State<BackupRestoreScreen> createState() => _BackupRestoreScreenState();
}

class _BackupRestoreScreenState extends State<BackupRestoreScreen> {
  final _secondaryDirCtrl = TextEditingController();
  final _restorePathCtrl = TextEditingController();
  final _recoveryKeyCtrl = TextEditingController();

  List<BackupHistoryData> _history = const [];
  bool _busy = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void dispose() {
    _secondaryDirCtrl.dispose();
    _restorePathCtrl.dispose();
    _recoveryKeyCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    setState(() => _loading = true);
    final rows = await widget.backupService.getBackupHistory();
    if (!mounted) return;
    setState(() {
      _history = rows;
      _loading = false;
    });
  }

  Future<void> _runManualBackup() async {
    setState(() => _busy = true);
    try {
      final res = await widget.backupService.createHotBackup(
        primaryDirPath: p.join(widget.dataDirPath, 'backups'),
        secondaryDirPath: _secondaryDirCtrl.text.trim().isEmpty
            ? null
            : _secondaryDirCtrl.text.trim(),
        keystorePath: widget.keyVault.keystoreFileIn(widget.dataDirPath).path,
        attachmentsDirPath: p.join(widget.dataDirPath, 'Attachments'),
        trigger: BackupTriggerType.manual,
      );
      if (!mounted) return;
      _restorePathCtrl.text = res.primaryPath;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'تم إنشاء النسخة الاحتياطية: ${res.fileName} (${(res.sizeBytes / 1024).toStringAsFixed(1)} KB)',
          ),
          backgroundColor: AppTheme.successGreen,
        ),
      );
      await _loadHistory();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('فشل النسخ الاحتياطي: $e'),
          backgroundColor: AppTheme.dangerRed,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runRestore() async {
    final candidate = _restorePathCtrl.text.trim();
    if (candidate.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يرجى تحديد مسار ملف النسخة الاحتياطية')),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final safety = await widget.restoreUseCase.validateAndRestore(
        actorUserId: widget.actorUserId,
        candidatePath: candidate,
        safetyBackupDirPath: p.join(widget.dataDirPath, 'backups', 'safety'),
        liveDbPath: p.join(widget.dataDirPath, 'sclinic.db'),
        attachmentsDirPath: p.join(widget.dataDirPath, 'Attachments'),
        activeDekHex: widget.activeDekHex,
        recoveryKey: _recoveryKeyCtrl.text.trim().isEmpty
            ? null
            : _recoveryKeyCtrl.text.trim(),
        keyVault: widget.keyVault,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'تم التحقق والاستعادة بنجاح! نسخة أمان: ${safety.fileName}. يُنصح بإعادة تشغيل البرنامج.',
          ),
          backgroundColor: AppTheme.successGreen,
        ),
      );
      await _loadHistory();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('فشل الاستعادة: $e'),
          backgroundColor: AppTheme.dangerRed,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runYearArchive() async {
    setState(() => _busy = true);
    try {
      final cutoff = DateTime(DateTime.now().year, 1, 1);
      final res = await widget.archiveService.archiveBeforeDate(
        cutoffDate: cutoff,
        archiveDirPath: p.join(widget.dataDirPath, 'archives'),
        encryptionKeyHex: widget.activeDekHex,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'تم أرشفة ${res.archivedAppointments} موعد، ${res.archivedVisits} زيارة، ${res.archivedTransactions} حركة إلى ${p.basename(res.archivePath)}',
          ),
          backgroundColor: AppTheme.primaryIndigo,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تعذر إنشاء الأرشيف: $e'),
          backgroundColor: AppTheme.dangerRed,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: ListView(
        children: [
          Row(
            children: [
              const Icon(Icons.backup_outlined,
                  size: 26, color: AppTheme.primaryIndigo),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'النسخ الاحتياطي المشفر والاستعادة والأرشفة',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _runYearArchive,
                icon: const Icon(Icons.archive_outlined),
                label: const Text('أرشفة ما قبل العام الحالي'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _busy ? null : _runManualBackup,
                icon: const Icon(Icons.save_alt),
                label: const Text('نسخة احتياطية فورية'),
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
                    'مسار النسخ الثانوي (USB / مجلد شبكة مشترك — اختياري)',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _secondaryDirCtrl,
                    decoration: const InputDecoration(
                      labelText: 'مثال: D:\\SClinicBackups أو \\\\SERVER\\Backups',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'المسار الأساسي: ${p.join(widget.dataDirPath, 'backups')} (يشمل ملف قاعدة البيانات المشفرة + بصمة SHA-256 + keystore + مجلد المرفقات)',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary,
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
                    'استعادة قاعدة البيانات (صلاحية المالك فقط — مع فحص SHA-256 و integrity_check)',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _restorePathCtrl,
                    decoration: const InputDecoration(
                      labelText: 'مسار ملف النسخة (.db)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _recoveryKeyCtrl,
                    decoration: const InputDecoration(
                      labelText:
                          'مفتاح الاسترداد (Recovery Key) — مطلوب فقط عند الاستعادة من جهاز مختلف',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _busy ? null : _runRestore,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.warningAmber,
                    ),
                    icon: const Icon(Icons.restore_page_outlined),
                    label: const Text('فحص واستعادة النسخة الاحتياطية'),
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
                  Text(
                    'سجل النسخ الاحتياطي (${_history.length})',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  if (_loading)
                    const Center(child: CircularProgressIndicator())
                  else if (_history.isEmpty)
                    const Text(
                      'لم يتم إنشاء نسخ احتياطية بعد.',
                      style: TextStyle(color: AppTheme.textSecondary),
                    )
                  else
                    for (final item in _history)
                      ListTile(
                        leading: Icon(
                          item.status == 'success'
                              ? Icons.check_circle_outline
                              : Icons.warning_amber_rounded,
                          color: item.status == 'success'
                              ? AppTheme.successGreen
                              : AppTheme.warningAmber,
                        ),
                        title: Text('${item.fileName} (${item.triggerType})'),
                        subtitle: Text(
                          '${item.primaryPath}\nالحجم: ${(item.sizeBytes / 1024).toStringAsFixed(1)} KB',
                        ),
                        trailing: TextButton(
                          onPressed: () {
                            setState(() {
                              _restorePathCtrl.text = item.primaryPath;
                            });
                          },
                          child: const Text('اختيار للاستعادة'),
                        ),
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
