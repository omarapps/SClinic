import 'dart:convert';

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../core/security/role_permission_service.dart';
import '../../../core/security/secret_hasher.dart';
import '../../../core/utils/arabic_labels.dart';
import '../../../core/utils/auto_code_generator.dart';
import '../../../data/local/daos/clinic_setup_dao.dart';
import '../../../data/local/daos/treasury_dao.dart';
import '../../../data/local/database.dart';
import '../../../domain/enums/sclinic_enums.dart';
import '../../../domain/registry/medical_specialty_registry.dart';
import '../../theme/app_theme.dart';

class UsersCashboxesScreen extends StatefulWidget {
  const UsersCashboxesScreen({
    super.key,
    required this.treasuryDao,
    required this.setupDao,
  });

  final TreasuryDao treasuryDao;
  final ClinicSetupDao setupDao;

  @override
  State<UsersCashboxesScreen> createState() => _UsersCashboxesScreenState();
}

class _UsersCashboxesScreenState extends State<UsersCashboxesScreen> {
  static const _uuid = Uuid();
  List<User> _users = const [];
  List<Cashbox> _cashboxes = const [];
  List<Provider> _providers = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final users = await widget.treasuryDao.listUsers();
    final boxes = await widget.treasuryDao.listCashboxes();
    final provs = await widget.setupDao.listActiveProviders();
    if (!mounted) return;
    setState(() {
      _users = users;
      _cashboxes = boxes;
      _providers = provs;
      _loading = false;
    });
  }

  Future<void> _showCreateUserDialog() async {
    final fullNameCtrl = TextEditingController();
    final usernameCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    var role = UserRole.receptionist;
    int? cashboxId = _cashboxes.isNotEmpty ? _cashboxes.first.id : null;
    int? linkedProviderId;
    var restrictScope = false;
    final selectedSpecialties = <String>{};
    final selectedSubModules = <String>{};

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('إضافة مستخدم جديد'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: fullNameCtrl,
                    decoration: const InputDecoration(labelText: 'الاسم الكامل'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: usernameCtrl,
                    decoration: const InputDecoration(labelText: 'اسم الدخول'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: passwordCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'كلمة المرور'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: pinCtrl,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'رمز PIN السريع'),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<UserRole>(
                    initialValue: role,
                    decoration: const InputDecoration(labelText: 'الدور الوظيفي'),
                    items: UserRole.values
                        .map(
                          (r) => DropdownMenuItem(
                            value: r,
                            child: Text(ArabicLabels.role(r.dbValue)),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setDlg(() => role = v);
                    },
                  ),
                  if (role == UserRole.receptionist ||
                      role == UserRole.cashier ||
                      role == UserRole.accountant ||
                      role == UserRole.owner) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<int?>(
                      initialValue: cashboxId,
                      decoration: const InputDecoration(labelText: 'الخزينة المخصصة'),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('بدون خزينة')),
                        for (final c in _cashboxes)
                          DropdownMenuItem(value: c.id, child: Text(c.name)),
                      ],
                      onChanged: (v) => setDlg(() => cashboxId = v),
                    ),
                  ],
                  if (role == UserRole.doctor) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<int?>(
                      initialValue: linkedProviderId,
                      decoration: const InputDecoration(labelText: 'ربط بحساب طبيب'),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('غير مربوط')),
                        for (final p in _providers)
                          DropdownMenuItem(value: p.id, child: Text(p.nameAr)),
                      ],
                      onChanged: (v) => setDlg(() => linkedProviderId = v),
                    ),
                  ],
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('تقييد ظهور التخصصات والأقسام'),
                    subtitle: const Text('إذا كان مفعلاً يرى المستخدم التخصصات/الأقسام المحددة فقط'),
                    value: restrictScope,
                    onChanged: (v) => setDlg(() => restrictScope = v),
                  ),
                  if (restrictScope) ...[
                    const Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        'التخصصات المصرح بها:',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final sp in MedicalSpecialtyRegistry.specialties)
                          FilterChip(
                            label: Text(sp.labelAr, style: const TextStyle(fontSize: 12)),
                            selected: selectedSpecialties.contains(sp.key),
                            onSelected: (sel) => setDlg(() {
                              if (sel) {
                                selectedSpecialties.add(sp.key);
                              } else {
                                selectedSpecialties.remove(sp.key);
                              }
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        'الأقسام المساندة المصرح بها:',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final sub in MedicalSpecialtyRegistry.subModules)
                          FilterChip(
                            label: Text(sub.labelAr, style: const TextStyle(fontSize: 12)),
                            selected: selectedSubModules.contains(sub.key),
                            onSelected: (sel) => setDlg(() {
                              if (sel) {
                                selectedSubModules.add(sub.key);
                              } else {
                                selectedSubModules.remove(sub.key);
                              }
                            }),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                if (usernameCtrl.text.trim().isEmpty ||
                    fullNameCtrl.text.trim().isEmpty ||
                    passwordCtrl.text.isEmpty) {
                  return;
                }
                await widget.treasuryDao.insertUser(
                  UsersCompanion.insert(
                    uuid: _uuid.v4(),
                    username: usernameCtrl.text.trim(),
                    fullName: fullNameCtrl.text.trim(),
                    passwordHash: SecretHasher.hashSecret(passwordCtrl.text),
                    pinHash: SecretHasher.hashSecret(
                      pinCtrl.text.trim().isEmpty ? '1234' : pinCtrl.text.trim(),
                    ),
                    role: role.dbValue,
                    assignedCashboxId: Value(cashboxId),
                    linkedProviderId: Value(linkedProviderId),
                    allowedSpecialtiesJson: Value(
                      restrictScope ? jsonEncode(selectedSpecialties.toList()) : null,
                    ),
                    allowedSubmodulesJson: Value(
                      restrictScope ? jsonEncode(selectedSubModules.toList()) : null,
                    ),
                    permissionsJson:
                        const Value(RolePermissionService.defaultPermissionsJson),
                  ),
                );
                if (ctx.mounted) Navigator.of(ctx).pop();
                await _load();
              },
              child: const Text('إنشاء المستخدم'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showEditScopeDialog(User u) async {
    final initialSpecs = MedicalSpecialtyRegistry.parseNullableScopeSet(
      u.allowedSpecialtiesJson,
    );
    final initialSubs = MedicalSpecialtyRegistry.parseNullableScopeSet(
      u.allowedSubmodulesJson,
    );
    var restrictScope = initialSpecs != null || initialSubs != null;
    final selectedSpecs = <String>{...?initialSpecs};
    final selectedSubs = <String>{...?initialSubs};

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text('نطاق ظهور ${u.fullName}'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('تخصيص التخصصات والأقسام'),
                    subtitle: const Text('إيقافه يمنح الوصول لكل تخصصات المنشأة حسب الدور'),
                    value: restrictScope,
                    onChanged: (v) => setDlg(() => restrictScope = v),
                  ),
                  if (restrictScope) ...[
                    const Text('التخصصات:', style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final sp in MedicalSpecialtyRegistry.specialties)
                          FilterChip(
                            label: Text(sp.labelAr),
                            selected: selectedSpecs.contains(sp.key),
                            onSelected: (sel) => setDlg(() {
                              if (sel) {
                                selectedSpecs.add(sp.key);
                              } else {
                                selectedSpecs.remove(sp.key);
                              }
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const Text('الأقسام:', style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final sub in MedicalSpecialtyRegistry.subModules)
                          FilterChip(
                            label: Text(sub.labelAr),
                            selected: selectedSubs.contains(sub.key),
                            onSelected: (sel) => setDlg(() {
                              if (sel) {
                                selectedSubs.add(sub.key);
                              } else {
                                selectedSubs.remove(sub.key);
                              }
                            }),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                await widget.treasuryDao.updateUser(
                  u.id,
                  UsersCompanion(
                    allowedSpecialtiesJson: Value(
                      restrictScope ? jsonEncode(selectedSpecs.toList()) : null,
                    ),
                    allowedSubmodulesJson: Value(
                      restrictScope ? jsonEncode(selectedSubs.toList()) : null,
                    ),
                  ),
                );
                if (ctx.mounted) Navigator.of(ctx).pop();
                await _load();
              },
              child: const Text('حفظ النطاق'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showCreateCashboxDialog() async {
    final nameCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إضافة خزينة جديدة'),
        content: TextField(
          controller: nameCtrl,
          decoration: const InputDecoration(labelText: 'اسم الخزينة'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
            FilledButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                await widget.treasuryDao.insertCashbox(
                  CashboxesCompanion.insert(
                    uuid: _uuid.v4(),
                    code: AutoCodeGenerator.cashboxCode(),
                    name: nameCtrl.text.trim(),
                  ),
                );
              if (ctx.mounted) Navigator.of(ctx).pop();
              await _load();
            },
            child: const Text('إضافة'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                Row(
                  children: [
                    const Icon(Icons.manage_accounts_outlined,
                        size: 26, color: AppTheme.primaryIndigo),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'إدارة المستخدمين والخزائن',
                        style: TextStyle(
                            fontSize: 20, fontWeight: FontWeight.bold),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _showCreateCashboxDialog,
                      icon: const Icon(Icons.point_of_sale),
                      label: const Text('خزينة جديدة'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: _showCreateUserDialog,
                      icon: const Icon(Icons.person_add_alt_1),
                      label: const Text('مستخدم جديد'),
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
                        Text(
                          'المستخدمون (${_users.length})',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        for (final u in _users)
                          ListTile(
                            leading: CircleAvatar(
                              backgroundColor:
                                  AppTheme.primaryIndigo.withValues(alpha: 0.12),
                              child: Text(u.fullName.characters.first),
                            ),
                            title: Text('${u.fullName} (@${u.username})'),
                            subtitle: Text(
                              'الدور: ${ArabicLabels.role(u.role)}'
                              '${u.assignedCashboxId != null ? ' • خزينة #${u.assignedCashboxId}' : ''}',
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'تعديل نطاق التخصصات والأقسام',
                                  icon: const Icon(Icons.tune_outlined),
                                  onPressed: () => _showEditScopeDialog(u),
                                ),
                                Switch(
                                  value: u.isActive,
                                  onChanged: u.username == 'admin'
                                      ? null
                                      : (val) async {
                                          await widget.treasuryDao.updateUser(
                                            u.id,
                                            UsersCompanion(isActive: Value(val)),
                                          );
                                          await _load();
                                        },
                                ),
                              ],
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
                        Text(
                          'الخزائن (${_cashboxes.length})',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        for (final c in _cashboxes)
                          ListTile(
                            leading: const Icon(
                              Icons.account_balance_wallet_outlined,
                              color: AppTheme.primaryIndigo,
                            ),
                            title: Text('${c.name} (${c.code})'),
                            trailing: Text(
                              ArabicLabels.egp(c.currentBalanceMinor),
                              style: const TextStyle(fontWeight: FontWeight.bold),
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
