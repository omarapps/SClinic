import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sbs_erp_ui/sbs_erp_ui.dart';

import '../../../core/utils/arabic_labels.dart';
import '../../../data/local/database.dart';
import '../../blocs/auth/session_cubit.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _userCtrl = TextEditingController(text: 'admin');
  final _passCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  User? _selectedPinUser;
  bool _pinMode = false;

  @override
  void initState() {
    super.initState();
    context.read<SessionCubit>().loadUsers();
  }

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = SbsErpTokens.of(context);

    return BlocBuilder<SessionCubit, SessionState>(
      builder: (ctx, state) {
        return SbsLoginLayout(
          appName: 'SClinic',
          appSubtitle: 'Suezat Dental ERP',
          tagline: 'النظام الاحترافي المتكامل لإدارة عيادات الأسنان والحجوزات',
          brandAssetPath: 'assets/images/sclinic_logo.png',
          featureBadges: const [
            SbsLoginFeatureBadge(
              icon: Icons.calendar_month_outlined,
              title: 'تقويم المواعيد وطابور الانتظار',
              subtitle: 'توزيع تلقائي على الأطباء وكراسي الأسنان',
            ),
            SbsLoginFeatureBadge(
              icon: Icons.medical_information_outlined,
              title: 'مخطط الأسنان التشريحي (FDI)',
              subtitle: 'خطط علاجية وملاحظات SOAP وروشتات موقّعة',
            ),
            SbsLoginFeatureBadge(
              icon: Icons.point_of_sale_outlined,
              title: 'خزائن معزولة وتسويات الأطباء',
              subtitle: 'جرد ورديات (Z-Report) وتكامل SBS-Clinic',
            ),
          ],
          formChild: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: tokens.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.local_hospital_rounded,
                      color: tokens.primary,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'تسجيل الدخول للعيادة',
                          style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.bold,
                            color: tokens.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'اختر الدخول بكلمة المرور أو رمز PIN السريع',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('كلمة المرور')),
                  ButtonSegment(value: true, label: Text('دخول سريع PIN')),
                ],
                selected: {_pinMode},
                onSelectionChanged: (s) => setState(() => _pinMode = s.first),
              ),
              const SizedBox(height: 16),
              if (!_pinMode) ...[
                TextField(
                  controller: _userCtrl,
                  decoration: const InputDecoration(
                    labelText: 'اسم المستخدم',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _passCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'كلمة المرور',
                    prefixIcon: Icon(Icons.lock_outline),
                  ),
                  onSubmitted: (_) => _loginCredentials(ctx),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  height: 46,
                  child: FilledButton.icon(
                    onPressed:
                        state.isLoading ? null : () => _loginCredentials(ctx),
                    icon: const Icon(Icons.login),
                    label: Text(
                      state.isLoading ? 'جاري التحقق...' : 'تسجيل الدخول',
                    ),
                  ),
                ),
              ] else ...[
                DropdownButtonFormField<User>(
                  initialValue:
                      _selectedPinUser ?? state.availableUsers.firstOrNull,
                  decoration: const InputDecoration(
                    labelText: 'المستخدم',
                    prefixIcon: Icon(Icons.badge_outlined),
                  ),
                  items: state.availableUsers
                      .map(
                        (u) => DropdownMenuItem(
                          value: u,
                          child: Text(
                            '${u.fullName} (${ArabicLabels.role(u.role)})',
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (u) => setState(() => _selectedPinUser = u),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _pinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'رمز PIN',
                    prefixIcon: Icon(Icons.pin_outlined),
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  height: 46,
                  child: FilledButton.icon(
                    onPressed: state.isLoading
                        ? null
                        : () {
                            final u = _selectedPinUser ??
                                state.availableUsers.firstOrNull;
                            if (u != null) {
                              ctx.read<SessionCubit>().loginWithPin(
                                    userId: u.id,
                                    pin: _pinCtrl.text,
                                  );
                            }
                          },
                    icon: const Icon(Icons.pin),
                    label: const Text('دخول بالـ PIN'),
                  ),
                ),
              ],
              if (state.errorMessage != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.dangerSoftBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: tokens.danger.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    state.errorMessage!,
                    style: TextStyle(
                      color: tokens.danger,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  void _loginCredentials(BuildContext ctx) {
    ctx.read<SessionCubit>().loginWithCredentials(
          username: _userCtrl.text.trim(),
          password: _passCtrl.text,
        );
  }
}
