import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/ai/gemini_service.dart';
import '../../../core/ai/ai_access.dart';
import '../../ai_coach/presentation/coach_ui.dart';
import '../../premium/providers/premium_provider.dart';
import '../providers/ai_goal_provider.dart';
import '../../../core/layout/adaptive_sheet.dart';

Future<int?> showAiGoalSheet(BuildContext context) {
  return showAdaptiveSheet<int>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    builder: (_) => const AiGoalSheet(),
  );
}

/// Starter ideas shown as chips: a short label, and the fuller sentence it
/// fills in. Broad on purpose; most people aren't here for interview prep.
const aiGoalSuggestions = <String, String>{
  'Learn Spanish':
      'I want to hold a 15-minute conversation in Spanish within 3 months, starting from zero',
  'Run a 5K': 'I want to go from no running to finishing a 5K in 8 weeks',
  'Get a new job':
      'I want to land a better job in my field within 3 months: CV, portfolio, applications and interview prep',
  'Start a side business':
      'I want to launch a small online side business and get my first 10 customers in 3 months',
  'Learn to code':
      'I want to learn programming from scratch and build my first real project in 4 months',
  'Get fit':
      'I want to get fit and build a consistent workout habit over the next 12 weeks',
};

const _suggestionIcons = <String, IconData>{
  'Learn Spanish': Icons.translate_rounded,
  'Run a 5K': Icons.directions_run_rounded,
  'Get a new job': Icons.work_outline_rounded,
  'Start a side business': Icons.storefront_outlined,
  'Learn to code': Icons.code_rounded,
  'Get fit': Icons.fitness_center_rounded,
};

class AiGoalSheet extends ConsumerStatefulWidget {
  const AiGoalSheet({super.key});

  @override
  ConsumerState<AiGoalSheet> createState() => _AiGoalSheetState();
}

class _AiGoalSheetState extends ConsumerState<AiGoalSheet> {
  static const _gradient = LinearGradient(
    colors: [Color(0xFF5B9CF6), Color(0xFFA78BFA)],
  );

  static const _loadingMessages = <String>[
    'Reading your goal…',
    'Choosing milestones…',
    'Breaking them into tasks…',
    'Putting it in order…',
    'Almost there…',
  ];

