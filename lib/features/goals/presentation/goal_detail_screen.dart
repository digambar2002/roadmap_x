import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:confetti/confetti.dart';
import '../../../core/models/models.dart';
import '../../../core/utils/date_utils.dart';
import '../../../core/utils/progress_utils.dart';
import '../../../shared/widgets/animated_checkbox.dart';
import '../../../shared/widgets/confirmation_dialog.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/item_actions.dart';
import '../../../shared/widgets/progress_bar.dart';
import '../../../shared/widgets/progress_ring.dart';
import '../../ai_coach/presentation/goal_coach_section.dart';
import '../../goals/data/goal_repository.dart';
import '../../goals/presentation/widgets/create_edit_goal_sheet.dart';
import '../../goals/providers/goal_provider.dart';
import '../../milestones/data/milestone_repository.dart';
import '../../milestones/providers/milestone_provider.dart';
import '../../tasks/data/task_repository.dart';
import '../../tasks/providers/task_provider.dart';
import 'widgets/create_edit_milestone_sheet.dart';
import 'widgets/create_edit_task_sheet.dart';
import '../../premium/presentation/premium_gate.dart';
import '../../../core/layout/adaptive_page.dart';
import '../../../core/layout/adaptive_sheet.dart';
import '../../../core/services/sound_service.dart';
import '../../../shared/widgets/walkthrough.dart';
import '../../walkthrough/tours.dart';
import 'widgets/goal_pace_widgets.dart';

class GoalDetailScreen extends ConsumerStatefulWidget {
  final int goalId;
  const GoalDetailScreen({super.key, required this.goalId});

  @override
  ConsumerState<GoalDetailScreen> createState() => _GoalDetailScreenState();
}

class _GoalDetailScreenState extends ConsumerState<GoalDetailScreen> {
  late ConfettiController _confetti;

  bool _poppedOnMissingGoal = false;

  @override
  void initState() {
    super.initState();
    _confetti = ConfettiController(duration: const Duration(seconds: 2));
  }

  @override
  void dispose() {
    _confetti.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final goalAsync = ref.watch(goalByIdProvider(widget.goalId));

    return goalAsync.when(
      loading: () => Scaffold(
        backgroundColor: cs.background,
        appBar: AppBar(),
        body: AdaptivePage(
            child: const Center(child: CircularProgressIndicator())),
      ),
      error: (e, _) => Scaffold(
        body: AdaptivePage(child: Center(child: Text('Error: $e'))),
      ),
      data: (goal) {
        if (goal == null) {
          // Guard so repeated rebuilds during the exit transition can't
          // schedule a second pop (which would pop the goals list too).
          if (!_poppedOnMissingGoal) {
            _poppedOnMissingGoal = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted) context.pop();
            });
          }
          return const Scaffold(body: AdaptivePage(child: SizedBox.shrink()));
        }
        return _GoalDetailBody(
          goal: goal,
          confettiController: _confetti,
        );
      },
    );
  }
}

class _GoalDetailBody extends ConsumerWidget {
  final Goal goal;
  final ConfettiController confettiController;

