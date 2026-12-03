import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/gamification/progress_engine.dart';
import '../../pet/domain/pet_domain.dart';
import '../../pet/presentation/pet_avatar.dart';
import '../domain/progress_stats.dart';

/// Image shapes the card can be exported in.
enum ShareFormat { story, square }

extension ShareFormatInfo on ShareFormat {
  String get label => switch (this) {
        ShareFormat.story => 'Story',
        ShareFormat.square => 'Square',
      };

  /// Logical size; exported at 3x (1080×1920 or 1080×1080).
  Size get size => switch (this) {
        ShareFormat.story => const Size(360, 640),
        ShareFormat.square => const Size(360, 360),
      };
}

/// Card palette. Always bright, whatever the app theme: share images live
/// in other people's feeds.
class _C {
  static const bg = Color(0xFFFFF8F0);
  static const ink = Color(0xFF2B2B2B);
  static const muted = Color(0xFF6B625A);
  static const tile = Colors.white;
  static const line = Color(0xFFEFE4D6);
  static const brand = Color(0xFF472BE6);
  static const green = Color(0xFF22A55B);
  static const empty = Color(0xFFEDE4D8);
  static const fire = Color(0xFFEA580C);
}

/// The shareable progress card: the pet, a headline, four stats and, for a
/// week or month, a chart. Counts only, unless [showHabitNames] is on.
class ProgressCard extends StatelessWidget {
  const ProgressCard({
    super.key,
    required this.stats,
    required this.format,
    this.pet,
    this.userName,
    this.showHabitNames = false,
  });

  final ProgressStats stats;
  final ShareFormat format;
  final PetState? pet;
  final String? userName;
  final bool showHabitNames;

  @override
  Widget build(BuildContext context) {
    final size = format.size;
    final info = pet == null ? null : speciesInfo[pet!.species];
    final tint = info == null
        ? const Color(0xFFEDE9FF)
        : Color.lerp(info.belly, info.body, 0.25)!;

    final body =
        format == ShareFormat.story ? _Story(card: this) : _Square(card: this);

    return SizedBox(
      width: size.width,
      height: size.height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [tint, _C.bg, _C.bg],
            stops: const [0, 0.55, 1],
          ),
        ),
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: _C.ink, fontSize: 13),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: body,
          ),
        ),
      ),
    );
  }

  // ── Copy ───────────────────────────────────────────────

  String get headline {
    final s = stats;
    switch (s.period) {
      case SharePeriod.day:
        final d = s.days.isEmpty ? null : s.days.last;
        if (d == null || !d.anyDone) return 'Fresh start today';
        if (d.isPerfect) return 'Perfect day!';
        return '${d.done} things done';
      case SharePeriod.week:
        if (s.activeDays == 0) return 'A quiet week';
        return '${s.activeDays} of 7 days active';
      case SharePeriod.month:
        if (s.activeDays == 0) return 'A quiet month';
        return '${s.activeDays} active days';
    }
  }

  String get subline {
    final who = (userName == null || userName!.isEmpty || userName == 'there')
        ? null
        : userName;
    final what = switch (stats.period) {
      SharePeriod.day => 'day',
      SharePeriod.week => 'week',
      SharePeriod.month => DateFormat('MMMM').format(stats.start),
    };
    if (who == null) {
      return pet == null ? 'My $what' : 'My $what with ${pet!.name}';
    }
    return pet == null ? '$who\'s $what' : '$who & ${pet!.name}\'s $what';
  }

  String get dateLabel {
    final s = stats;
    return switch (s.period) {
      SharePeriod.day => DateFormat('EEE, d MMM').format(s.start),
      SharePeriod.week => s.start.month == s.end.month
          ? '${s.start.day}–${DateFormat('d MMM').format(s.end)}'
          : '${DateFormat('d MMM').format(s.start)} – '
              '${DateFormat('d MMM').format(s.end)}',
      SharePeriod.month => DateFormat('MMMM y').format(s.start),
    };
  }

  List<_StatData> get _statTiles {
    final s = stats;
    return [
      _StatData(
        Icons.check_circle_rounded,
        s.habitsDue > 0 && s.period == SharePeriod.day
            ? '${s.habitsDone}/${s.habitsDue}'
            : '${s.habitsDone}',
        'Habits',
        _C.green,
      ),
      _StatData(Icons.task_alt_rounded, '${s.tasksDone}', 'Tasks', _C.brand),
      _StatData(Icons.timer_rounded, _minutes(s.focusMinutes), 'Focus',
          const Color(0xFF0EA5E9)),
      s.period == SharePeriod.day
          ? _StatData(Icons.local_fire_department_rounded, '${s.streak}',
              'Day streak', _C.fire)
          : _StatData(Icons.star_rounded, '${s.perfectDays}', 'Perfect days',
              const Color(0xFFF59E0B)),
    ];
  }

  static String _minutes(int m) {
    if (m < 60) return '${m}m';
    final h = m ~/ 60, r = m % 60;
    return r == 0 ? '${h}h' : '${h}h ${r}m';
  }
}

