import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';

import '../../features/habits/data/habit_repository.dart';
import '../../features/tasks/data/task_repository.dart';
import '../db/isar_service.dart';
import 'habit_checkin_service.dart';
import 'habit_customization_service.dart';

/// Runs when a widget button is tapped, even if the app is closed.
///
/// The widget has already redrawn itself by then (it updates its own copy of
/// the data first); this writes the change into the app's database.
@pragma('vm:entry-point')
Future<void> widgetBackgroundCallback(Uri? uri) async {
  if (uri == null) return;
  try {
    await IsarService.instance.init();
    if (uri.host == 'habit') {
      await WidgetSyncService.instance.processPendingHabitToggles();
    } else if (uri.host == 'complete' || uri.path.contains('complete')) {
      await WidgetSyncService.instance.processPendingCompletions();
    }
  } catch (e) {
    debugPrint('widgetBackgroundCallback error: $e');
  }
}

/// Keeps the home-screen widgets in step with the app.
///
/// The app saves raw data (habits with their schedules and streaks, tasks
/// with due times); the Android side works out "Today", "Overdue", the date
/// and the streak at draw time, and redraws itself at midnight and after a
/// clock change. So the widgets never show yesterday, even if the app has not
/// been opened since.
class WidgetSyncService {
  WidgetSyncService._();
  static final instance = WidgetSyncService._();

  static const _providers = [
    'TodayTasksWidgetProvider',
    'HabitsWidgetProvider',
    'HabitsCompactWidgetProvider',
    'NextHabitWidgetProvider',
  ];

  static bool get isSupported {
    if (kIsWeb) return false;
    try {
      // Throws before the binding exists (plain unit tests).
      ServicesBinding.instance;
    } catch (_) {
      return false;
    }
    return defaultTargetPlatform == TargetPlatform.android;
  }

  Future<void>? _running;
  bool _again = false;

  /// Task completions made on the widget while the app was closed.
  Future<void> processPendingCompletions() async {
    if (!isSupported) return;
    try {
      final ids = _decodeList(
              await HomeWidget.getWidgetData<String>('pending_completed_task_ids'))
          .map((e) => (e as num).toInt())
          .toList();
      if (ids.isEmpty) return;
      for (final id in ids) {
        final task = await TaskRepository.instance.getById(id);
        if (task != null && !task.isCompleted) {
          await TaskRepository.instance.toggleComplete(id, silent: true);
        }
      }
      // Cleared after the loop so a crash mid-way retries next launch.
      await HomeWidget.saveWidgetData<String>('pending_completed_task_ids', '[]');
    } catch (e) {
      debugPrint('processPendingCompletions error: $e');
    }
  }

  /// Habit ticks made on the widget, applied in the order they were made.
  Future<void> processPendingHabitToggles() async {
    if (!isSupported) return;
    try {
      final pending = _decodeList(
          await HomeWidget.getWidgetData<String>('pending_habit_toggles'));
      if (pending.isEmpty) return;
      final handled = <String>{};
      for (final raw in pending) {
        if (raw is! Map) continue;
        final uid = raw['uid'] as String? ?? '';
        final day = HabitCheckinService.parseDayKey(raw['day'] as String? ?? '');
        final value = raw['value'] == true;
        handled.add(jsonEncode(raw));
        if (uid.isEmpty || day == null) continue;
        await HabitCheckinService.instance
            .setChecked(day, uid, value, quiet: true);
      }
      // A tap made while this ran stays queued for the next pass.
      final now = _decodeList(
          await HomeWidget.getWidgetData<String>('pending_habit_toggles'));
      final left = now.where((e) => !handled.contains(jsonEncode(e))).toList();
      await HomeWidget.saveWidgetData<String>(
          'pending_habit_toggles', jsonEncode(left));
    } catch (e) {
      debugPrint('processPendingHabitToggles error: $e');
    }
  }

  /// Old name, kept for existing callers.
  Future<void> syncTodayTasks() => syncAll();