  const _GoalDetailBody({
    required this.goal,
    required this.confettiController,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final goalColor = Color(goal.colorHex);

    return WalkthroughTrigger(
      flow: Tours.goalDetail,
      steps: Tours.goalDetailSteps,
      child: Scaffold(
        backgroundColor: cs.background,
        body: AdaptivePage(
            child: Stack(
          children: [
            CustomScrollView(
              slivers: [
                // ── AppBar ──────────────────────────────────────
                SliverAppBar(
                  // Taller when system text is larger or the screen is
                  // narrow, so the name, counts and chips still fit.
                  expandedHeight: 200 +
                      (MediaQuery.textScalerOf(context).scale(100) - 100) +
                      (MediaQuery.sizeOf(context).width < 360 ? 24 : 0),
                  pinned: true,
                  backgroundColor: cs.background,
                  leading: IconButton(
                    icon: const Icon(Icons.arrow_back_ios_new),
                    onPressed: () => context.pop(),
                  ),
                  actions: [
                    IconButton(
                      icon: const Icon(Icons.center_focus_strong_outlined),
                      tooltip: 'Focus Mode',
                      onPressed: () => context.push('/focus/${goal.id}'),
                    ),
                    IconButton(
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => showAdaptiveSheet(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        builder: (_) => CreateEditGoalSheet(goal: goal),
                      ),
                    ),
                    ItemActionsButton(
                      title: goal.name,
                      size: 24,
                      actions: () => [
                        ItemAction(
                          label: 'Edit',
                          icon: Icons.edit_outlined,
                          onSelected: () => showAdaptiveSheet(
                            context: context,
                            isScrollControlled: true,
                            backgroundColor: Colors.transparent,
                            builder: (_) => CreateEditGoalSheet(goal: goal),
                          ),
                        ),
                        ItemAction(
                          label: 'Add milestone',
                          icon: Icons.add_road_rounded,
                          onSelected: () => _addMilestone(context),
                        ),
                        ItemAction(
                          label: goal.isArchived ? 'Unarchive' : 'Archive',
                          icon: goal.isArchived
                              ? Icons.unarchive_outlined
                              : Icons.archive_outlined,
                          onSelected: () =>
                              _handleMenu(context, ref, 'archive'),
                        ),
                        ItemAction(
                          label: 'Delete',
                          icon: Icons.delete_outline,
                          destructive: true,
                          onSelected: () => _handleMenu(context, ref, 'delete'),
                        ),
                      ],
                    ),
                  ],
                  flexibleSpace: FlexibleSpaceBar(
                    background: WalkTarget(
                      id: 'goal.header',
                      child: _GoalHeroHeader(
                        goal: goal,
                        goalColor: goalColor,
                      ),
                    ),
                  ),
                ),

                SliverToBoxAdapter(
                  child: WalkTarget(
                    id: 'goal.pace',
                    child: GoalPaceCard(
                      goalId: goal.id,
                      targetDate: goal.targetDate,
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                    child: GoalCoachSection(goalId: goal.id),
                  ),
                ),

                // ── Milestones ───────────────────────────────────
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Milestones',
                            style: tt.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        WalkTarget(
                          id: 'goal.addMilestone',
                          child: TextButton.icon(
                            icon: const Icon(Icons.add, size: 18),
                            label: const Text('Add'),
                            onPressed: () => _addMilestone(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                _MilestonesList(
                  goalId: goal.id,
                  goalColor: goalColor,
                  onMilestoneComplete: () {
                    SoundService.instance.play(Sfx.fanfare);
                    confettiController.play();
                  },
                ),

                const SliverToBoxAdapter(child: SizedBox(height: 100)),
              ],
            ),

            // ── Confetti ─────────────────────────────────────────
            Align(
              alignment: Alignment.topCenter,
              child: ConfettiWidget(
                confettiController: confettiController,
                blastDirectionality: BlastDirectionality.explosive,
                shouldLoop: false,
                numberOfParticles: 30,
                gravity: 0.3,
                colors: const [
                  Color(0xFF5B9CF6),
                  Color(0xFF34D399),
                  Color(0xFFFBBF24),
                  Color(0xFFF472B6),
                  Color(0xFFA78BFA),
                ],
              ),
            ),
          ],
        )),
      ),
    );
  }

  void _addMilestone(BuildContext context) {
    showAdaptiveSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CreateEditMilestoneSheet(goalId: goal.id),
    );
  }

  Future<void> _handleMenu(
      BuildContext context, WidgetRef ref, String action) async {
    if (action == 'archive') {
      if (goal.isArchived) {
        if (!await PremiumGate.ensureGoalSlot(context, ref)) return;
        await GoalRepository.instance.unarchive(goal.id);
      } else {
        await GoalRepository.instance.archive(goal.id);
      }
    } else if (action == 'delete') {
      final ok = await ConfirmationDialog.show(
        context,
        title: 'Delete Goal',
        message: 'Delete "${goal.name}" and all its data?',
      );
      if (ok && context.mounted) {
        await GoalRepository.instance.delete(goal.id);
        // No explicit pop here: the goal stream emits null after the
        // delete and the screen pops itself exactly once. Popping here as
        // well used to throw the user back two screens.
      }
    }
  }
}

// ── Hero header ───────────────────────────────────────────

class _GoalHeroHeader extends ConsumerWidget {
  final Goal goal;
  final Color goalColor;

  const _GoalHeroHeader({required this.goal, required this.goalColor});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final milestonesAsync = ref.watch(milestonesForGoalProvider(goal.id));
    final progress = milestonesAsync.when(
      loading: () => const _DetailProgress(0, 0, 0, 0),
      error: (_, __) => const _DetailProgress(0, 0, 0, 0),
      data: (milestones) {
        int total = 0;
        int done = 0;
        final completedDates = <DateTime>[];

        for (final ms in milestones) {
          final tasks =
              ref.watch(tasksForMilestoneProvider(ms.id)).valueOrNull ??
                  const <Task>[];
          total += tasks.length;
          for (final task in tasks) {
            if (task.isCompleted) {
              done++;
              if (task.completedAt != null)
                completedDates.add(task.completedAt!);
            }
          }
        }

        return _DetailProgress(
          ProgressUtils.goalProgress(totalTasks: total, completedTasks: done),
          done,
          total,
          ProgressUtils.calculateStreak(completedDates),
        );
      },
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 90, 20, 20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            goalColor.withOpacity(0.15),
            cs.background,
          ],
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Progress ring
          ProgressRing(
            percent: progress.percent,
            color: goalColor,
            size: 80,
            strokeWidth: 7,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${(progress.percent * 100).toInt()}%',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: goalColor,
                  ),
                ),
              ],
            ),
          ).animate().scale(duration: 600.ms, curve: Curves.easeOutBack),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Text(goal.emoji, style: const TextStyle(fontSize: 24)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        goal.name,
                        style: tt.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700, height: 1.2),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${progress.done}/${progress.total} tasks done',
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (progress.streak > 0) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFB923C).withOpacity(0.15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '🔥 ${progress.streak}d streak',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFFFB923C),
                          ),
                        ),
                      ),
                    ],
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: goalColor.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        AppDateUtils.daysUntilLabel(goal.targetDate),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: goalColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Milestones list ───────────────────────────────────────

