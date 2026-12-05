import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/gamification/reward_events.dart';
import '../../features/pet/domain/pet_domain.dart';

/// Wraps the app and shows a small "+10 XP · +2 🪙" pill that rises and fades
/// whenever [RewardEvents] fires, so a tick feels like it earned something.
///
/// Quick ticks in a row add up into one pill instead of stacking several.
class RewardBurstHost extends StatefulWidget {
  const RewardBurstHost({super.key, required this.child});

  final Widget child;

  @override
  State<RewardBurstHost> createState() => _RewardBurstHostState();
}

class _RewardBurstHostState extends State<RewardBurstHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  StreamSubscription<int>? _sub;
  int _xp = 0;

  @override
  void initState() {
    super.initState();
    _sub = RewardEvents.instance.stream.listen(_show);
  }

  void _show(int xp) {
    if (!mounted) return;
    setState(() {
      // Still on screen: add to it rather than restarting from zero.
      _xp = _anim.isAnimating && _anim.value < 0.7 ? _xp + xp : xp;
    });
    _anim.forward(from: 0);
  }

  @override
  void dispose() {
    _sub?.cancel();
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Stack(
      children: [
        widget.child,
        Positioned(
          left: 0,
          right: 0,
          bottom: bottom + 96,
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _anim,
              builder: (context, _) {
                final t = _anim.value;
                if (!_anim.isAnimating || t == 0) {
                  return const SizedBox.shrink();
                }
                // Pop in, hold, then drift up while fading.
                final opacity = t < 0.12
                    ? t / 0.12
                    : t > 0.65
                        ? (1 - (t - 0.65) / 0.35).clamp(0.0, 1.0)
                        : 1.0;
                final scale = reduceMotion
                    ? 1.0
                    : t < 0.12
                        ? 0.7 + 0.3 * Curves.easeOutBack.transform(t / 0.12)
                        : 1.0;
                final rise =
                    reduceMotion ? 0.0 : 36 * Curves.easeOut.transform(t);
                return Opacity(
                  opacity: opacity,
                  child: Transform.translate(
                    offset: Offset(0, -rise),
                    child: Transform.scale(
                      scale: scale,
                      child: Center(child: _Pill(xp: _xp)),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.xp});

  final int xp;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final coins = xp ~/ xpPerCoin;
    const gold = Color(0xFFD97706);
    final style = Theme.of(context)
        .textTheme
        .labelLarge
        ?.copyWith(fontWeight: FontWeight.w800);
    return Semantics(
      liveRegion: true,
      label: coins > 0 ? 'Plus $xp XP and $coins coins' : 'Plus $xp XP',
      child: Material(
        color: cs.surfaceContainerHighest,
        elevation: 6,
        shadowColor: Colors.black26,
        shape: StadiumBorder(
          side: BorderSide(color: gold.withValues(alpha: 0.35)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('+$xp XP', style: style?.copyWith(color: cs.primary)),
              if (coins > 0) ...[
                Text('  ·  ',
                    style: style?.copyWith(color: cs.onSurfaceVariant)),
                Text('+$coins 🪙', style: style?.copyWith(color: gold)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
