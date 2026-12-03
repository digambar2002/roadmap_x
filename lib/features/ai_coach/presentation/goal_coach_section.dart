import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../shared/widgets/grouped_list.dart';
import '../providers/ai_coach_provider.dart';
import 'adjust_plan_sheet.dart';
import 'coach_chat_sheet.dart';
import 'coach_ui.dart';

/// The coach on a goal's page: chat about it, or let it rework the plan.
/// Without the coach it is a single quiet row that explains how to get it.
class GoalCoachSection extends ConsumerWidget {
  const GoalCoachSection({super.key, required this.goalId});

  final int goalId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(hasAiCoachProvider)) {
      return const CoachInvite(
        title: 'AI coach',
        subtitle: 'Get help planning and staying on track',
      );
    }

    return SurfaceCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CoachHeader(
            title: 'AI coach',
            subtitle: 'Talk it through, or let it rework the plan',
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: () => showCoachChatSheet(context, goalId),
                  icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
                  label: const Text('Chat'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: () => showAdjustPlanSheet(context, goalId),
                  icon: const Icon(Icons.auto_fix_high_outlined, size: 18),
                  label: const Text('Adjust plan'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