class _MilestonesList extends ConsumerStatefulWidget {
  final int goalId;
  final Color goalColor;
  final VoidCallback onMilestoneComplete;

  const _MilestonesList({
    required this.goalId,
    required this.goalColor,
    required this.onMilestoneComplete,
  });

  @override
  ConsumerState<_MilestonesList> createState() => _MilestonesListState();
}

class _MilestonesListState extends ConsumerState<_MilestonesList> {
  final Map<int, bool> _expanded = {};

  int? _currentMilestoneId(List<Milestone> milestones) {
    for (final ms in milestones) {
      final tasks = ref.watch(tasksForMilestoneProvider(ms.id)).valueOrNull;
      if (tasks == null) return null;
      if (tasks.isEmpty || tasks.any((t) => !t.isCompleted)) return ms.id;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final msAsync = ref.watch(milestonesForGoalProvider(widget.goalId));

    return msAsync.when(
      loading: () => const SliverToBoxAdapter(
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) =>
          SliverToBoxAdapter(child: Center(child: Text('Error: $e'))),
      data: (milestones) {
        if (milestones.isEmpty) {
          return SliverToBoxAdapter(
            child: EmptyState(
              emoji: '🗺️',
              title: 'No milestones yet',
              subtitle: 'Break your goal into milestones to track progress.',
            ),
          );
        }
        return SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          sliver: SliverReorderableList(
            itemCount: milestones.length,
            onReorder: (oldIndex, newIndex) async {
              final list = [...milestones];
              if (newIndex > oldIndex) newIndex--;
              final item = list.removeAt(oldIndex);
              list.insert(newIndex, item);
              await MilestoneRepository.instance.reorder(list);
            },
            itemBuilder: (context, i) {
              final ms = milestones[i];
              // The first milestone with work left is open unless the user
              // closed it: a goal page with every milestone shut showed no
              // tasks at all.
              final currentId = _currentMilestoneId(milestones);
              final card = _MilestoneCard(
                index: i,
                goalId: widget.goalId,
                milestone: ms,
                goalColor: widget.goalColor,
                onComplete: widget.onMilestoneComplete,
                isExpanded: _expanded[ms.id] ?? ms.id == currentId,
                onToggle: () => setState(
                  () => _expanded[ms.id] =
                      !(_expanded[ms.id] ?? ms.id == currentId),
                ),
              );
              return KeyedSubtree(
                key: ValueKey(ms.id),
                child: i == 0
                    ? WalkTarget(id: 'goal.milestone', child: card)
                    : card,
              );
            },
          ),
        );
      },
    );
  }
}

