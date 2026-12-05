import 'dart:async';

import 'answer_machine_reminder_service.dart';

/// Periodic foreground scheduler (every 5 minutes) that dispatches due
/// AnswerMachine appointment and recall reminders while the clinic app runs.
class ReminderSchedulerService {
  ReminderSchedulerService(this._reminderService);

  final AnswerMachineReminderService _reminderService;
  Timer? _timer;
  bool _running = false;

  void start({Duration interval = const Duration(minutes: 5)}) {
    stop();
    _timer = Timer.periodic(interval, (_) => runOnce());
  }

  Future<int> runOnce() async {
    if (_running) return 0;
    _running = true;
    try {
      return await _reminderService.dispatchDueReminders();
    } catch (_) {
      return 0;
    } finally {
      _running = false;
    }
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}
