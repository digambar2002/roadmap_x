import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/ai/ai_coach_service.dart';
import '../providers/ai_coach_provider.dart';
import 'coach_ui.dart';

/// The body of today's briefing: headline, focus, quick win, risk and a tip.
/// Rendered inside the Home briefing card; it has no surface of its own.
class DailyBriefingCard extends ConsumerWidget {
  const DailyBriefingCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final briefingAsync = ref.watch(dailyBriefingProvider);

    return briefingAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      ),
      error: (error, _) => _BriefingError(
        message: error is AiCoachException ? error.message : error.toString(),
        onRetry: () => ref.read(dailyBriefingProvider.notifier).refresh(),
      ),
      data: (briefing) {
        if (briefing == null) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Your briefing will appear here.',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              briefing.headline,
              style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            CoachLine(
              icon: Icons.flag_rounded,
              label: 'Focus',
              value: briefing.focusTask,
            ),
            CoachLine(
              icon: Icons.bolt_rounded,
              label: 'Quick win',
              value: briefing.quickWin,
              color: const Color(0xFF22A55B),
            ),
            CoachLine(
              icon: Icons.warning_amber_rounded,
              label: 'Watch out',
              value: briefing.risk,
              color: const Color(0xFFE08A00),
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.primary.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.lightbulb_outline_rounded,
                      size: 18, color: cs.primary),
                  const SizedBox(width: 8),
                  Expanded(child: Text(briefing.coachTip, style: tt.bodySmall)),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _BriefingError extends StatelessWidget {
  const _BriefingError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Row(
      children: [
        Icon(Icons.cloud_off_rounded, color: cs.onSurfaceVariant, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            message,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ),
        TextButton(onPressed: onRetry, child: const Text('Retry')),
      ],
    );
  }
}