// ── Milestone card ────────────────────────────────────────

class _MilestoneCard extends ConsumerWidget {
  final int index;
  final int goalId;
  final Milestone milestone;
  final Color goalColor;
  final VoidCallback onComplete;
  final bool isExpanded;
  final VoidCallback onToggle;

  const _MilestoneCard({
    required this.index,
    required this.goalId,
    required this.milestone,
    required this.goalColor,
    required this.onComplete,
    required this.isExpanded,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tasksAsync = ref.watch(tasksForMilestoneProvider(milestone.id));

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ItemSwipeActions(
        itemKey: ValueKey(milestone.id),
        onEdit: () => _editMilestone(context),
        onDelete: () => _deleteMilestone(context),
        child: Container(
          decoration: BoxDecoration(
            color: cs.surfaceVariant,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: cs.outline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Milestone header ────────────────────────────
              InkWell(
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(14)),
                onTap: onToggle,
                onLongPress: () => showItemActions(context,
                    title: milestone.title, actions: _actions(context)),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: tasksAsync.when(
                    loading: () => _MilestoneHeader(
                      milestone: milestone,
                      goalColor: goalColor,
                      expanded: isExpanded,
                      done: 0,
                      total: 0,
                      index: index,
                      actions: () => _actions(context),
                    ),
                    error: (_, __) => Text(milestone.title),
                    data: (tasks) {
                      final done = tasks.where((t) => t.isCompleted).length;
                      final total = tasks.length;
                      return _MilestoneHeader(
                        milestone: milestone,
                        goalColor: goalColor,
                        expanded: isExpanded,
                        done: done,
                        total: total,
                        index: index,
                        actions: () => _actions(context),
                      );
                    },
                  ),
                ),
              ),

              // ── Tasks ────────────────────────────────────────
              AnimatedSize(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                alignment: Alignment.topCenter,
                child: isExpanded
                    ? tasksAsync.when(
                        loading: () => const Padding(
                          padding: EdgeInsets.all(16),
                          child: CircularProgressIndicator(),
                        ),
                        error: (_, __) => const SizedBox.shrink(),
                        data: (tasks) => _TasksList(
                          tasks: tasks,
                          milestone: milestone,
                          goalColor: goalColor,
                          onComplete: onComplete,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<ItemAction> _actions(BuildContext context) => [
        ItemAction(
          label: 'Edit',
          icon: Icons.edit_outlined,
          onSelected: () => _editMilestone(context),
        ),
        ItemAction(
          label: 'Add task',
          icon: Icons.add_task_rounded,
          onSelected: () => showAdaptiveSheet(
            context: context,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            builder: (_) => CreateEditTaskSheet(
              milestoneId: milestone.id,
              goalColor: goalColor,
            ),
          ),
        ),
        ItemAction(
          label: 'Delete',
          icon: Icons.delete_outline,
          destructive: true,
          onSelected: () => _deleteMilestone(context),
        ),
      ];

  void _editMilestone(BuildContext context) {
    showAdaptiveSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CreateEditMilestoneSheet(
        goalId: goalId,
        milestone: milestone,
      ),
    );
  }

  Future<void> _deleteMilestone(BuildContext context) async {
    final ok = await ConfirmationDialog.show(
      context,
      title: 'Delete Milestone',
      message:
          'Delete "${milestone.title}" and all its tasks? This cannot be undone.',
    );
    if (ok) {
      await MilestoneRepository.instance.delete(milestone.id);
    }
  }
}

class _MilestoneHeader extends StatelessWidget {
  final Milestone milestone;
  final Color goalColor;
  final bool expanded;
  final int done;
  final int total;
  final int index;
  final List<ItemAction> Function() actions;

  const _MilestoneHeader({
    required this.milestone,
    required this.goalColor,
    required this.expanded,
    required this.done,
    required this.total,
    required this.index,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final percent = total == 0 ? 0.0 : done / total;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(milestone.title,
                      style:
                          tt.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                  if (milestone.theme.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: goalColor.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        milestone.theme,
                        style: TextStyle(
                          fontSize: 11,
                          color: goalColor,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Text(
              '$done/$total',
              style: tt.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: goalColor,
              ),
            ),
            Icon(
              expanded ? Icons.expand_less : Icons.expand_more,
              color: cs.onSurfaceVariant,
              size: 20,
            ),
            ItemDragHandle(index: index),
          ],
        ),
        const SizedBox(height: 8),
        ProgressBar(percent: percent, color: goalColor, height: 4),
      ],
    );
  }
}

// ── Tasks list inside milestone ───────────────────────────

class _TasksList extends ConsumerWidget {
  final List<Task> tasks;
  final Milestone milestone;
  final Color goalColor;
  final VoidCallback onComplete;

  const _TasksList({
    required this.tasks,
    required this.milestone,
    required this.goalColor,
    required this.onComplete,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Divider(height: 1, color: cs.outline),
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          onReorder: (oldIndex, newIndex) async {
            final list = [...tasks];
            if (newIndex > oldIndex) newIndex--;
            final item = list.removeAt(oldIndex);
            list.insert(newIndex, item);
            await TaskRepository.instance.reorder(list);
          },
          itemCount: tasks.length,
          itemBuilder: (context, i) {
            final task = tasks[i];
            return KeyedSubtree(
              key: ValueKey(task.id),
              child: _TaskRow(
                index: i,
                task: task,
                goalColor: goalColor,
                onComplete: onComplete,
              ),
            );
          },
        ),
        // Add task button
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: GestureDetector(
            onTap: () => _openAddTask(context),
            child: Row(
              children: [
                Icon(Icons.add_circle_outline, size: 18, color: cs.primary),
                const SizedBox(width: 8),
                Text('Add task',
                    style: TextStyle(
                      fontSize: 13,
                      color: cs.primary,
                      fontWeight: FontWeight.w500,
                    )),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _openAddTask(BuildContext context) {
    showAdaptiveSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) =>
          CreateEditTaskSheet(milestoneId: milestone.id, goalColor: goalColor),
    );
  }
}

// ── Task row ──────────────────────────────────────────────

class _TaskRow extends ConsumerWidget {
  final int index;
  final Task task;
  final Color goalColor;
  final VoidCallback onComplete;

  const _TaskRow({
    required this.index,
    required this.task,
    required this.goalColor,
    required this.onComplete,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return ItemSwipeActions(
      itemKey: ValueKey(task.id),
      radius: 0,
      onEdit: () => _openEdit(context),
      onDelete: () => _deleteTask(context),
      child: InkWell(
        onTap: () => _openEdit(context),
        onLongPress: () => showItemActions(context,
            title: task.text, actions: _actions(context, ref)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedCheckbox(
                checked: task.isCompleted,
                color: goalColor,
                onToggle: () => _toggleTask(ref),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.text,
                      style: tt.bodyMedium?.copyWith(
                        decoration: task.isCompleted
                            ? TextDecoration.lineThrough
                            : null,
                        color: task.isCompleted
                            ? cs.onSurfaceVariant
                            : cs.onBackground,
                      ),
                    ),
                    if (task.note != null && task.note!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        task.note!,
                        style: tt.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              if (!task.isCompleted && task.dueDate != null)
                _DueChip(due: task.dueDate!),
              // Priority dot
              if (task.repeat != null)
                const Padding(
                  padding: EdgeInsets.only(left: 4, right: 2),
                  child: Icon(Icons.repeat_rounded, size: 15),
                ),
              _PriorityDot(priority: task.priority),
              // Note icon
              if (task.note != null && task.note!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child:
                      Icon(Icons.notes, size: 14, color: cs.onSurfaceVariant),
                ),
              ItemDragHandle(index: index),
            ],
          ),
        ),
      ),
    );
  }

  List<ItemAction> _actions(BuildContext context, WidgetRef ref) => [
        ItemAction(
          label: 'Edit',
          icon: Icons.edit_outlined,
          onSelected: () => _openEdit(context),
        ),
        ItemAction(
          label: task.isCompleted ? 'Mark as not done' : 'Mark as done',
          icon: task.isCompleted
              ? Icons.radio_button_unchecked_rounded
              : Icons.check_circle_outline_rounded,
          onSelected: () => _toggleTask(ref),
        ),
        ItemAction(
          label: 'Delete',
          icon: Icons.delete_outline,
          destructive: true,
          onSelected: () => _deleteTask(context),
        ),
      ];

  Future<void> _toggleTask(WidgetRef ref) async {
    final wasCompleted = task.isCompleted;
    HapticFeedback.lightImpact();
    await TaskRepository.instance.toggleComplete(task.id);
    if (!wasCompleted) {
      HapticFeedback.mediumImpact();
      // Check if milestone is now complete
      final tasks = await TaskRepository.instance
          .getForMilestone(task.milestone.value?.id ?? 0);
      if (tasks.isNotEmpty && tasks.every((t) => t.isCompleted)) {
        HapticFeedback.heavyImpact();
        onComplete();
      }
    }
  }

  Future<void> _deleteTask(BuildContext context) async {
    final ok = await ConfirmationDialog.show(
      context,
      title: 'Delete Task',
      message: 'Delete this task? This cannot be undone.',
    );
    if (ok) await TaskRepository.instance.delete(task.id);
  }

  void _openEdit(BuildContext context) {
    showAdaptiveSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CreateEditTaskSheet(
        milestoneId: task.milestone.value?.id ?? 0,
        goalColor: goalColor,
        task: task,
      ),
    );
  }
}

// ── Priority dot ──────────────────────────────────────────

class _PriorityDot extends StatelessWidget {
  final int priority;
  const _PriorityDot({required this.priority});

  @override
  Widget build(BuildContext context) {
    final color = switch (priority) {
      2 => const Color(0xFFF87171),
      1 => const Color(0xFFFBBF24),
      _ => Theme.of(context).colorScheme.outline,
    };
    return Container(
      width: 8,
      height: 8,
      margin: const EdgeInsets.only(top: 4, left: 4),
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

// ── Progress provider for goal detail ─────────────────────

class _DetailProgress {
  final double percent;
  final int done;
  final int total;
  final int streak;
  const _DetailProgress(this.percent, this.done, this.total, this.streak);
}

/// "Today", "Overdue", "Tomorrow" or a short date, on an open task.
class _DueChip extends StatelessWidget {
  const _DueChip({required this.due});

  final DateTime due;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final days = AppDateUtils.daysUntil(due);
    final (label, color) = switch (days) {
      < 0 => ('Overdue', cs.error),
      0 => ('Today', const Color(0xFFE08A00)),
      1 => ('Tomorrow', cs.primary),
      _ => (AppDateUtils.formatShortDate(due), cs.onSurfaceVariant),
    };
    return Container(
      margin: const EdgeInsets.only(left: 6, top: 1),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style:
            TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color),
      ),
    );
  }
}
