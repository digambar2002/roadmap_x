import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../../features/tasks/data/task_repository.dart';
import '../gamification/gamification_service.dart';
import '../sync/sync_service.dart';
import '../utils/prefs_utils.dart';
import 'notification_service.dart';
import 'widget_sync_service.dart';

/// Single fan-out point for "the user just changed something".
///
/// Repositories call this from ~30 sites instead of each one remembering to
/// push sync, refresh the home-screen widget and reschedule due alerts. One
/// call, every subscriber.
class LocalChanges {
  LocalChanges._();
  static final LocalChanges instance = LocalChanges._();

  Timer? _dueTimer;

  Future<void> notify() async {
    SyncService.instance.schedulePush();
    await WidgetSyncService.instance.syncTodayTasks();
    _scheduleTaskDueResync();
  }

  /// Task due alerts used to be rebuilt only on launch/resume, so a deleted
  /// or completed task kept its alarm and a new due date got none until then.
  void _scheduleTaskDueResync() {
    _dueTimer?.cancel();
    _dueTimer = Timer(const Duration(seconds: 2), () async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final enabled = PrefsUtils.readBool(
          prefs,
          'task_due_notifications_enabled',
          fallback: true,
        );
        final tasks = await TaskRepository.instance.getAll();
        await NotificationService.instance.syncTaskDueNotifications(
          tasks,
          enabled: enabled,
          reminderHour: prefs.getInt('daily_reminder_hour') ?? 9,
          reminderMinute: prefs.getInt('daily_reminder_minute') ?? 0,
        );
        // Ticking the first thing today cancels tonight's companion nudge.
        await GamificationService.instance.syncNudge();
      } catch (_) {
        // Notifications are best-effort; the next launch re-syncs anyway.
      }
    });
  }
}
