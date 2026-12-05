import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/security/native_security_bridge.dart';
import '../../../core/utils/contact_validators.dart';
import '../../blocs/license/license_cubit.dart';

class LicenseActivationScreen extends StatefulWidget {
  const LicenseActivationScreen({super.key, this.bridge});

  final NativeSecurityBridge? bridge;

  @override
  State<LicenseActivationScreen> createState() =>
      _LicenseActivationScreenState();
}

class _LicenseActivationScreenState extends State<LicenseActivationScreen> {
  final _keyCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _orgCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();

  @override
  void dispose() {
    _keyCtrl.dispose();
    _codeCtrl.dispose();
    _orgCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('تفعيل ترخيص SClinic')),
      body: BlocBuilder<LicenseCubit, LicenseState>(
        builder: (ctx, state) {
          return Center(
            child: SizedBox(
              width: 620,
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'الحالة الحالية: ${state.evaluation.status.name}',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          if (state.evaluation.messageAr != null)
                            Text(state.evaluation.messageAr!),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '1) بدء فترة تجريبية مجانية (14 يوماً بدون إنترنت)',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _orgCtrl,
                            decoration: const InputDecoration(labelText: 'اسم العيادة *'),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _emailCtrl,
                            decoration: const InputDecoration(labelText: 'البريد الإلكتروني *'),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _phoneCtrl,
                            decoration: const InputDecoration(labelText: 'الهاتف *'),
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: state.isBusy
                                ? null
                                : () {
                                    if (ContactValidators.validateOrganizationName(
                                                _orgCtrl.text) !=
                                            null ||
                                        ContactValidators.validateEmail(
                                                _emailCtrl.text) !=
                                            null) {
                                      return;
                                    }
                                    ctx
                                        .read<LicenseCubit>()
                                        .startTrialWithProfile(
                                          organizationName: _orgCtrl.text,
                                          email: _emailCtrl.text,
                                          phone: _phoneCtrl.text,
                                          expectedDevices: 1,
                                        );
                                  },
                            child: const Text('بدء التجربة المجانية'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '2) التفعيل اليدوي بكود قصير أو شهادة (.lic)',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _codeCtrl,
                            maxLines: 2,
                            decoration: const InputDecoration(
                              labelText: 'كود التفعيل (SXXXX-... أو SCL1...)',
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            children: [
                              FilledButton(
                                onPressed: state.isBusy
                                    ? null
                                    : () => ctx
                                        .read<LicenseCubit>()
                                        .activateFromCodeOrFileContent(
                                          _codeCtrl.text,
                                        ),
                                child: const Text('تفعيل بالكود'),
                              ),
                              OutlinedButton(
                                onPressed: () => ctx
                                    .read<LicenseCubit>()
                                    .activateOnline(
                                      serverBaseUrl: state.portalBaseUrl,
                                      licenseKey: _keyCtrl.text.trim().isEmpty
                                          ? _codeCtrl.text.trim()
                                          : _keyCtrl.text.trim(),
                                    ),
                                child: const Text('تفعيل أونلاين'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (state.errorMessage != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      state.errorMessage!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ],
                  if (state.successMessage != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      state.successMessage!,
                      style: const TextStyle(color: Colors.green),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
