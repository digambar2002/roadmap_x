import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/ai/ai_coach_service.dart';
import '../../../shared/widgets/grouped_list.dart';
import '../../analytics/providers/analytics_provider.dart';
import '../providers/ai_coach_provider.dart';
import 'coach_ui.dart';

/// The week at a glance on Insights. The numbers are for everyone; the AI
/// read on them (wins, suggestions, next week's focus) is opened on demand
/// when the coach is available, and offered with a quiet row otherwise.
class AiWeeklyReviewSection extends ConsumerStatefulWidget {
  const AiWeeklyReviewSection({super.key, required this.data});

  final AnalyticsData data;

  @override
  ConsumerState<AiWeeklyReviewSection> createState() =>
      _AiWeeklyReviewSectionState();
}

class _AiWeeklyReviewSectionState extends ConsumerState<AiWeeklyReviewSection> {
  bool _showAi = false;

  Future<void> _toggleAi() async {
    if (!_showAi) {
      setState(() => _showAi = true);
      await ref
          .read(weeklyCoachReviewProvider.notifier)
          .load(forceRefresh: true);
    } else {
      setState(() => _showAi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final review = widget.data.weeklyReview;
    final hasAi = ref.watch(hasAiCoachProvider);

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('This week',
                    style:
                        tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(review.summary,
                    style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _ReviewStat(
                      label: 'Goals done',
                      value: '${review.completedGoals}',
                      color: const Color(0xFF22A55B),
                    ),
                    const SizedBox(width: 8),
                    _ReviewStat(
                      label: 'Need focus',
                      value: '${review.needsAttention}',
                      color: const Color(0xFFE08A00),
                    ),
                    const SizedBox(width: 8),
                    _ReviewStat(
                      label: 'Overdue',
                      value: '${review.overdueTasks}',
                      color: cs.error,
                    ),
                  ],
                ),
              ],
            ),
          ),
          Divider(height: 1, color: cs.outline),
          if (!hasAi)
            InkWell(
              onTap: () => showCoachUnlockSheet(context),
              child: const Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 10, 12),
                child: CoachHeader(
                  title: 'AI insights',
                  subtitle: 'Wins, suggestions and next week\'s focus',
                  trailing: ProBadge(),
                ),
              ),
            )
          else ...[
            InkWell(
              onTap: _toggleAi,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
                child: CoachHeader(
                  title: 'AI insights',
                  subtitle:
                      _showAi ? null : 'Ask your coach to review the week',
                  trailing: AnimatedRotation(
                    turns: _showAi ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(Icons.keyboard_arrow_down_rounded,
                        color: cs.onSurfaceVariant),
                  ),
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _showAi
                  ? const Padding(
                      padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: _AiReviewBody(),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ],
      ),
    );
  }
}

class _AiReviewBody extends ConsumerWidget {
  const _AiReviewBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return ref.watch(weeklyCoachReviewProvider).when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
          error: (e, _) => Row(
            children: [
              Icon(Icons.cloud_off_rounded,
                  size: 20, color: cs.onSurfaceVariant),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  e is AiCoachException ? e.message : e.toString(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
              TextButton(
                onPressed: () => ref
                    .read(weeklyCoachReviewProvider.notifier)
                    .load(forceRefresh: true),
                child: const Text('Retry'),
              ),
            ],
          ),
          data: (ai) {
            if (ai == null) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ai.summary, style: tt.bodyMedium),
                for (final w in ai.wins.take(3))
                  CoachLine(
                    icon: Icons.check_rounded,
                    label: 'Win',
                    value: w,
                    color: const Color(0xFF22A55B),
                  ),
                for (final s in ai.blockers.take(3))
                  CoachLine(
                    icon: Icons.tips_and_updates_outlined,
                    label: 'Try this',
                    value: s,
                    color: const Color(0xFFE08A00),
                  ),
                if (ai.nextWeekFocus.isNotEmpty)
                  CoachLine(
                    icon: Icons.flag_rounded,
                    label: 'Next week',
                    value: ai.nextWeekFocus.first,
                  ),
              ],
            );
          },
        );
  }
}

class _ReviewStat extends StatelessWidget {
  const _ReviewStat({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: tt.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800, color: color),
            ),
            Text(
              label,
              style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
