import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../../core/services/shared_preferences_provider.dart';
import '../../../../shared/widgets/grouped_list.dart';
import '../../../ai_coach/presentation/coach_ui.dart';
import '../../../ai_coach/presentation/daily_briefing_card.dart';
import '../../../ai_coach/providers/ai_coach_provider.dart';

/// The AI daily briefing: one card, collapsed to its header until asked for.
///
/// Collapsed by default so it never pushes the user's own habits and tasks
/// off the first screen, and because the body is only built once expanded,
/// the briefing request is not even issued for people who never open it.
/// Only shown when the coach is available (see the dashboard).
class CollapsibleBriefing extends ConsumerStatefulWidget {
  const CollapsibleBriefing({super.key});

  @override
  ConsumerState<CollapsibleBriefing> createState() =>
      _CollapsibleBriefingState();
}

class _CollapsibleBriefingState extends ConsumerState<CollapsibleBriefing> {
  static const _prefsKey = 'dashboard_briefing_expanded';

  late bool _expanded =
      ref.read(sharedPreferencesProvider).getBool(_prefsKey) ?? false;

  Future<void> _toggle() async {
    setState(() => _expanded = !_expanded);
    // Remembered, so someone who reads it daily is not re-opening it every
    // morning — but the default stays closed.
    await ref.read(sharedPreferencesProvider).setBool(_prefsKey, _expanded);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // Only watched once open, so a closed card never triggers a request.
    final loading = _expanded && ref.watch(dailyBriefingProvider).isLoading;

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: _toggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
              child: CoachHeader(
                title: 'Daily briefing',
                subtitle: _expanded ? null : 'Your coach\'s plan for today',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_expanded)
                      IconButton(
                        tooltip: 'New briefing',
                        visualDensity: VisualDensity.compact,
                        onPressed: loading
                            ? null
                            : () => ref
                                .read(dailyBriefingProvider.notifier)
                                .refresh(),
                        icon: const Icon(Icons.refresh_rounded, size: 20),
                      ),
                    AnimatedRotation(
                      turns: _expanded ? 0.5 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Icon(Icons.keyboard_arrow_down_rounded,
                            color: cs.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _expanded
                ? const Padding(
                    padding: EdgeInsets.fromLTRB(14, 0, 14, 14),
                    child: DailyBriefingCard(),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}
