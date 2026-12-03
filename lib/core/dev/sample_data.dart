import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../../features/focus/data/focus_sessions.dart';
import '../../features/goals/data/goal_repository.dart';
import '../../features/habits/data/habit_repository.dart';
import '../../features/milestones/data/milestone_repository.dart';
import '../../features/pet/data/pet_repository.dart';
import '../../features/pet/domain/pet_domain.dart';
import '../../features/schedule/data/schedule_repository.dart';
import '../../features/tasks/data/task_repository.dart';
import '../db/isar_service.dart';
import '../models/models.dart';
import '../services/habit_checkin_service.dart';

/// Fills a fresh install with realistic demo data: goals with milestones and
/// tasks, six weeks of habit history, focus sessions, a schedule and a pet.
///
/// Only runs in builds made with `--dart-define=SEED_SAMPLE_DATA=true`, and
/// only once per install. Never part of a normal build.
class SampleData {
  const SampleData._();

  static const enabled = bool.fromEnvironment('SEED_SAMPLE_DATA');
  static const _doneKey = 'sample_data_seeded';

  static Future<void> seedIfRequested(SharedPreferences prefs) async {
    if (!enabled || prefs.getBool(_doneKey) == true) return;
    await _seed(prefs);
    await prefs.setBool(_doneKey, true);
  }

