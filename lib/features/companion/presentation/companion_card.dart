import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/gamification/progress_engine.dart';
import '../../../core/services/habit_checkin_service.dart';
import '../../../core/services/shared_preferences_provider.dart';
import '../../pet/domain/pet_domain.dart';
import '../../pet/presentation/pet_avatar.dart';
import '../../pet/providers/pet_provider.dart';
import '../providers/companion_provider.dart';
import '../../../core/services/sound_service.dart';

/// The top of the Today tab: your pet inside the perfect-day ring, one line
/// on how today is going, and your coins and streak. Tapping opens the Pet
/// tab, where coins are spent on food and supplies.
class CompanionCard extends ConsumerStatefulWidget {
  const CompanionCard({super.key, this.streak = 0, this.animate = true});

  final int streak;

  /// Off in tests, where the pet's idle loop would never let a frame settle.
  final bool animate;

  @override
  ConsumerState<CompanionCard> createState() => _CompanionCardState();
}

class _CompanionCardState extends ConsumerState<CompanionCard> {
  static const _celebratedKey = 'perfect_day_celebrated';
  static const _levelSeenKey = 'level_seen';

  final _confetti = ConfettiController(duration: const Duration(seconds: 2));

  @override
  void dispose() {
    _confetti.dispose();
    super.dispose();
  }

  /// Celebrates a perfect day and a level-up once each, never on every
  /// rebuild or relaunch.
  void _maybeCelebrate(GameState state) {
    final prefs = ref.read(sharedPreferencesProvider);
    final todayKey = HabitCheckinService.dayKeyFor(DateTime.now());
    final messenger = ScaffoldMessenger.maybeOf(context);
    final router = GoRouter.maybeOf(context);

    if (state.isPerfectToday && prefs.getString(_celebratedKey) != todayKey) {
      prefs.setString(_celebratedKey, todayKey);
      HapticFeedback.heavyImpact();
      SoundService.instance.play(Sfx.fanfare);
      _confetti.play();
      messenger?.showSnackBar(SnackBar(
        content: Text(
          'Perfect day! +${XpRules.perfectDay} XP '
          '(+${XpRules.perfectDay ~/ xpPerCoin} coins).',
        ),
        duration: const Duration(seconds: 6),
        action: router == null
            ? null
            : SnackBarAction(
                label: 'Share',
                onPressed: () => router.push('/share?period=day'),
              ),
      ));
    }

    final seen = prefs.getInt(_levelSeenKey);
    final level = state.level.level;
    if (seen == null) {
      prefs.setInt(_levelSeenKey, level);
    } else if (level > seen) {
      prefs.setInt(_levelSeenKey, level);
      SoundService.instance.play(Sfx.fanfare);
      _confetti.play();
      messenger?.showSnackBar(SnackBar(
        content:
            Text('Level up! You are now Level $level · ${state.level.title}.'),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<GameState>>(gameStateProvider, (_, next) {
      final value = next.valueOrNull;
      if (value != null) _maybeCelebrate(value);
    });

    final async = ref.watch(gameStateProvider);
    final pet = ref.watch(petViewProvider);
    final coins = ref.watch(coinBalanceProvider);

    return async.when(
      skipLoadingOnReload: true,
      loading: () => const SizedBox(height: 132),
      error: (_, __) => const SizedBox.shrink(),
      data: (state) => Stack(
        alignment: Alignment.topCenter,
        children: [
          _CardBody(
            state: state,
            pet: pet,
            coins: coins,
            streak: widget.streak,
            animate: widget.animate,
          ),
          ConfettiWidget(
            confettiController: _confetti,
            blastDirectionality: BlastDirectionality.explosive,
            numberOfParticles: 24,
            shouldLoop: false,
          ),
        ],
      ),
    );
  }
}

class _CardBody extends StatelessWidget {
  const _CardBody({
    required this.state,
    required this.pet,
    required this.coins,
    required this.streak,
    required this.animate,
  });

  final GameState state;
  final PetState? pet;
  final int coins;
  final int streak;
  final bool animate;

  static const _green = Color(0xFF10B981);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final perfect = state.isPerfectToday;
    final ringColor = perfect ? _green : cs.primary;
    final pet = this.pet;
    final urgent = pet?.urgentNeed;

    // One line that says the single most useful thing right now. The pet's
    // face and animations already show its mood and needs.
    final String title;
    final String status;
    final Color statusColor;
    if (pet == null) {
      title = 'Adopt a pet';
      status = 'Get things done to earn coins and look after a companion.';
      statusColor = cs.onSurfaceVariant;
    } else if (urgent != null) {
      title = pet.name;
      final need =
          urgent.complaint[0].toUpperCase() + urgent.complaint.substring(1);
      status = coins >= 3
          ? '$need — tap to help'
          : '$need — finish a task to earn coins';
      statusColor = cs.error;
    } else if (perfect) {
      title = pet.name;
      status = 'Perfect day! 🎉';
      statusColor = _green;
    } else {
      title = pet.name;
      status = state.totalToday == 0
          ? 'Nothing planned yet today'
          : '${state.doneToday} of ${state.totalToday} done today';
      statusColor = cs.onSurfaceVariant;
    }

    final halo = pet == null
        ? cs.primary.withValues(alpha: 0.1)
        : dark
            ? Color.lerp(speciesInfo[pet.species]!.body, cs.surface, 0.78)!
            : Color.lerp(speciesInfo[pet.species]!.belly, Colors.white, 0.1)!;

    return Material(
      color: cs.surfaceContainerHighest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: urgent != null
              ? cs.error.withValues(alpha: 0.45)
              : perfect
                  ? _green.withValues(alpha: 0.5)
                  : cs.outline,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.go('/pet'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
          child: Row(
            children: [
              // ── Pet in the day ring ──────────────────────
              SizedBox(
                width: 104,
                height: 104,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: 86,
                      height: 86,
                      decoration:
                          BoxDecoration(color: halo, shape: BoxShape.circle),
                    ),
                    SizedBox.expand(
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(end: state.ringProgress),
                        duration: const Duration(milliseconds: 600),
                        curve: Curves.easeOutCubic,
                        builder: (_, value, __) => CircularProgressIndicator(
                          value: value,
                          strokeWidth: 6,
                          strokeCap: StrokeCap.round,
                          backgroundColor: cs.outline.withValues(alpha: 0.35),
                          valueColor: AlwaysStoppedAnimation(ringColor),
                        ),
                      ),
                    ),
                    if (pet != null)
                      PetAvatar(
                        species: pet.species,
                        mood: pet.mood,
                        needs: pet.needs,
                        size: 84,
                        animate: animate,
                      )
                    else
                      Icon(Icons.pets_rounded, size: 36, color: cs.primary),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              // ── Name, status, two pills ──────────────────
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          tt.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      status,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodyMedium?.copyWith(
                        color: statusColor,
                        fontWeight: urgent != null || perfect
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                    ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          _Pill(
                            text: '🪙 $coins',
                            color: const Color(0xFFD97706),
                          ),
                          if (streak > 0) ...[
                            const SizedBox(width: 6),
                            _Pill(
                              text: '🔥 $streak',
                              color: const Color(0xFFEA580C),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}
