import 'package:isar_community/isar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../db/isar_service.dart';
import '../models/models.dart';
import '../services/habit_checkin_service.dart';
import '../services/habit_customization_service.dart';
import '../services/notification_service.dart';
import '../../features/pet/data/pet_repository.dart';
import '../../features/pet/domain/pet_domain.dart';
import 'progress_engine.dart';
import '../../features/focus/data/focus_sessions.dart';
import '../../features/share/domain/progress_stats.dart';

/// Everything the Today card and the Me tab show about progress.
class GameSnapshot {
  const GameSnapshot({
    required this.level,
    required this.today,
    required this.recentDays,
    this.focusMinutesToday = 0,
  });

  /// Minutes of finished focus sessions today; they earn XP too.
  final int focusMinutesToday;

  final LevelInfo level;

  /// Today so far. Open tasks are added by the provider, which already
  /// watches them.
  final DayActivity today;

  /// The last seven finished days, oldest first.
  final List<DayActivity> recentDays;
}

/// Reads history from the database and runs it through the engine.
class GamificationService {
  GamificationService._();
  static final GamificationService instance = GamificationService._();

  Isar get _db => IsarService.instance.db;

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  Future<GameSnapshot> load({DateTime? now}) async {
    final today = _day(now ?? DateTime.now());

    final h = await _loadHistory();
    final checkedByDay = h.checkedByDay;
    final tasksDoneByDay = h.tasksDoneByDay;
    final tasks = h.tasks;
    final tasksDone = h.tasksDone;
    final activityOn = h.activityOn;

    // ── XP over all history ────────────────────────────────
    final activeDays = <String>{...checkedByDay.keys, ...tasksDoneByDay.keys};
    var perfectDays = 0;
    for (final key in activeDays) {
      final day = HabitCheckinService.parseDayKey(key);
      if (day == null || day.isAfter(today)) continue;
      if (activityOn(_day(day)).isPerfect) perfectDays++;
    }
    final habitTicks =
        checkedByDay.values.fold<int>(0, (sum, set) => sum + set.length);

    // A milestone is done when it has tasks and all are complete; a goal
    // when all of its milestones are.
    final milestones =
        await _db.milestones.filter().deletedAtIsNull().findAll();
    final tasksByMilestone = <String, List<Task>>{};
    for (final t in tasks) {
      tasksByMilestone.putIfAbsent(t.milestoneUid, () => []).add(t);
    }
    final doneMilestones = <String>{};
    final milestonesByGoal = <String, List<Milestone>>{};
    for (final m in milestones) {
      milestonesByGoal.putIfAbsent(m.goalUid, () => []).add(m);
      final ts = tasksByMilestone[m.uid] ?? const <Task>[];
      if (ts.isNotEmpty && ts.every((t) => t.isCompleted)) {
        doneMilestones.add(m.uid);
      }
    }
    final goalsDone = milestonesByGoal.values
        .where((ms) =>
            ms.isNotEmpty && ms.every((m) => doneMilestones.contains(m.uid)))
        .length;

    final xp = computeXp(
      habitTicks: habitTicks,
      tasksDone: tasksDone,
      perfectDays: perfectDays,
      milestonesDone: doneMilestones.length,
      goalsDone: goalsDone,
      focusMinutes: await FocusSessions.instance.totalMinutes(),
    );

    final recent = <DayActivity>[
      for (var i = 7; i >= 1; i--)
        activityOn(DateTime(today.year, today.month, today.day - i)),
    ];

    return GameSnapshot(
      level: levelFor(xp),
      today: activityOn(today),
      focusMinutesToday: await FocusSessions.instance.minutesOn(today),
      recentDays: recent,
    );
  }

  /// Habits, check-ins and completed tasks, plus a way to read any day's
  /// activity from them.
  Future<_History> _loadHistory() async {
    final habits = await _db.habits.filter().deletedAtIsNull().findAll();
    final meta = <String, HabitCustomization>{};
    for (final h in habits) {
      try {
        meta[h.uid] = await HabitCustomizationService.instance.get(h.uid);
      } catch (_) {
        meta[h.uid] = const HabitCustomization();
      }
    }
    final habitUids = {for (final h in habits) h.uid};

    final checkins = await _db.habitCheckins
        .filter()
        .deletedAtIsNull()
        .isCheckedEqualTo(true)
        .findAll();
    final checkedByDay = <String, Set<String>>{};
    for (final c in checkins) {
      if (!habitUids.contains(c.habitUid)) continue;
      checkedByDay.putIfAbsent(c.dayKey, () => <String>{}).add(c.habitUid);
    }

    final tasks = await _db.tasks.filter().deletedAtIsNull().findAll();
    final tasksDoneByDay = <String, int>{};
    var tasksDone = 0;
    for (final t in tasks) {
      if (!t.isCompleted) continue;
      tasksDone++;
      final at = t.completedAt;
      if (at == null) continue;
      final key = HabitCheckinService.dayKeyFor(at);
      tasksDoneByDay[key] = (tasksDoneByDay[key] ?? 0) + 1;
    }

    DayActivity activityOn(DateTime day) {
      final key = HabitCheckinService.dayKeyFor(day);
      final due = habits
          .where((h) =>
              !_day(h.createdAt).isAfter(day) &&
              (meta[h.uid] ?? const HabitCustomization())
                  .isScheduledForWeekday(day.weekday))
          .map((h) => h.uid)
          .toSet();
      final checked = checkedByDay[key] ?? const <String>{};
      return DayActivity(
        day: day,
        habitsDue: due.length,
        habitsDone: checked.intersection(due).length,
        tasksDone: tasksDoneByDay[key] ?? 0,
      );
    }

    return _History(
      habits: habits,
      checkedByDay: checkedByDay,
      tasksDoneByDay: tasksDoneByDay,
      tasks: tasks,
      tasksDone: tasksDone,
      activityOn: activityOn,
    );
  }

