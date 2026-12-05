import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/utils/arabic_labels.dart';
import '../../../data/local/database.dart';
import '../../blocs/auth/session_cubit.dart';
import '../../theme/app_theme.dart';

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
    return Scaffold(
      body: BlocBuilder<SessionCubit, SessionState>(
        builder: (ctx, state) {
          return Center(
            child: SizedBox(
              width: 440,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.local_hospital_rounded,
                        size: 48,
                        color: AppTheme.primaryTeal,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'SClinic — نظام إدارة عيادات الأسنان',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 16),
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: false, label: Text('كلمة المرور')),
                          ButtonSegment(value: true, label: Text('دخول سريع PIN')),
                        ],
                        selected: {_pinMode},
                        onSelectionChanged: (s) =>
                            setState(() => _pinMode = s.first),
                      ),
                      const SizedBox(height: 16),
                      if (!_pinMode) ...[
                        TextField(
                          controller: _userCtrl,
                          decoration: const InputDecoration(labelText: 'اسم المستخدم'),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _passCtrl,
                          obscureText: true,
                          decoration: const InputDecoration(labelText: 'كلمة المرور'),
                          onSubmitted: (_) => _loginCredentials(ctx),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: state.isLoading
                                ? null
                                : () => _loginCredentials(ctx),
                            child: const Text('تسجيل الدخول'),
                          ),
                        ),
                      ] else ...[
                        DropdownButtonFormField<User>(
                          initialValue: _selectedPinUser ??
                              state.availableUsers.firstOrNull,
                          decoration: const InputDecoration(labelText: 'المستخدم'),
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
                        const SizedBox(height: 10),
                        TextField(
                          controller: _pinCtrl,
                          obscureText: true,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'رمز PIN'),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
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
                            child: const Text('دخول بالـ PIN'),
                          ),
                        ),
                      ],
                      if (state.errorMessage != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          state.errorMessage!,
                          style: const TextStyle(color: Colors.red),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _loginCredentials(BuildContext ctx) {
    ctx.read<SessionCubit>().loginWithCredentials(
          username: _userCtrl.text,
          password: _passCtrl.text,
        );
  }
}
