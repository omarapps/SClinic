import 'package:flutter/material.dart';

class DatabaseUnlockScreen extends StatefulWidget {
  const DatabaseUnlockScreen({
    super.key,
    required this.onUnlockWithRecoveryKey,
    this.errorMessage,
  });

  final Future<void> Function(String recoveryKey) onUnlockWithRecoveryKey;
  final String? errorMessage;

  @override
  State<DatabaseUnlockScreen> createState() => _DatabaseUnlockScreenState();
}

class _DatabaseUnlockScreenState extends State<DatabaseUnlockScreen> {
  final _keyCtrl = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _keyCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SizedBox(
          width: 460,
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_outline, size: 48, color: Color(0xFF4338CA)),
                  const SizedBox(height: 12),
                  const Text(
                    'قاعدة البيانات المشفرة مقفلة',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'أدخل مفتاح الطوارئ (SCL-REC-...) لفك تشفير قاعدة البيانات على هذا الجهاز.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _keyCtrl,
                    decoration: const InputDecoration(
                      labelText: 'مفتاح الاسترداد (Recovery Key)',
                    ),
                  ),
                  if (widget.errorMessage != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      widget.errorMessage!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _busy
                          ? null
                          : () async {
                              setState(() => _busy = true);
                              try {
                                await widget.onUnlockWithRecoveryKey(
                                  _keyCtrl.text.trim(),
                                );
                              } finally {
                                if (mounted) setState(() => _busy = false);
                              }
                            },
                      child: const Text('فتح قاعدة البيانات'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