  /// Pushes current tasks and habits to every widget. Calls that arrive while
  /// one is running are folded into a single follow-up run.
  Future<void> syncAll() {
    if (!isSupported) return Future.value();
    if (_running != null) {
      // Not the running future: a write made during a sync (a widget tick
      // being applied) calls back in here and must not wait on itself.
      _again = true;
      return Future.value();
    }
    final run = _syncLoop();
    _running = run;
    return run.whenComplete(() => _running = null);
  }

  Future<void> _syncLoop() async {
    do {
      _again = false;
      await _syncOnce();
    } while (_again);
  }

  Future<void> _syncOnce() async {
    try {
      await processPendingCompletions();
      await processPendingHabitToggles();
      await _writeTasks();
      await _writeHabits();
      for (final name in _providers) {
        await HomeWidget.updateWidget(name: name, androidName: name);
      }
    } on MissingPluginException {
      // No home_widget channel (tests, headless).
    } catch (e, stack) {
      debugPrint('WidgetSyncService error: $e\n$stack');
    }
  }

  Future<void> _writeTasks() async {
    final contexts = await TaskRepository.instance.getActiveTaskContexts();
    final items = <Map<String, Object?>>[];
    for (final ctx in contexts) {
      if (ctx.task.isCompleted) continue;
      final due = ctx.dueDate;
      items.add({
        'id': ctx.task.id,
        'title': ctx.task.text.trim(),
        'goalTitle': ctx.goal?.name.trim() ?? ctx.milestone?.title.trim() ?? '',
        'dueMillis': due?.millisecondsSinceEpoch ?? -1,
        'hasTime': due != null && (due.hour != 0 || due.minute != 0),
      });
    }
    await HomeWidget.saveWidgetData<String>('tasks_json', jsonEncode(items));
  }

  Future<void> _writeHabits() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final todayKey = HabitCheckinService.dayKeyFor(today);
    final habits = await HabitRepository.instance.getAll();
    final checkins = HabitCheckinService.instance;
    final checkedToday = await checkins.getCheckedForDate(today);

    final items = <Map<String, Object?>>[];
    for (final h in habits) {
      HabitCustomization custom;
      try {
        custom = await HabitCustomizationService.instance.get(h.uid);
      } catch (_) {
        custom = const HabitCustomization();
      }
      final done = await checkins.checkedDatesForHabit(h.uid);
      items.add({
        'uid': h.uid,
        'label': h.label,
        'color': custom.colorHex.toSigned(32),
        'days': custom.repeatDays,
        // Streak up to yesterday; the widget adds today's tick itself.
        'streakBase': _streakBefore(today, done, custom),
        'lastChecked': checkedToday.contains(h.uid) ? todayKey : '',
      });
    }

    final overall = await checkins.getCurrentStreak();
    final todayComplete = await checkins.isDayComplete(today);
    await HomeWidget.saveWidgetData<String>('habits_json', jsonEncode(items));
    await HomeWidget.saveWidgetData<String>('habits_sync_day', todayKey);
    await HomeWidget.saveWidgetData<int>(
        'habits_overall_base', todayComplete ? overall - 1 : overall);
  }

  /// Consecutive scheduled days ticked, ending yesterday.
  static int _streakBefore(
      DateTime today, Set<DateTime> done, HabitCustomization custom) {
    var streak = 0;
    for (var i = 1; i < 3650; i++) {
      final day = DateTime(today.year, today.month, today.day - i);
      if (!custom.isScheduledForWeekday(day.weekday)) continue;
      if (!done.contains(day)) break;
      streak++;
    }
    return streak;
  }

  static List<dynamic> _decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final v = jsonDecode(raw);
      return v is List ? v : const [];
    } catch (_) {
      return const [];
    }
  }

  /// Handles the app being opened from a widget, now and later.
  Future<void> initLaunchListener(void Function(Uri uri) onUri) async {
    if (!isSupported) return;
    try {
      await HomeWidget.registerInteractivityCallback(widgetBackgroundCallback);
      final initialUri = await HomeWidget.initiallyLaunchedFromHomeWidget();
      if (initialUri != null) onUri(initialUri);
      HomeWidget.widgetClicked.listen((uri) {
        if (uri != null) onUri(uri);
      });
    } catch (e) {
      debugPrint('HomeWidget launch listener error: $e');
    }
  }
}
