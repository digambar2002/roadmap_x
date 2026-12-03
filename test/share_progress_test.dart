import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'package:roadmap_x/core/gamification/progress_engine.dart';
import 'package:roadmap_x/core/services/notification_service.dart';
import 'package:roadmap_x/features/pet/domain/pet_domain.dart';
import 'package:roadmap_x/features/share/domain/progress_stats.dart';
import 'package:roadmap_x/features/share/domain/share_caption.dart';
import 'package:roadmap_x/features/share/presentation/progress_card.dart';

DayActivity day(DateTime d, {int due = 3, int habits = 0, int tasks = 0}) =>
    DayActivity(day: d, habitsDue: due, habitsDone: habits, tasksDone: tasks);

ProgressStats weekStats() {
  // Wednesday 2 Dec 2026: Mon 30 Nov – Sun 6 Dec.
  final today = DateTime(2026, 12, 2);
  final r = ProgressStats.rangeFor(SharePeriod.week, today);
  return ProgressStats(
    period: SharePeriod.week,
    start: r.start,
    end: r.end,
    today: today,
    days: [
      day(DateTime(2026, 11, 30), habits: 3, tasks: 2), // perfect
      day(DateTime(2026, 12, 1), habits: 1), // active
      day(DateTime(2026, 12, 2)), // nothing yet
    ],
    focusMinutes: 75,
    streak: 4,
    topHabits: const [TopHabit('Read', 2), TopHabit('Walk', 1)],
  );
}

final pet = PetState(
  species: PetSpecies.dog,
  name: 'Biscuit',
  needs: const {
    PetNeed.food: 90,
    PetNeed.water: 90,
    PetNeed.fun: 90,
    PetNeed.clean: 90,
  },
  updatedAt: DateTime(2026, 12, 2),
  inventory: const {},
  coinsSpent: 0,
  bonusCoins: 0,
);

void main() {
  group('ranges', () {
    test('a week runs Monday to Sunday', () {
      final r = ProgressStats.rangeFor(SharePeriod.week, DateTime(2026, 12, 2));
      expect(r.start, DateTime(2026, 11, 30));
      expect(r.end, DateTime(2026, 12, 6));
    });

    test('Sunday still belongs to the week that started on Monday', () {
      final r = ProgressStats.rangeFor(SharePeriod.week, DateTime(2026, 12, 6));
      expect(r.start, DateTime(2026, 11, 30));
    });

    test('a month is the calendar month, leap years included', () {
      final feb =
          ProgressStats.rangeFor(SharePeriod.month, DateTime(2028, 2, 10));
      expect(feb.start, DateTime(2028, 2, 1));
      expect(feb.end, DateTime(2028, 2, 29));
      final dec =
          ProgressStats.rangeFor(SharePeriod.month, DateTime(2026, 12, 31));
      expect(dec.end, DateTime(2026, 12, 31));
    });

    test('a day is just today', () {
      final r = ProgressStats.rangeFor(
          SharePeriod.day, DateTime(2026, 12, 2, 23, 59));
      expect(r.start, DateTime(2026, 12, 2));
      expect(r.end, DateTime(2026, 12, 2));
    });
  });

  group('totals', () {
    test('adds up the days so far', () {
      final s = weekStats();
      expect(s.habitsDone, 4);
      expect(s.tasksDone, 2);
      expect(s.perfectDays, 1);
      expect(s.activeDays, 2);
      expect(s.totalDays, 7);
      expect(s.on(DateTime(2026, 12, 1))!.habitsDone, 1);
      expect(s.on(DateTime(2026, 12, 5)), isNull, reason: 'still to come');
      expect(s.isEmpty, isFalse);
    });
  });

  group('caption', () {
    test('counts only by default', () {
      final text = shareCaption(weekStats(), pet: pet);
      expect(text, contains('My week: 2/7 days active'));
      expect(text, contains('4 habits ✅'));
      expect(text, contains('2 tasks done'));
      expect(text, contains('1h 15m focused'));
      expect(text, contains('Day 4 of my streak 🔥'));
      expect(text, contains('Biscuit 🐶'));
      expect(text, contains('#habits'));
      expect(text, isNot(contains('Read')), reason: 'habit names are private');
    });

    test('adds habit names only when asked', () {
      final text = shareCaption(weekStats(), pet: pet, showHabitNames: true);
      expect(text, contains('Top habits: Read, Walk'));
    });
  });

  test('the weekly recap lands on the next Sunday at 19:00', () {
    tzdata.initializeTimeZones();
    final loc = tz.getLocation('Asia/Kolkata');
    // Wednesday → that Sunday.
    expect(
      NotificationService.nextWeeklyRecap(tz.TZDateTime(loc, 2026, 12, 2, 10)),
      tz.TZDateTime(loc, 2026, 12, 6, 19),
    );
    // Sunday before 19:00 → today; after → next week.
    expect(
      NotificationService.nextWeeklyRecap(tz.TZDateTime(loc, 2026, 12, 6, 18)),
      tz.TZDateTime(loc, 2026, 12, 6, 19),
    );
    expect(
      NotificationService.nextWeeklyRecap(tz.TZDateTime(loc, 2026, 12, 6, 20)),
      tz.TZDateTime(loc, 2026, 12, 13, 19),
    );
  });

  group('card', () {
    Future<void> pump(WidgetTester tester, Widget card) async {
      tester.view.physicalSize = const Size(400, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Material(child: Center(child: card)),
      ));
      await tester.pump();
    }

    for (final format in ShareFormat.values) {
      for (final period in SharePeriod.values) {
        testWidgets('${period.name} ${format.name} renders without overflow',
            (tester) async {
          final w = weekStats();
          final r = ProgressStats.rangeFor(period, w.today);
          final stats = ProgressStats(
            period: period,
            start: r.start,
            end: r.end,
            today: w.today,
            days: period == SharePeriod.day ? [w.days.first] : w.days,
            focusMinutes: w.focusMinutes,
            streak: w.streak,
            topHabits: w.topHabits,
          );
          for (final names in [false, true]) {
            await pump(
              tester,
              ProgressCard(
                stats: stats,
                format: format,
                pet: pet,
                userName: 'Dee',
                showHabitNames: names,
              ),
            );
            expect(tester.takeException(), isNull);
          }
          expect(find.textContaining('Biscuit'), findsWidgets);
        });
      }
    }

    testWidgets('habit names stay off the card unless switched on',
        (tester) async {
      await pump(
        tester,
        ProgressCard(stats: weekStats(), format: ShareFormat.story, pet: pet),
      );
      expect(find.text('Read'), findsNothing);
      await pump(
        tester,
        ProgressCard(
          stats: weekStats(),
          format: ShareFormat.story,
          pet: pet,
          showHabitNames: true,
        ),
      );
      expect(find.text('Read'), findsOneWidget);
    });
  });
}