class _StatData {
  const _StatData(this.icon, this.value, this.label, this.color);
  final IconData icon;
  final String value;
  final String label;
  final Color color;
}

// ── Layouts ───────────────────────────────────────────────

class _Story extends StatelessWidget {
  const _Story({required this.card});
  final ProgressCard card;

  @override
  Widget build(BuildContext context) {
    final stats = card.stats;
    final tiles = card._statTiles;
    final names = card.showHabitNames && stats.topHabits.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BrandRow(date: card.dateLabel),
        const SizedBox(height: 10),
        Expanded(
          flex: 5,
          child: _PetStage(pet: card.pet, perfect: _perfect(stats)),
        ),
        const SizedBox(height: 10),
        Text(
          card.headline,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 30,
            height: 1.1,
            fontWeight: FontWeight.w800,
            color: _C.ink,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          card.subline,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14, color: _C.muted),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(child: _StatTile(data: tiles[0])),
            const SizedBox(width: 8),
            Expanded(child: _StatTile(data: tiles[1])),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: _StatTile(data: tiles[2])),
            const SizedBox(width: 8),
            Expanded(child: _StatTile(data: tiles[3])),
          ],
        ),
        const SizedBox(height: 12),
        if (stats.period == SharePeriod.week)
          SizedBox(height: names ? 70 : 92, child: _WeekBars(stats: stats))
        else if (stats.period == SharePeriod.month)
          _MonthHeatmap(stats: stats, cell: names ? 9 : 11),
        if (names) ...[
          const SizedBox(height: 10),
          _TopHabits(habits: stats.topHabits),
        ],
        // A day card has no chart: let the pet take the room instead.
        if (stats.period != SharePeriod.day || names)
          const Spacer()
        else
          const SizedBox(height: 12),
        const _Footer(),
      ],
    );
  }
}

class _Square extends StatelessWidget {
  const _Square({required this.card});
  final ProgressCard card;

