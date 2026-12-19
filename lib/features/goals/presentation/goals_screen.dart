import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import '../../../core/models/models.dart';
import '../../../core/utils/date_utils.dart';
import '../../../core/utils/progress_utils.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../premium/presentation/premium_gate.dart';
import '../../../shared/widgets/progress_bar.dart';
import '../../../shared/widgets/confirmation_dialog.dart';
import '../../../shared/widgets/item_actions.dart';
import '../../ai_goal/presentation/ai_goal_sheet.dart';
import '../../milestones/providers/milestone_provider.dart';
import '../../tasks/providers/task_provider.dart';
import '../providers/goal_provider.dart';
import '../data/goal_repository.dart';
import 'widgets/create_edit_goal_sheet.dart';
import 'widgets/goal_template_sheet.dart';
import '../../../core/layout/adaptive_page.dart';
import '../../../core/layout/adaptive_sheet.dart';
import '../../ai_goal/presentation/paste_plan_sheet.dart';
import '../../../shared/widgets/walkthrough.dart';
import '../../walkthrough/tours.dart';
import '../../ai_goal/presentation/ai_plan_allowance_text.dart';
import 'widgets/goal_pace_widgets.dart';

class GoalsScreen extends ConsumerWidget {
  const GoalsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final filter = ref.watch(goalFilterProvider);
    final goalsAsync = ref.watch(filteredGoalsProvider);

    return WalkthroughTrigger(
      flow: Tours.goals,
      steps: Tours.goalsSteps,
      child: Scaffold(
        backgroundColor: cs.background,
        body: AdaptivePage(
            child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Header ───────────────────────────────────────
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: goalsAsync.when(
                        data: (goals) => Text(
                          'My Goals (${goals.length})',
                          style: tt.headlineMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        loading: () => Text('My Goals',
                            style: tt.headlineMedium
                                ?.copyWith(fontWeight: FontWeight.w700)),
                        error: (_, __) => const Text('My Goals'),
                      ),
                    ),
                  ],
                ),
              ).animate().fadeIn(duration: 300.ms).slideY(begin: -0.1),

              // ── Filter chips ─────────────────────────────────
              WalkTarget(
                id: 'goals.filters',
                child: _FilterChips(
                  current: filter,
                  onChanged: (f) =>
                      ref.read(goalFilterProvider.notifier).state = f,
                ),
              ).animate().fadeIn(delay: 100.ms),

