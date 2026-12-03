import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/services/notification_service.dart';

/// The Sunday-evening "your week in review" reminder. On by default; switch
/// it off in Settings → Reminders.
class WeeklyRecapSettings {
  const WeeklyRecapSettings._();

  static const _key = 'weekly_recap_enabled';

  static bool enabled(SharedPreferences p) => p.getBool(_key) ?? true;

  static Future<void> setEnabled(SharedPreferences p, bool value) async {
    await p.setBool(_key, value);
    await sync(p);
  }

  static Future<void> sync(SharedPreferences p) =>
      NotificationService.instance.scheduleWeeklyRecap(enabled: enabled(p));
}