  final _promptController = TextEditingController();
  final _expandedMilestones = <int>{0};
  Timer? _timer;
  int _elapsed = 0;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final state = ref.read(aiGoalGeneratorProvider);
    _promptController.text = state.prompt;
    // Opened with a plan already being built (from onboarding): the
    // listener in build() only sees changes, so start the ticker here.
    if (state.status == AiGenerationStatus.loading) _startLoadingTicker();
    _promptController.addListener(() {
      ref
          .read(aiGoalGeneratorProvider.notifier)
          .setPrompt(_promptController.text);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _promptController.dispose();
    super.dispose();
  }

  void _startLoadingTicker() {
    _timer?.cancel();
    _elapsed = 0;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _elapsed++);
    });
  }

  void _stopLoadingTicker() {
    _timer?.cancel();
    _timer = null;
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _tryAgain() {
    final notifier = ref.read(aiGoalGeneratorProvider.notifier);
    final wait = notifier.secondsUntilReady;
    if (wait > 0) {
      _toast('One moment, you can ask again in ${wait}s.');
      return;
    }
    _expandedMilestones
      ..clear()
      ..add(0);
    notifier.generate();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    final goalId =
        await ref.read(aiGoalGeneratorProvider.notifier).saveToDatabase();
    // The sheet can be dismissed while the save runs; ref is unusable then
    // and popping would remove whatever route is now on top.
    if (!mounted) return;
    if (goalId == null) {
      setState(() => _saving = false);
      _toast(ref.read(aiGoalGeneratorProvider).errorMessage ??
          'Could not save the goal. Try again.');
      return;
    }
    navigator.pop(goalId);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(aiGoalGeneratorProvider, (previous, next) {
      if (next.status == AiGenerationStatus.loading) {
        if (_timer == null) _startLoadingTicker();
      } else {
        _stopLoadingTicker();
      }
    });

    final state = ref.watch(aiGoalGeneratorProvider);
    final notifier = ref.read(aiGoalGeneratorProvider.notifier);
    // Free (a few plans a month) or Premium, through the app's server.
    final hasKey = ref.watch(canUseAiPlansProvider);
    final freeLeft = ref.watch(freeAiPlansLeftProvider).valueOrNull;

    return PopScope(
      // Closing mid-save would hide whether the goal was created.
      canPop: !_saving,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 8,
            bottom: 16 + MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Column(
            children: [
              _Header(
                onClose: _saving ? null : () => Navigator.of(context).pop(),
                gradient: _gradient,
                freeLeft: hasKey ? freeLeft : null,
              ),
              const SizedBox(height: 12),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: !hasKey
                      ? _NoApiKeyView(
                          onSignIn: !ref.watch(syncAvailableProvider)
                              ? null
                              : () {
                                  Navigator.of(context).pop();
                                  context.push('/sign-in');
                                },
                          onGoToSettings: () {
                            Navigator.of(context).pop();
                            context.push('/premium');
                          },
                        )
                      : switch (state.status) {
                          AiGenerationStatus.loading => _LoadingView(
                              key: const ValueKey('loading'),
                              gradient: _gradient,
                              elapsed: _elapsed,
                              subtitle: _loadingMessages[
                                  (_elapsed ~/ 4) % _loadingMessages.length],
                            ),
                          AiGenerationStatus.success => _PreviewView(
                              key: const ValueKey('preview'),
                              response: state.result!,
                              saving: _saving,
                              expandedMilestones: _expandedMilestones,
                              onToggleMilestone: (index) {
                                setState(() {
                                  if (!_expandedMilestones.remove(index)) {
                                    _expandedMilestones.add(index);
                                  }
                                });
                              },
                              onEditPrompt: () {
                                notifier.toInput();
                                _promptController.text = state.prompt;
                                _promptController.selection =
                                    TextSelection.collapsed(
                                  offset: _promptController.text.length,
                                );
                              },
                              onTryAgain: _tryAgain,
                              onSave: _save,
                            ),
                          _ => _PromptInputView(
                              key: const ValueKey('input'),
                              controller: _promptController,
                              errorMessage: state.errorMessage,
                              technicalDetails: state.technicalDetails,
                              noPlansLeft: freeLeft == 0,
                              onPickSuggestion: (label) {
                                final prompt = aiGoalSuggestions[label]!;
                                _promptController.text = prompt;
                                _promptController.selection =
                                    TextSelection.collapsed(
                                  offset: prompt.length,
                                );
                              },
                              onGenerate: () {
                                FocusScope.of(context).unfocus();
                                notifier.generate();
                              },
                              gradient: _gradient,
                            ),
                        },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.onClose,
    required this.gradient,
    required this.freeLeft,
  });

  final VoidCallback? onClose;
  final LinearGradient gradient;

  /// Free plans left this month; null for Premium or when unknown.
  final int? freeLeft;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final subtitle = switch (freeLeft) {
      null => 'Milestones and tasks, built for your goal',
      0 => 'No AI plans left this month · renews on the 1st',
      1 => '1 AI plan left this month',
      final n => '$n AI plans left this month',
    };
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            gradient: gradient,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(Icons.auto_awesome, color: Colors.white, size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Plan with AI',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.bodySmall?.copyWith(
                  color: freeLeft == 0 ? cs.error : cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Close',
          onPressed: onClose,
          icon: const Icon(Icons.close_rounded),
        ),
      ],
    );
  }
}

class _NoApiKeyView extends StatelessWidget {
  const _NoApiKeyView({required this.onSignIn, required this.onGoToSettings});

  /// Null in a build with no accounts, where there is no AI at all.
  final VoidCallback? onSignIn;
  final VoidCallback onGoToSettings;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;

    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CoachMark(size: 52),
            const SizedBox(height: 12),
            Text(
              onSignIn == null
                  ? 'AI isn\'t available in this build'
                  : 'Let AI build your plan',
              style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              onSignIn == null
                  ? 'You can still paste a plan or start from a template.'
                  : 'Sign in to get a few AI-built plans every month. No '
                      'payment needed.',
              style: tt.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            if (onSignIn != null)
              FilledButton.icon(
                onPressed: onSignIn,
                icon: const Icon(Icons.login_rounded),
                label: const Text('Sign in'),
              ),
            TextButton(
              onPressed: onGoToSettings,
              child: const Text('See Premium'),
            ),
          ],
        ),
      ),
    );
  }
}