  /// Progress for today, this week or this month, for the share card.
  Future<ProgressStats> progressFor(SharePeriod period, {DateTime? now}) async {
    final today = _day(now ?? DateTime.now());
    final range = ProgressStats.rangeFor(period, today);
    final h = await _loadHistory();

    final last = range.end.isAfter(today) ? today : range.end;
    final days = <DayActivity>[
      for (var d = range.start;
          !d.isAfter(last);
          d = DateTime(d.year, d.month, d.day + 1))
        h.activityOn(d),
    ];

    final keys = {for (final d in days) HabitCheckinService.dayKeyFor(d.day)};
    final counts = <String, int>{};
    for (final entry in h.checkedByDay.entries) {
      if (!keys.contains(entry.key)) continue;
      for (final uid in entry.value) {
        counts[uid] = (counts[uid] ?? 0) + 1;
      }
    }
    final labels = {for (final habit in h.habits) habit.uid: habit.label};
    final top = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final rangeEnd = DateTime(last.year, last.month, last.day + 1);
    final focus = (await FocusSessions.instance.history())
        .where(
            (f) => !f.start.isBefore(range.start) && f.start.isBefore(rangeEnd))
        .fold<int>(0, (sum, f) => sum + f.minutes);

    return ProgressStats(
      period: period,
      start: range.start,
      end: range.end,
      today: today,
      days: days,
      focusMinutes: focus,
      streak: await HabitCheckinService.instance.getCurrentStreak(),
      topHabits: [
        for (final e in top.take(3))
          if (labels[e.key] != null) TopHabit(labels[e.key]!, e.value),
      ],
    );
  }

  static const remindersKey = 'companion_reminders_enabled';

  /// Plans the reminder for when the pet will next run low on something,
  /// moved into waking hours. No pet, no reminder.
  Future<void> syncNudge({DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(remindersKey) ?? true;
    final pet = await PetRepository.instance.load();
    if (pet == null || !enabled) {
      await NotificationService.instance.cancelCompanionNudge();
      return;
    }
    final current = now ?? DateTime.now();
    final next = pet.decayed(current).nextLow();
    await NotificationService.instance.scheduleCompanionNudge(
      at: nudgeTime(next.at, current),
      name: pet.name,
      complaint: next.need.complaint,
    );
  }

  /// Keeps reminders between 9:00 and 21:00, and at least a minute out.
  /// A pet that is already low is reminded about at 20:00 (or tomorrow
  /// morning if that has passed).
  static DateTime nudgeTime(DateTime lowAt, DateTime now) {
    var at = lowAt;
    if (!at.isAfter(now)) at = DateTime(now.year, now.month, now.day, 20);
    if (!at.isAfter(now.add(const Duration(minutes: 1)))) {
      at = DateTime(now.year, now.month, now.day + 1, 9);
    }
    if (at.hour < 9) at = DateTime(at.year, at.month, at.day, 9);
    if (at.hour >= 21) at = DateTime(at.year, at.month, at.day + 1, 9);
    return at;
  }

  /// True when anything has been ticked or completed today. Used to decide
  /// whether tonight's companion nudge is still needed.
  Future<bool> anythingDoneToday() async {
    final today = _day(DateTime.now());
    final key = HabitCheckinService.dayKeyFor(today);
    final checkin = await _db.habitCheckins
        .filter()
        .dayKeyEqualTo(key)
        .deletedAtIsNull()
        .isCheckedEqualTo(true)
        .findFirst();
    if (checkin != null) return true;
    final task = await _db.tasks
        .filter()
        .deletedAtIsNull()
        .isCompletedEqualTo(true)
        .completedAtGreaterThan(today, include: true)
        .findFirst();
    return task != null;
  }
}

class _History {
  const _History({
    required this.habits,
    required this.checkedByDay,
    required this.tasksDoneByDay,
    required this.tasks,
    required this.tasksDone,
    required this.activityOn,
  });

  final List<Habit> habits;
  final Map<String, Set<String>> checkedByDay;
  final Map<String, int> tasksDoneByDay;
  final List<Task> tasks;
  final int tasksDone;
  final DayActivity Function(DateTime day) activityOn;
}