  static Future<void> _seed(SharedPreferences prefs) async {
    final db = IsarService.instance.db;
    final rnd = Random(7);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    DateTime day(int offset) => today.add(Duration(days: offset));

    if ((prefs.getString('user_name') ?? 'there') == 'there') {
      await prefs.setString('user_name', 'Alex');
    }

    // ── Goals, milestones, tasks ──────────────────────────
    // (title, done days ago or null, due offset or null, priority)
    final plan = <({
      String name,
      String emoji,
      int color,
      int targetDays,
      int priority,
      String description,
      List<
          ({
            String title,
            String theme,
            List<(String, int?, int?, int)> tasks
          })> milestones,
    })>[
      (
        name: 'Run a half marathon',
        emoji: '🏃',
        color: 0xFF22A55B,
        targetDays: 75,
        priority: GoalPriority.focus,
        description: 'Finish 21 km under 2 hours at the city run.',
        milestones: [
          (
            title: 'Build the base',
            theme: 'Easy miles, 3 runs a week',
            tasks: [
              ('Buy proper running shoes', 30, null, 1),
              ('Run 5 km without stopping', 21, null, 0),
              ('Three runs in one week', 12, null, 0),
              ('Run 8 km easy', 3, null, 0),
            ],
          ),
          (
            title: 'Long runs',
            theme: 'Add 1 km every weekend',
            tasks: [
              ('Long run: 10 km', null, 0, 1),
              ('Plan a 12 km route', null, 2, 0),
              ('Long run: 12 km', null, 6, 0),
              ('Try an energy gel on a long run', null, 9, 0),
            ],
          ),
          (
            title: 'Race prep',
            theme: 'Taper and logistics',
            tasks: [
              ('Register for the race', null, -2, 2),
              ('Book physio check-up', null, 20, 0),
            ],
          ),
        ],
      ),
      (
        name: 'Launch my portfolio site',
        emoji: '💻',
        color: 0xFF472BE6,
        targetDays: 30,
        priority: GoalPriority.focus,
        description: 'A simple site with 4 case studies and a contact form.',
        milestones: [
          (
            title: 'Design',
            theme: 'Look and structure',
            tasks: [
              ('Collect 5 sites I like', 18, null, 0),
              ('Sketch the home page', 14, null, 0),
              ('Pick fonts and colours', 10, null, 0),
            ],
          ),
          (
            title: 'Build',
            theme: 'Code it',
            tasks: [
              ('Set up the project and hosting', 6, null, 0),
              ('Build the home page', 2, null, 1),
              ('Write case study #1', null, 0, 1),
              ('Write case study #2', null, 3, 0),
              ('Add the contact form', null, 5, 0),
            ],
          ),
          (
            title: 'Launch',
            theme: 'Go live',
            tasks: [
              ('Buy the domain', null, -1, 1),
              ('Share it on LinkedIn', null, 25, 0),
            ],
          ),
        ],
      ),
      (
        name: 'Learn Spanish basics',
        emoji: '🇪🇸',
        color: 0xFFE08A00,
        targetDays: 120,
        priority: GoalPriority.active,
        description: 'Hold a 5-minute conversation by the summer trip.',
        milestones: [
          (
            title: 'First 500 words',
            theme: 'Daily vocabulary',
            tasks: [
              ('Finish Unit 1 on the app', 25, null, 0),
              ('Finish Unit 2', 15, null, 0),
              ('Learn numbers to 100', 8, null, 0),
              ('Finish Unit 3', null, 1, 0),
            ],
          ),
          (
            title: 'Speaking',
            theme: 'Say it out loud',
            tasks: [
              ('Book a trial lesson with a tutor', null, 4, 1),
              ('Order coffee in Spanish', null, 14, 0),
            ],
          ),
        ],
      ),
      (
        name: 'Save for a new laptop',
        emoji: '💰',
        color: 0xFF0EA5E9,
        targetDays: 160,
        priority: GoalPriority.someday,
        description: 'Put aside 1,200 by autumn.',
        milestones: [
          (
            title: 'Budget',
            theme: 'Find the money',
            tasks: [
              ('List all subscriptions', 9, null, 0),
              ('Cancel two subscriptions', null, 7, 0),
              ('Set up an automatic transfer', null, 10, 0),
            ],
          ),
        ],
      ),
    ];

    final completions = <(Task, DateTime)>[];
    String? firstGoalUid;
    for (final g in plan) {
      final goal = await GoalRepository.instance.create(
        name: g.name,
        description: g.description,
        emoji: g.emoji,
        colorHex: g.color,
        targetDate: day(g.targetDays),
        priority: g.priority,
      );
      firstGoalUid ??= goal.uid;
      for (final m in g.milestones) {
        final ms = await MilestoneRepository.instance
            .create(goalId: goal.id, title: m.title, theme: m.theme);
        for (final (text, doneAgo, dueIn, priority) in m.tasks) {
          final task = await TaskRepository.instance.create(
            milestoneId: ms.id,
            text: text,
            priority: priority,
            dueDate: dueIn == null ? null : day(dueIn),
          );
          if (doneAgo != null) {
            completions.add((
              task,
              day(-doneAgo).add(Duration(hours: 9 + rnd.nextInt(10))),
            ));
          }
        }
      }
      // Backdate the goal so its history makes sense.
      await db.writeTxn(() async {
        final row = await db.goals.get(goal.id);
        if (row == null) return;
        row.createdAt = day(-35);
        await db.goals.put(row);
      });
    }

    // Inbox: quick captures with no goal.
    await TaskRepository.instance.create(text: 'Call the bank', dueDate: today);
    await TaskRepository.instance
        .create(text: 'Renew gym membership', dueDate: day(3));
    await TaskRepository.instance.create(text: 'Buy a birthday gift for Sam');
    final water = await TaskRepository.instance
        .create(text: 'Water the plants', dueDate: today, repeat: 'daily');
    completions.add((water, today.add(const Duration(hours: 8))));

    await db.writeTxn(() async {
      for (final (task, at) in completions) {
        final row = await db.tasks.get(task.id);
        if (row == null) continue;
        row
          ..isCompleted = true
          ..completedAt = at
          ..createdAt = at.subtract(Duration(days: 3 + rnd.nextInt(5)))
          ..updatedAt = DateTime.now();
        await db.tasks.put(row);
      }
    });

    // ── Habits with six weeks of history ──────────────────
    const habits = [
      ('Drink 8 glasses of water', 'water', 0.9),
      ('Read 20 minutes', 'read', 0.8),
      ('Morning workout', 'gym', 0.7),
      ('Meditate 10 minutes', 'meditate', 0.75),
      ('No phone after 10 pm', 'sleep', 0.6),
    ];
    const historyDays = 42;
    final created = <Habit>[];
    for (final (label, icon, _) in habits) {
      created.add(
          await HabitRepository.instance.create(label: label, iconKey: icon));
    }
    await db.writeTxn(() async {
      for (final h in created) {
        h.createdAt = day(-historyDays);
        await db.habits.put(h);
      }
      for (var offset = -historyDays; offset <= 0; offset++) {
        final d = day(offset);
        final key = HabitCheckinService.dayKeyFor(d);
        for (var i = 0; i < created.length; i++) {
          final rate = habits[i].$3;
          final bool checked;
          if (offset == 0) {
            checked = i < 2; // today: in progress
          } else if (offset >= -6) {
            checked = true; // a live 6-day streak
          } else {
            checked = rnd.nextDouble() < rate;
          }
          if (!checked) continue;
          await db.habitCheckins.put(HabitCheckin()
            ..uid = HabitCheckin.uidFor(key, created[i].uid)
            ..dayKey = key
            ..habitUid = created[i].uid
            ..isChecked = true
            ..updatedAt = d.add(const Duration(hours: 20)));
        }
      }
    });

    // ── Focus sessions ────────────────────────────────────
    final sessions = <Map<String, dynamic>>[];
    for (var offset = -20; offset <= 0; offset++) {
      if (rnd.nextDouble() < 0.45 || offset == -1) {
        sessions.add(FocusSession(
          start: day(offset).add(Duration(hours: 10 + rnd.nextInt(8))),
          minutes: const [25, 25, 30, 45, 50][rnd.nextInt(5)],
        ).toJson());
      }
    }
    await prefs.setString(FocusSessions.historyKey, jsonEncode(sessions));

    // ── Schedule ──────────────────────────────────────────
    await ScheduleRepository.instance.create(
      time: '6:30 AM',
      label: 'Morning run',
      detail: 'Easy pace, 30–40 min',
      goalUid: firstGoalUid ?? '',
      weekdays: const [1, 3, 5],
    );
    await ScheduleRepository.instance.create(
      time: '9:00 AM',
      label: 'Deep work',
      detail: 'Portfolio site — no notifications',
      goalUid: '',
      weekdays: const [1, 2, 3, 4, 5],
    );
    await ScheduleRepository.instance.create(
      time: '8:30 PM',
      label: 'Spanish practice',
      detail: '15 minutes on the app',
      goalUid: '',
      weekdays: const [0, 1, 2, 3, 4, 5, 6],
    );

    // ── Pet ───────────────────────────────────────────────
    if (await PetRepository.instance.load() == null) {
      final pet = PetState.adopt(PetSpecies.dog, name: 'Biscuit');
      await PetRepository.instance.save(PetState(
        species: pet.species,
        name: pet.name,
        needs: const {
          PetNeed.food: 70,
          PetNeed.water: 85,
          PetNeed.fun: 60,
          PetNeed.clean: 45,
        },
        updatedAt: now,
        inventory: pet.inventory,
        coinsSpent: pet.coinsSpent,
        bonusCoins: pet.bonusCoins,
      ));
    }
  }
}