class _PromptInputView extends ConsumerWidget {
  const _PromptInputView({
    super.key,
    required this.controller,
    required this.errorMessage,
    required this.technicalDetails,
    required this.noPlansLeft,
    required this.onPickSuggestion,
    required this.onGenerate,
    required this.gradient,
  });

  final TextEditingController controller;
  final String? errorMessage;
  final String? technicalDetails;
  final bool noPlansLeft;
  final ValueChanged<String> onPickSuggestion;
  final VoidCallback onGenerate;
  final LinearGradient gradient;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final prompt = ref.watch(aiGoalGeneratorProvider).prompt;
    final trimmed = prompt.trim();
    final tooShort = trimmed.isNotEmpty && trimmed.length < 10;
    final canGenerate = trimmed.length >= 10 && !noPlansLeft;
    final error = errorMessage;

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'What do you want to achieve?',
                  style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  'Say where you are now, where you want to be and by when.',
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: controller,
                  minLines: 4,
                  maxLines: 7,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    hintText: 'e.g. I want to run my first 5K in 8 weeks, '
                        'starting from zero',
                    filled: true,
                    fillColor:
                        cs.surfaceContainerHighest.withValues(alpha: 0.5),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: cs.primary, width: 1.5),
                    ),
                    helperText: tooShort
                        ? 'Add a little more detail (at least 10 characters)'
                        : null,
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Or start from an idea',
                  style: tt.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final label in aiGoalSuggestions.keys)
                      ActionChip(
                        avatar: Icon(_suggestionIcons[label], size: 18),
                        label: Text(label),
                        onPressed: () => onPickSuggestion(label),
                      ),
                  ],
                ),
                if (error != null && error.isNotEmpty)
                  _ErrorBox(
                    message: error,
                    technicalDetails: technicalDetails,
                    onRetry:
                        error.contains('No AI access') ? null : onGenerate,
                  ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
        _GradientButton(
          onPressed: canGenerate ? onGenerate : null,
          gradient: gradient,
          icon: Icons.auto_awesome,
          label: 'Build my roadmap',
        ),
        const SizedBox(height: 8),
        Text(
          'AI can make mistakes. You can edit everything after saving.',
          textAlign: TextAlign.center,
          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({
    required this.message,
    required this.technicalDetails,
    required this.onRetry,
  });

  final String message;
  final String? technicalDetails;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // Raw error details help while developing; users only see the message.
    final details = technicalDetails?.trim() ?? '';
    final showDetails = !kReleaseMode && details.isNotEmpty;
    return Container(
      margin: const EdgeInsets.only(top: 16),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(
        color: cs.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.error.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.error_outline_rounded, color: cs.error, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(message, style: TextStyle(color: cs.error))),
              if (onRetry != null)
                TextButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ),
          if (showDetails)
            Padding(
              padding: const EdgeInsets.only(top: 6, right: 8),
              child: SelectableText(
                details,
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11),
              ),
            ),
        ],
      ),
    );
  }
}

class _LoadingView extends StatelessWidget {
  const _LoadingView({
    super.key,
    required this.gradient,
    required this.subtitle,
    required this.elapsed,
  });

