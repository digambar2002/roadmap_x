import '../../../core/gamification/progress_engine.dart';

/// The span a share card covers.
enum SharePeriod { day, week, month }

extension SharePeriodLabel on SharePeriod {
  String get label => switch (this) {
        SharePeriod.day => 'Today',
        SharePeriod.week => 'This week',
        SharePeriod.month => 'This month',
      };
}

/// A habit and how many times it was ticked in the period.
class TopHabit {
  const TopHabit(this.label, this.count);
  final String label;
  final int count;
}

/// Everything a progress card shows for one period. Pure data: the numbers
/// are derived from [days], so they can be tested without a database.
class ProgressStats {
  const ProgressStats({
    required this.period,
    required this.start,
    required this.end,
    required this.today,
    required this.days,
    required this.focusMinutes,
    required this.streak,
    this.topHabits = const [],
  });

  final SharePeriod period;

  /// First and last day of the period. [end] may be in the future (the rest
  /// of this week or month); [days] stops at [today].
  final DateTime start;
  final DateTime end;
  final DateTime today;

  /// One entry per day from [start] to today (or [end] if earlier).
  final List<DayActivity> days;

  final int focusMinutes;

  /// The current habit streak, as shown on Home.
  final int streak;

  /// Most-ticked habits in the period, best first. Only shown when the user
  /// opts in: habit names can be personal.
  final List<TopHabit> topHabits;

  int get habitsDone => days.fold(0, (sum, d) => sum + d.habitsDone);
  int get habitsDue => days.fold(0, (sum, d) => sum + d.habitsDue);
  int get tasksDone => days.fold(0, (sum, d) => sum + d.tasksDone);
  int get perfectDays => days.where((d) => d.isPerfect).length;
  int get activeDays => days.where((d) => d.anyDone).length;

  /// Days in the whole period, including ones still to come.
  int get totalDays => end.difference(start).inDays + 1;

  /// Activity for a calendar day in the period, or null if it is still to
  /// come.
  DayActivity? on(DateTime day) {
    for (final d in days) {
      if (d.day.year == day.year &&
          d.day.month == day.month &&
          d.day.day == day.day) {
        return d;
      }
    }
    return null;
  }

  bool get isEmpty => habitsDone == 0 && tasksDone == 0 && focusMinutes == 0;

  /// The period containing [now]: today, Monday–Sunday, or the calendar
  /// month.
  static ({DateTime start, DateTime end}) rangeFor(
      SharePeriod period, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    return switch (period) {
      SharePeriod.day => (start: today, end: today),
      SharePeriod.week => (
          start: DateTime(
              today.year, today.month, today.day - (today.weekday - 1)),
          end: DateTime(
              today.year, today.month, today.day + (7 - today.weekday)),
        ),
      SharePeriod.month => (
          start: DateTime(today.year, today.month, 1),
          end: DateTime(today.year, today.month + 1, 0),
        ),
    };
  }
}
