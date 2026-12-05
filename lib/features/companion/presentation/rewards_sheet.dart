import 'package:flutter/material.dart';

import '../../../core/gamification/progress_engine.dart';
import '../../../core/layout/adaptive_sheet.dart';
import '../../pet/domain/pet_domain.dart';

/// Coins come straight from XP, so the two always move together. This sheet
/// says so in one place: it opens from the level on Me and the coins card on
/// Pet.
Future<void> showRewardsSheet(BuildContext context) => showAdaptiveSheet<void>(
      context: context,
      builder: (_) => const RewardsSheet(),
    );

class RewardsSheet extends StatelessWidget {
  const RewardsSheet({super.key});

  static const _gold = Color(0xFFD97706);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    TableRow row(String emoji, String what, int xp, {String? coins}) =>
        TableRow(children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Text('$emoji  $what', style: tt.bodyMedium),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Text(
              '+$xp XP',
              textAlign: TextAlign.end,
              style: tt.bodyMedium
                  ?.copyWith(color: cs.primary, fontWeight: FontWeight.w600),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Text(
              coins ?? '+${xp ~/ xpPerCoin}',
              textAlign: TextAlign.end,
              style: tt.bodyMedium
                  ?.copyWith(color: _gold, fontWeight: FontWeight.w600),
            ),
          ),
        ]);

    Text head(String s) => Text(
          s,
          textAlign: TextAlign.end,
          style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
        );

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('How rewards work',
                style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            _Point(
              emoji: '⭐',
              title: 'XP builds your level',
              body:
                  'It grows with everything you finish and shows how far you have come.',
            ),
            const SizedBox(height: 10),
            _Point(
              emoji: '🪙',
              title: 'Every $xpPerCoin XP also gives 1 coin',
              body: 'Coins are for your pet: food, drinks and toys. Spending '
                  'them never lowers your XP or level.',
            ),
            const SizedBox(height: 16),
            Table(
              columnWidths: const {
                0: FlexColumnWidth(),
                1: IntrinsicColumnWidth(),
                2: FixedColumnWidth(64),
              },
              children: [
                TableRow(children: [
                  const SizedBox.shrink(),
                  head('XP'),
                  head('Coins'),
                ]),
                row('✅', 'Habit ticked', XpRules.habit),
                row('📝', 'Task done', XpRules.task),
                row('⏱️', 'Focus, per minute', XpRules.focusMinute,
                    coins: '1 per $xpPerCoin min'),
                row('🎉', 'Perfect day', XpRules.perfectDay),
                row('🪜', 'Milestone finished', XpRules.milestone),
                row('🏆', 'Goal finished', XpRules.goal),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'A perfect day means every habit and task due today is done.',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _Point extends StatelessWidget {
  const _Point({required this.emoji, required this.title, required this.body});

  final String emoji;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(emoji, style: const TextStyle(fontSize: 22)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: tt.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
              Text(body,
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            ],
          ),
        ),
      ],
    );
  }
}