  @override
  Widget build(BuildContext context) {
    final stats = card.stats;
    final tiles = card._statTiles;
    final names = card.showHabitNames && stats.topHabits.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BrandRow(date: card.dateLabel),
        const SizedBox(height: 8),
        SizedBox(
          height: 120,
          child: Row(
            children: [
              SizedBox(
                width: 120,
                child: _PetStage(pet: card.pet, perfect: _perfect(stats)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      card.headline,
                      maxLines: 2,
                      style: const TextStyle(
                        fontSize: 24,
                        height: 1.1,
                        fontWeight: FontWeight.w800,
                        color: _C.ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      card.subline,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, color: _C.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (var i = 0; i < tiles.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(child: _StatTile(data: tiles[i], compact: true)),
            ],
          ],
        ),
        const SizedBox(height: 10),
        if (names)
          Text(
            'Top: ${stats.topHabits.map((h) => h.label).join(' · ')}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: _C.muted,
            ),
          )
        else if (stats.period == SharePeriod.week)
          Expanded(child: _WeekBars(stats: stats, showLabels: false))
        else if (stats.period == SharePeriod.month)
          Expanded(child: _MonthStrip(stats: stats))
        else if (stats.streak > 0)
          _StreakBanner(streak: stats.streak),
        const Spacer(),
        const _Footer(),
      ],
    );
  }
}

bool _perfect(ProgressStats s) => switch (s.period) {
      SharePeriod.day => s.days.isNotEmpty && s.days.last.isPerfect,
      _ => s.activeDays > 0 && s.perfectDays == s.days.length,
    };

// ── Pieces ────────────────────────────────────────────────

class _BrandRow extends StatelessWidget {
  const _BrandRow({required this.date});
  final String date;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Image.asset(
            'assets/icon/app_icon.png',
            width: 22,
            height: 22,
            errorBuilder: (_, __, ___) =>
                const Icon(Icons.map_rounded, size: 20, color: _C.brand),
          ),
        ),
        const SizedBox(width: 7),
        const Text(
          'RoadmapX',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: _C.ink,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.8),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                date,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: _C.muted,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PetStage extends StatelessWidget {
  const _PetStage({required this.pet, required this.perfect});
  final PetState? pet;
  final bool perfect;

  @override
  Widget build(BuildContext context) {
    final pet = this.pet;
    return LayoutBuilder(builder: (context, c) {
      final side = c.biggest.shortestSide;
      return Center(
        child: Container(
          width: side,
          height: side,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.65),
            shape: BoxShape.circle,
            border: Border.all(
              color: perfect ? _C.green.withValues(alpha: 0.6) : Colors.white,
              width: perfect ? 4 : 2,
            ),
          ),
          child: pet == null
              ? Padding(
                  padding: EdgeInsets.all(side * 0.22),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(side * 0.12),
                    child: Image.asset('assets/icon/app_icon.png',
                        errorBuilder: (_, __, ___) => const SizedBox()),
                  ),
                )
              : PetAvatar(
                  species: pet.species,
                  mood: pet.mood,
                  needs: pet.needs,
                  size: side * 0.98,
                  animate: false,
                ),
        ),
      );
    });
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.data, this.compact = false});
  final _StatData data;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: _C.tile,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _C.line),
        ),
        child: Column(
          children: [
            Icon(data.icon, size: 16, color: data.color),
            const SizedBox(height: 2),
            Text(
              data.value,
              maxLines: 1,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: _C.ink,
              ),
            ),
            Text(
              data.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 9.5, color: _C.muted),
            ),
          ],
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: _C.tile,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _C.line),
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: data.color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(data.icon, size: 18, color: data.color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  data.value,
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 18,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    color: _C.ink,
                  ),
                ),
                Text(
                  data.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: _C.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Monday–Sunday bars: green for a perfect day, brand colour for an active
/// one, empty for a blank or future day.
class _WeekBars extends StatelessWidget {
  const _WeekBars({required this.stats, this.showLabels = true});
  final ProgressStats stats;
  final bool showLabels;

  @override
  Widget build(BuildContext context) {
    final days = [
      for (var i = 0; i < 7; i++)
        DateTime(stats.start.year, stats.start.month, stats.start.day + i),
    ];
    final acts = [for (final d in days) stats.on(d)];
    final most =
        acts.fold<int>(1, (m, a) => a == null || a.done < m ? m : a.done);
    const letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < 7; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Expanded(
                  child: LayoutBuilder(builder: (context, c) {
                    final a = acts[i];
                    final frac = a == null || !a.anyDone
                        ? 0.0
                        : (0.2 + 0.8 * a.done / most).clamp(0.0, 1.0);
                    return Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        height:
                            a == null || !a.anyDone ? 6 : c.maxHeight * frac,
                        decoration: BoxDecoration(
                          color: a == null
                              ? _C.empty.withValues(alpha: 0.6)
                              : a.isPerfect
                                  ? _C.green
                                  : a.anyDone
                                      ? _C.brand
                                      : _C.empty,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    );
                  }),
                ),
                if (showLabels) ...[
                  const SizedBox(height: 4),
                  Text(
                    letters[i],
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: _C.muted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

Color _dayColor(DayActivity? a) {
  if (a == null) return Colors.transparent;
  if (a.isPerfect) return _C.green;
  if (!a.anyDone) return _C.empty;
  final k = (a.done / 6).clamp(0.3, 1.0);
  return _C.brand.withValues(alpha: k);
}

/// Calendar heatmap for the month, Monday first.
class _MonthHeatmap extends StatelessWidget {
  const _MonthHeatmap({required this.stats, this.cell = 11});
  final ProgressStats stats;
  final double cell;

  @override
  Widget build(BuildContext context) {
    final first = stats.start;
    final lead = first.weekday - 1;
    final count = stats.totalDays;
    final rows = ((lead + count) / 7).ceil();
    final gap = cell * 0.45;

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var r = 0; r < rows; r++)
            Padding(
              padding: EdgeInsets.only(bottom: gap),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var c = 0; c < 7; c++) ...[
                    if (c > 0) SizedBox(width: gap * 2.2),
                    Builder(builder: (_) {
                      final n = r * 7 + c - lead;
                      if (n < 0 || n >= count) {
                        return SizedBox(width: cell * 2, height: cell * 2);
                      }
                      final day = DateTime(first.year, first.month, n + 1);
                      final a = stats.on(day);
                      return Container(
                        width: cell * 2,
                        height: cell * 2,
                        decoration: BoxDecoration(
                          color: _dayColor(a),
                          borderRadius: BorderRadius.circular(cell * 0.6),
                          border: a == null
                              ? Border.all(color: _C.empty, width: 1.5)
                              : null,
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// One-row month strip for the square card.
class _MonthStrip extends StatelessWidget {
  const _MonthStrip({required this.stats});
  final ProgressStats stats;

  @override
  Widget build(BuildContext context) {
    final count = stats.totalDays;
    return Center(
      child: Wrap(
        spacing: 3,
        runSpacing: 3,
        alignment: WrapAlignment.center,
        children: [
          for (var i = 0; i < count; i++)
            Builder(builder: (_) {
              final a = stats.on(DateTime(
                  stats.start.year, stats.start.month, stats.start.day + i));
              return Container(
                width: 17,
                height: 17,
                decoration: BoxDecoration(
                  color: _dayColor(a),
                  borderRadius: BorderRadius.circular(5),
                  border: a == null
                      ? Border.all(color: _C.empty, width: 1.2)
                      : null,
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _StreakBanner extends StatelessWidget {
  const _StreakBanner({required this.streak});
  final int streak;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
      decoration: BoxDecoration(
        color: _C.fire.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.local_fire_department_rounded,
              color: _C.fire, size: 20),
          const SizedBox(width: 6),
          Text(
            streak == 1 ? 'Day 1 of a new streak' : '$streak-day streak',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: _C.fire,
            ),
          ),
        ],
      ),
    );
  }
}

class _TopHabits extends StatelessWidget {
  const _TopHabits({required this.habits});
  final List<TopHabit> habits;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: _C.tile,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _C.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'TOP HABITS',
            style: TextStyle(
              fontSize: 10,
              letterSpacing: 1,
              fontWeight: FontWeight.w800,
              color: _C.muted,
            ),
          ),
          const SizedBox(height: 4),
          for (final h in habits)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                children: [
                  const Icon(Icons.check_rounded, size: 14, color: _C.green),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      h.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: _C.ink,
                      ),
                    ),
                  ),
                  Text(
                    '×${h.count}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _C.muted,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer();

  @override
  Widget build(BuildContext context) {
    return const Text(
      'Tracked with RoadmapX · habits, tasks & a pet',
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 10.5,
        fontWeight: FontWeight.w600,
        color: _C.muted,
      ),
    );
  }
}
