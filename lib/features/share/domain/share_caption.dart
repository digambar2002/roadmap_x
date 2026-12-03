import '../../pet/domain/pet_domain.dart';
import 'progress_stats.dart';

/// Where the caption points people. Empty until the app is in the store;
/// set it and every caption gains the link.
const shareLink = '';

const _hashtags = '#habits #productivity #RoadmapX';

String _petEmoji(PetSpecies s) => switch (s) {
      PetSpecies.cat => '🐱',
      PetSpecies.dog => '🐶',
      PetSpecies.bunny => '🐰',
      PetSpecies.panda => '🐼',
      PetSpecies.dino => '🦖',
    };

String _focus(int m) {
  if (m < 60) return '$m min';
  final h = m ~/ 60, r = m % 60;
  return r == 0 ? '${h}h' : '${h}h ${r}m';
}

/// The text posted with the card: what was done, the streak, the pet, the
/// hashtags. Counts only, unless [showHabitNames] adds the top habits.
String shareCaption(
  ProgressStats s, {
  PetState? pet,
  bool showHabitNames = false,
}) {
  final parts = <String>[];

  switch (s.period) {
    case SharePeriod.day:
      final d = s.days.isEmpty ? null : s.days.last;
      if (d != null && d.isPerfect) parts.add('Perfect day ✨');
      if (s.habitsDue > 0) {
        parts.add('${s.habitsDone}/${s.habitsDue} habits ✅');
      } else if (s.habitsDone > 0) {
        parts.add('${s.habitsDone} habits ✅');
      }
    case SharePeriod.week:
      parts.add('My week: ${s.activeDays}/7 days active');
      if (s.habitsDone > 0) parts.add('${s.habitsDone} habits ✅');
    case SharePeriod.month:
      parts.add('My month: ${s.activeDays} active days');
      if (s.habitsDone > 0) parts.add('${s.habitsDone} habits ✅');
  }
  if (s.tasksDone > 0) {
    parts.add('${s.tasksDone} task${s.tasksDone == 1 ? '' : 's'} done');
  }
  if (s.focusMinutes > 0) parts.add('${_focus(s.focusMinutes)} focused');
  if (s.period != SharePeriod.day && s.perfectDays > 0) {
    parts.add('${s.perfectDays} perfect day${s.perfectDays == 1 ? '' : 's'} ⭐');
  }

  final lines = <String>[parts.join(' · ')];
  if (showHabitNames && s.topHabits.isNotEmpty) {
    lines.add('Top habits: ${s.topHabits.map((h) => h.label).join(', ')}');
  }
  if (s.streak > 1) lines.add('Day ${s.streak} of my streak 🔥');
  lines.add(pet == null
      ? 'Tracking it all in RoadmapX'
      : 'Tracking it all with ${pet.name} ${_petEmoji(pet.species)} in RoadmapX');
  if (shareLink.isNotEmpty) lines.add(shareLink);
  lines.add(_hashtags);
  return lines.join('\n');
}