              // ── Goals list ───────────────────────────────────
              Expanded(
                child: goalsAsync.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Center(child: Text('Error: $e')),
                  data: (goals) => goals.isEmpty
                      ? EmptyState(
                          emoji: '🎯',
                          title: 'No goals yet',
                          subtitle: 'Start by creating your first goal.',
                          buttonLabel: '+ Create Goal',
                          onButton: () => _openCreate(context, ref),
                        )
                      : _GoalsList(goals: goals),
                ),
              ),
            ],
          ),
        )),
        floatingActionButton: WalkTarget(
          id: 'goals.fab',
          child: Container(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF5B9CF6), Color(0xFFA78BFA)],
              ),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF5B9CF6).withOpacity(0.35),
                  blurRadius: 16,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: FloatingActionButton.extended(
              heroTag: 'goals_fab',
              elevation: 0,
              backgroundColor: Colors.transparent,
              onPressed: () => _showOptions(context, ref),
              icon:
                  const Icon(Icons.auto_awesome, color: Colors.white, size: 20),
              label: const Text(
                'New Goal',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// All manual-creation paths funnel through here, so the free-tier goal
  /// cap only needs checking in one place.
  Future<void> _openCreate(BuildContext context, WidgetRef ref) async {
    if (!await PremiumGate.ensureGoalSlot(context, ref)) return;
    if (!context.mounted) return;
    showAdaptiveSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const CreateEditGoalSheet(),
    );
  }

  Future<void> _openAi(BuildContext context) async {
    final goalId = await showAiGoalSheet(context);
    if (!context.mounted || goalId == null) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('🎉 Goal created! Start working on it.')),
    );
    context.go('/goals/$goalId');
  }

  void _showOptions(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    showAdaptiveSheet(
      context: context,
      backgroundColor: cs.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: ShaderMask(
                shaderCallback: (bounds) => const LinearGradient(
                  colors: [Color(0xFF5B9CF6), Color(0xFFA78BFA)],
                ).createShader(bounds),
                child: const Icon(Icons.auto_awesome, color: Colors.white),
              ),
              title: const Text(
                '✦ Generate with AI',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const AiPlanAllowanceText(),
              onTap: () async {
                Navigator.pop(context);
                if (!await PremiumGate.ensureGoalSlot(context, ref)) return;
                if (!context.mounted) return;
                if (!await PremiumGate.ensureAi(context, ref)) return;
                if (!context.mounted) return;
                _openAi(context);
              },
            ),
            Divider(color: cs.outline),
            ListTile(
              leading:
                  Icon(Icons.content_paste_rounded, color: cs.onSurfaceVariant),
              title: const Text('Create from text'),
              subtitle: const Text('Paste a plan, list or notes'),
              onTap: () async {
                Navigator.pop(context);
                if (!await PremiumGate.ensureGoalSlot(context, ref)) return;
                if (!context.mounted) return;
                final goalId = await showPastePlanSheet(context);
                if (goalId == null || !context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Goal created from your text.')),
                );
                context.go('/goals/$goalId');
              },
            ),
            Divider(color: cs.outline),
            ListTile(
              leading: Icon(Icons.library_books_outlined,
                  color: cs.onSurfaceVariant),
              title: const Text('Use Template'),
              subtitle: const Text('Create from proven goal structure'),
              onTap: () async {
                Navigator.pop(context);
                if (!await PremiumGate.ensureGoalSlot(context, ref)) return;
                if (!context.mounted) return;
                final goalId = await showGoalTemplateSheet(context);
                if (goalId != null && context.mounted) {
                  context.go('/goals/$goalId');
                }
              },
            ),
            Divider(color: cs.outline),
            ListTile(
              leading: Icon(Icons.edit_outlined, color: cs.onSurfaceVariant),
              title: const Text('Create Manually'),
              subtitle: const Text('Set up your own goal and milestones'),
              onTap: () {
                Navigator.pop(context);
                _openCreate(context, ref);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

/// Small marker for a goal that has been deliberately promoted or parked.
class _PriorityBadge extends StatelessWidget {
  const _PriorityBadge({required this.priority});

  final int priority;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isFocus = priority == GoalPriority.focus;
    final color = isFocus ? const Color(0xFFF59E0B) : cs.onSurfaceVariant;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        color: color.withValues(alpha: 0.14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isFocus ? Icons.bolt_rounded : Icons.bedtime_outlined,
            size: 11,
            color: color,
          ),
          const SizedBox(width: 3),
          Text(
            GoalPriority.label(priority),
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Filter chips ──────────────────────────────────────────

class _FilterChips extends StatelessWidget {
  final String current;
  final ValueChanged<String> onChanged;

  const _FilterChips({required this.current, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    const filters = ['active', 'focus', 'all', 'archived'];
    const labels = {
      'active': 'Active',
      'focus': 'Focus',
      'all': 'All',
      'archived': 'Archived',
    };

    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: filters.map((f) {
          final selected = current == f;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(labels[f]!),
              selected: selected,
              onSelected: (_) => onChanged(f),
            ),
          );
        }).toList(),
      ),
    );
  }
}

// ── Goals list ────────────────────────────────────────────

class _GoalsList extends ConsumerWidget {
  final List<Goal> goals;
  const _GoalsList({required this.goals});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ReorderableListView.builder(
      // Long-press opens the options sheet, so dragging starts from the
      // handle on each card instead.
      buildDefaultDragHandles: false,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
      itemCount: goals.length,
      proxyDecorator: (child, index, animation) => Material(
        color: Colors.transparent,
        child: child,
      ),
      onReorder: (oldIndex, newIndex) async {
        if (newIndex > oldIndex) newIndex--;
        final reordered = List<Goal>.from(goals);
        final item = reordered.removeAt(oldIndex);
        reordered.insert(newIndex, item);
        await GoalRepository.instance.reorder(reordered);
      },
      itemBuilder: (context, i) {
        final goal = goals[i];
        return KeyedSubtree(
          key: ValueKey(goal.id),
          child: i == 0
              ? WalkTarget(
                  id: 'goals.card',
                  child: _GoalCard(goal: goal, index: i),
                )
              : _GoalCard(goal: goal, index: i),
        );
      },
    );
  }
}

// ── Goal card ─────────────────────────────────────────────

class _GoalCard extends ConsumerWidget {
  final Goal goal;
  final int index;
  const _GoalCard({required this.goal, required this.index});

  List<ItemAction> _actions(BuildContext context, WidgetRef ref) => [
        ItemAction(
          label: 'Open',
          icon: Icons.open_in_new_rounded,
          onSelected: () => context.push('/goals/${goal.id}'),
        ),
        ItemAction(
          label: 'Edit',
          icon: Icons.edit_outlined,
          onSelected: () => _edit(context),
        ),
        ItemAction(
          label: 'Focus mode',
          icon: Icons.center_focus_strong_outlined,
          onSelected: () => context.push('/focus/${goal.id}'),
        ),
        ItemAction(
          label: goal.isArchived ? 'Unarchive' : 'Archive',
          icon: goal.isArchived
              ? Icons.unarchive_outlined
              : Icons.archive_outlined,
          onSelected: () => _archive(context, ref),
        ),
        ItemAction(
          label: 'Delete',
          icon: Icons.delete_outline,
          destructive: true,
          onSelected: () => _delete(context, ref),
        ),
      ];

  void _edit(BuildContext context) {
    showAdaptiveSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CreateEditGoalSheet(goal: goal),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final goalColor = Color(goal.colorHex);
    final milestonesAsync = ref.watch(milestonesForGoalProvider(goal.id));
    // Active is the default and needs no badge; only the two deliberate
    // choices are worth the visual weight.
    final priorityBadge = goal.priority == GoalPriority.active
        ? null
        : _PriorityBadge(priority: goal.priority);
    final progress = milestonesAsync.when(
      loading: () => const _Progress(0, 0, 0),
      error: (_, __) => const _Progress(0, 0, 0),
      data: (milestones) {
        int total = 0;
        int done = 0;

        for (final ms in milestones) {
          final tasks =
              ref.watch(tasksForMilestoneProvider(ms.id)).valueOrNull ??
                  const <Task>[];
          total += tasks.length;
          done += tasks.where((t) => t.isCompleted).length;
        }

        return _Progress(
          ProgressUtils.goalProgress(totalTasks: total, completedTasks: done),
          done,
          total,
          milestones.length,
        );
      },
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ItemSwipeActions(
        itemKey: ValueKey(goal.id),
        radius: 16,
        onEdit: () => _edit(context),
        onDelete: () => _delete(context, ref),
        child: GestureDetector(
          onTap: () => context.push('/goals/${goal.id}'),
          onLongPress: () => showItemActions(context,
              title: goal.name, actions: _actions(context, ref)),
          child: Container(
            decoration: BoxDecoration(
              color: cs.surfaceVariant,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: cs.outline),
            ),
            child: Column(
              children: [
                // Color accent bar
                Container(
                  height: 3,
                  decoration: BoxDecoration(
                    color: goalColor,
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(16)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Full name (two lines), with the priority and the
                      // description underneath rather than squeezing it.
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(goal.emoji,
                              style: const TextStyle(fontSize: 28)),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  goal.name,
                                  style: tt.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    height: 1.2,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (goal.description.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    goal.description,
                                    style: tt.bodySmall
                                        ?.copyWith(color: cs.onSurfaceVariant),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                                if (priorityBadge != null) ...[
                                  const SizedBox(height: 6),
                                  priorityBadge,
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      // One progress display, with its number.
                      Row(
                        children: [
                          Expanded(
                            child: ProgressBar(
                              percent: progress.percent,
                              color: goalColor,
                              height: 6,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            '${(progress.percent * 100).round()}%',
                            style: tt.labelLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: goalColor,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      GoalPaceLine(goalId: goal.id),
                      const SizedBox(height: 8),
                      LayoutBuilder(builder: (context, box) {
                        final counts = Row(
                          children: [
                            Icon(Icons.flag_outlined,
                                size: 13, color: cs.onSurfaceVariant),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                '${progress.done} of ${progress.total} tasks · '
                                '${progress.milestones} '
                                'milestone${progress.milestones == 1 ? '' : 's'}',
                                style: tt.bodySmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        );
                        final badge = _DateBadge(
                          date: goal.targetDate,
                          color: goalColor,
                        );
                        // On a narrow or zoomed screen the counts get their
                        // own line instead of being cut to "0 of 0 task…".
                        if (box.maxWidth < 300) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              counts,
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  badge,
                                  const Spacer(),
                                  ItemDragHandle(index: index),
                                ],
                              ),
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: counts),
                            badge,
                            const SizedBox(width: 4),
                            ItemDragHandle(index: index),
                          ],
                        );
                      }),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final confirmed = await ConfirmationDialog.show(
      context,
      title: 'Delete Goal',
      message:
          'Delete "${goal.name}" and all its milestones and tasks? This cannot be undone.',
    );
    if (!confirmed) return;
    await GoalRepository.instance.delete(goal.id);
  }

  Future<void> _archive(BuildContext context, WidgetRef ref) async {
    if (goal.isArchived) {
      // Unarchiving makes the goal active again, so it counts against the
      // free-tier cap exactly like creating one.
      if (!await PremiumGate.ensureGoalSlot(context, ref)) return;
      await GoalRepository.instance.unarchive(goal.id);
    } else {
      await GoalRepository.instance.archive(goal.id);
    }
  }
}

// ── Progress provider for a single goal ───────────────────

class _Progress {
  final double percent;
  final int done;
  final int total;
  final int milestones;
  const _Progress(this.percent, this.done, this.total, [this.milestones = 0]);
}

// ── Date badge ────────────────────────────────────────────

class _DateBadge extends StatelessWidget {
  final DateTime date;
  final Color color;
  const _DateBadge({required this.date, required this.color});

  @override
  Widget build(BuildContext context) {
    final label = AppDateUtils.daysUntilLabel(date);
    final days = AppDateUtils.daysUntil(date);
    final badgeColor = days < 0
        ? const Color(0xFFF87171)
        : days <= 7
            ? const Color(0xFFFBBF24)
            : color;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: badgeColor.withOpacity(0.15),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: badgeColor.withOpacity(0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: badgeColor,
        ),
      ),
    );
  }
}