  final LinearGradient gradient;
  final String subtitle;
  final int elapsed;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 96,
            height: 96,
            child: Stack(
              alignment: Alignment.center,
              children: [
                const SizedBox(
                  width: 96,
                  height: 96,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    color: Color(0xFF5B9CF6),
                  ),
                ),
                ShaderMask(
                  shaderCallback: gradient.createShader,
                  child: const Icon(Icons.auto_awesome,
                      size: 40, color: Colors.white),
                )
                    .animate(onPlay: (c) => c.repeat(reverse: true))
                    .scale(
                      begin: const Offset(0.9, 0.9),
                      end: const Offset(1.08, 1.08),
                      duration: 900.ms,
                      curve: Curves.easeInOut,
                    ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'Building your roadmap',
            style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: Text(
              subtitle,
              key: ValueKey(subtitle),
              style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            elapsed < 20
                ? '${elapsed}s · usually under a minute'
                : '${elapsed}s · bigger goals take a little longer',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _PreviewView extends StatelessWidget {
  const _PreviewView({
    super.key,
    required this.response,
    required this.saving,
    required this.expandedMilestones,
    required this.onToggleMilestone,
    required this.onEditPrompt,
    required this.onTryAgain,
    required this.onSave,
  });

  final AiGoalResponse response;
  final bool saving;
  final Set<int> expandedMilestones;
  final ValueChanged<int> onToggleMilestone;
  final VoidCallback onEditPrompt;
  final VoidCallback onTryAgain;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final goalColor = _parseGoalColor(response.goal.colorHex);

    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                goalColor.withValues(alpha: 0.22),
                goalColor.withValues(alpha: 0.06),
              ],
            ),
            border: Border.all(color: goalColor.withValues(alpha: 0.35)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(response.goal.emoji, style: const TextStyle(fontSize: 32)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      response.goal.name,
                      style:
                          tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    if (response.goal.description.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(response.goal.description, style: tt.bodySmall),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (response.goal.durationLabel.isNotEmpty)
                          _Pill(Icons.schedule_rounded,
                              response.goal.durationLabel),
                        _Pill(Icons.flag_outlined,
                            '${response.milestones.length} milestones'),
                        _Pill(Icons.check_circle_outline_rounded,
                            '${response.totalTasks} tasks'),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Text('Milestones',
                style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const Spacer(),
            TextButton.icon(
              onPressed: saving ? null : onEditPrompt,
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('Edit goal'),
            ),
          ],
        ),
        Expanded(
          child: ListView.separated(
            itemCount: response.milestones.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) => _MilestoneCard(
              index: index,
              milestone: response.milestones[index],
              color: goalColor,
              expanded: expandedMilestones.contains(index),
              onTap: () => onToggleMilestone(index),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: saving ? null : onTryAgain,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('New version'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: FilledButton.icon(
                onPressed: saving ? null : onSave,
                icon: saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check_rounded),
                label: Text(saving ? 'Saving…' : 'Save to my goals'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Color _parseGoalColor(String hex) {
    final normalized = hex.trim().replaceFirst('#', '');
    if (normalized.length != 6) return const Color(0xFF5B9CF6);
    return Color(int.tryParse('FF$normalized', radix: 16) ?? 0xFF5B9CF6);
  }
}

class _MilestoneCard extends StatelessWidget {
  const _MilestoneCard({
    required this.index,
    required this.milestone,
    required this.color,
    required this.expanded,
    required this.onTap,
  });

  final int index;
  final AiMilestone milestone;
  final Color color;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Material(
      color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 13,
                    backgroundColor: color.withValues(alpha: 0.2),
                    child: Text(
                      '${index + 1}',
                      style: tt.labelMedium?.copyWith(
                        color: color,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          milestone.title,
                          style: tt.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          [
                            if (milestone.theme.isNotEmpty) milestone.theme,
                            '${milestone.tasks.length} tasks',
                          ].join(' · '),
                          style:
                              tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    duration: const Duration(milliseconds: 200),
                    turns: expanded ? 0.5 : 0,
                    child: Icon(Icons.expand_more_rounded,
                        color: cs.onSurfaceVariant),
                  ),
                ],
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 200),
                alignment: Alignment.topCenter,
                child: !expanded
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(left: 36, top: 6),
                        child: Column(
                          children: [
                            for (final task in milestone.tasks)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: Icon(
                                        Icons.radio_button_unchecked_rounded,
                                        size: 16,
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child:
                                          Text(task.text, style: tt.bodyMedium),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.icon, this.label);

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: cs.surface.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: cs.onSurfaceVariant),
          const SizedBox(width: 4),
          Text(label, style: Theme.of(context).textTheme.labelSmall),
        ],
      ),
    );
  }
}

class _GradientButton extends StatelessWidget {
  const _GradientButton({
    required this.onPressed,
    required this.gradient,
    required this.icon,
    required this.label,
  });

  final VoidCallback? onPressed;
  final LinearGradient gradient;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onPressed == null ? 0.5 : 1,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            gradient: gradient,
            borderRadius: BorderRadius.circular(14),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onPressed,
            child: SizedBox(
              width: double.infinity,
              height: 52,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: Colors.white),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
