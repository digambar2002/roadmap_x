import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/ads/ad_service.dart';
import '../../../core/gamification/progress_engine.dart';
import '../../../core/layout/adaptive_page.dart';
import '../../../core/layout/adaptive_sheet.dart';
import '../../../core/layout/breakpoints.dart';
import '../../../shared/widgets/grouped_list.dart';
import '../../../shared/widgets/item_actions.dart';
import '../../companion/presentation/rewards_sheet.dart';
import '../../premium/providers/premium_provider.dart';
import '../domain/pet_domain.dart';
import '../providers/pet_provider.dart';
import 'pet_avatar.dart';
import '../../../core/services/sound_service.dart';
import '../../../shared/widgets/text_input_dialog.dart';
import '../../../shared/widgets/walkthrough.dart';
import '../../walkthrough/tours.dart';

Sfx soundFor(StoreItem item) => switch (item.category) {
      ItemCategory.food => Sfx.eat,
      ItemCategory.drink => Sfx.drink,
      ItemCategory.toy => Sfx.play,
      ItemCategory.care => item.id == 'soap' ? Sfx.wash : Sfx.sparkle,
    };

PetAction actionFor(StoreItem item) => switch (item.category) {
      ItemCategory.food => PetAction.eat,
      ItemCategory.drink => PetAction.drink,
      ItemCategory.toy => PetAction.play,
      ItemCategory.care => item.id == 'soap' ? PetAction.wash : PetAction.love,
    };

/// The Pet tab: your companion's room, its needs, what you own, and the
/// store. Coins come from XP, so the way to look after your pet is to get
/// things done.
class PetScreen extends ConsumerStatefulWidget {
  const PetScreen({super.key});

  @override
  ConsumerState<PetScreen> createState() => _PetScreenState();
}

class _PetScreenState extends ConsumerState<PetScreen> {
  PetAction _action = PetAction.none;
  int _nonce = 0;
  String? _actionEmoji;
  DateTime _lastPatSaved = DateTime(2000);
  static bool _whimperedThisSession = false;

  void _play(PetAction action, {String? emoji}) {
    setState(() {
      _action = action;
      _actionEmoji = emoji;
      _nonce++;
    });
  }

  Future<void> _use(StoreItem item) async {
    HapticFeedback.lightImpact();
    try {
      await ref.read(petControllerProvider.notifier).useItem(item);
      SoundService.instance.play(soundFor(item));
      _play(actionFor(item), emoji: item.emoji);
    } on PetActionError catch (e) {
      SoundService.instance.play(Sfx.nope);
      _toast(e.message);
    }
  }

  /// Tapping a need: offer the items that help it — ones already in the
  /// basket first ("Give"), then the store's ("Buy & give"), so caring for
  /// the pet is one tap from the need itself instead of a trip to the store.
  Future<void> _care(PetState pet, PetNeed need) async {
    HapticFeedback.selectionClick();
    if (pet.need(need) >= 95) {
      _toast('${pet.name} doesn\u2019t need that right now.');
      return;
    }
    final item = await showAdaptiveSheet<StoreItem>(
      context: context,
      builder: (_) => _CareSheet(pet: pet, need: need),
    );
    if (item == null || !mounted) return;
    if ((pet.inventory[item.id] ?? 0) == 0) {
      try {
        await ref.read(petControllerProvider.notifier).purchase(item);
        SoundService.instance.play(Sfx.coin);
      } on PetActionError catch (e) {
        SoundService.instance.play(Sfx.nope);
        _toast(e.message);
        return;
      }
    }
    await _use(item);
  }

  Future<void> _pat() async {
    HapticFeedback.selectionClick();
    SoundService.instance.play(Sfx.pat, volume: 0.8);
    _play(PetAction.love);
    // Petting is free and frequent; only write it occasionally.
    final now = DateTime.now();
    if (now.difference(_lastPatSaved).inSeconds >= 10) {
      _lastPatSaved = now;
      await ref.read(petControllerProvider.notifier).patPet();
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _rename(PetState pet) async {
    final result = await showTextInputDialog(
      context,
      title: 'Rename your pet',
      initialValue: pet.name,
      maxLength: 20,
    );
    if (result == null || !mounted) return;
    await ref.read(petControllerProvider.notifier).rename(result);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final stored = ref.watch(petControllerProvider);
    final pet = ref.watch(petViewProvider);

    if (pet?.urgentNeed != null && !_whimperedThisSession) {
      _whimperedThisSession = true;
      WidgetsBinding.instance
          .addPostFrameCallback((_) => SoundService.instance.play(Sfx.whimper));
    }

    return WalkthroughTrigger(
      flow: Tours.pet,
      steps: Tours.petSteps,
      child: Scaffold(
        backgroundColor: cs.surface,
        body: AdaptivePage(
          child: SafeArea(
            child: stored.when(
              skipLoadingOnReload: true,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Error: $e')),
              data: (_) => pet == null
                  ? const AdoptView()
                  : _PetRoom(
                      pet: pet,
                      action: _action,
                      nonce: _nonce,
                      actionEmoji: _actionEmoji,
                      onPat: _pat,
                      onUse: _use,
                      onCare: (need) => _care(pet, need),
                      onRename: () => _rename(pet),
                      onStore: () => StoreSheet.show(context),
                      onChangePet: () => showAdaptiveSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) => const AdoptView(switching: true),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PetRoom extends ConsumerWidget {
  const _PetRoom({
    required this.pet,
    required this.action,
    required this.nonce,
    required this.actionEmoji,
    required this.onPat,
    required this.onUse,
    required this.onCare,
    required this.onRename,
    required this.onStore,
    required this.onChangePet,
  });

  final PetState pet;
  final PetAction action;
  final int nonce;
  final String? actionEmoji;
  final VoidCallback onPat;
  final ValueChanged<StoreItem> onUse;
  final ValueChanged<PetNeed> onCare;
  final VoidCallback onRename;
  final VoidCallback onStore;
  final VoidCallback onChangePet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final coins = ref.watch(coinBalanceProvider);
    final info = speciesInfo[pet.species]!;
    final owned = [
      for (final item in storeItems)
        if ((pet.inventory[item.id] ?? 0) > 0 && item.suits(pet.species)) item,
    ];

    return ListView(
      padding:
          EdgeInsets.fromLTRB(context.pageGutter, 16, context.pageGutter, 32),
      children: [
        // ── Header ───────────────────────────────────────
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    pet.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tt.headlineMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      _MoodChip(mood: pet.mood),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          info.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.bodySmall
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            WalkTarget(id: 'pet.coins', child: _CoinPill(coins: coins)),
            ItemActionsButton(
              title: pet.name,
              size: 22,
              actions: () => [
                ItemAction(
                  label: 'Rename',
                  icon: Icons.edit_outlined,
                  onSelected: onRename,
                ),
                ItemAction(
                  label: 'Change pet',
                  icon: Icons.pets_rounded,
                  onSelected: onChangePet,
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 14),

        // ── Room ─────────────────────────────────────────
        WalkTarget(
          id: 'pet.room',
          child: _RoomScene(
            pet: pet,
            action: action,
            nonce: nonce,
            actionEmoji: actionEmoji,
            onPat: onPat,
          ),
        ),
        const SizedBox(height: 14),

        // ── Needs ────────────────────────────────────────
        WalkTarget(
          id: 'pet.needs',
          child: SurfaceCard(
            padding: const EdgeInsets.fromLTRB(8, 16, 8, 14),
            child: Row(
              children: [
                for (final need in PetNeed.values)
                  Expanded(
                    child: _NeedRing(
                      need: need,
                      value: pet.need(need),
                      onTap: () => onCare(need),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const GroupGap(),

        // ── Items ────────────────────────────────────────
        SectionLabel('Give to ${pet.name}'),
        if (owned.isEmpty)
          SurfaceCard(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                const Text('🧺', style: TextStyle(fontSize: 30)),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    'Tap a need above to feed, wash or play with '
                    '${pet.name}. Spare items you buy wait here.',
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
                const SizedBox(width: 8),
                WalkTarget(
                  id: 'pet.store',
                  child: FilledButton.tonalIcon(
                    onPressed: onStore,
                    icon: const Icon(Icons.storefront_outlined, size: 18),
                    label: const Text('Store'),
                  ),
                ),
              ],
            ),
          )
        else
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 0.82,
            children: [
              for (final item in owned)
                _ItemTile(
                  item: item,
                  count: pet.inventory[item.id] ?? 0,
                  onTap: () => onUse(item),
                ),
              WalkTarget(id: 'pet.store', child: _StoreTile(onTap: onStore)),
            ],
          ),
        const SizedBox(height: 14),
        const _WatchAdCard(),
        const _EarnCoinsCard(),
      ],
    );
  }
}

// ── Room scene ────────────────────────────────────────────

/// The pet's little room: walls in the pet's colours, a window that follows
/// the real time of day, a rug, and the pet itself.
class _RoomScene extends StatelessWidget {
  const _RoomScene({
    required this.pet,
    required this.action,
    required this.nonce,
    required this.actionEmoji,
    required this.onPat,
  });

  final PetState pet;
  final PetAction action;
  final int nonce;
  final String? actionEmoji;
  final VoidCallback onPat;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final info = speciesInfo[pet.species]!;
    final urgent = pet.urgentNeed;

    // Light: a soft wash of the pet's belly colour. Dark: its body colour,
    // mostly sunk into the surface so the room stays dim but warm.
    final wall = dark
        ? Color.lerp(info.body, cs.surface, 0.84)!
        : Color.lerp(info.belly, Colors.white, 0.2)!;
    final floor = dark
        ? Color.lerp(info.body, cs.surface, 0.74)!
        : Color.lerp(info.body, Colors.white, 0.72)!;

    return ClipRRect(
      borderRadius: BorderRadius.circular(kGroupRadius + 8),
      child: SizedBox(
        height: 330,
        child: Stack(
          children: [
            Positioned.fill(child: ColoredBox(color: wall)),
            // Floor.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 92,
              child: ColoredBox(color: floor),
            ),
            // Skirting line.
            Positioned(
              left: 0,
              right: 0,
              bottom: 92,
              height: 3,
              child: ColoredBox(color: floor.withValues(alpha: 0.6)),
            ),
            // Window.
            Positioned(
              left: 20,
              top: 22,
              child: _Window(hour: DateTime.now().hour, dark: dark),
            ),
            // Rug.
            Positioned(
              left: 0,
              right: 0,
              bottom: 22,
              child: Center(
                child: Container(
                  width: 230,
                  height: 46,
                  decoration: BoxDecoration(
                    color: info.accent.withValues(alpha: dark ? 0.35 : 0.3),
                    borderRadius:
                        const BorderRadius.all(Radius.elliptical(115, 23)),
                    border: Border.all(
                      color: info.accent.withValues(alpha: dark ? 0.5 : 0.45),
                      width: 3,
                    ),
                  ),
                ),
              ),
            ),
            // Pet.
            Positioned(
              left: 0,
              right: 0,
              bottom: 20,
              child: Center(
                child: PetAvatar(
                  species: pet.species,
                  mood: pet.mood,
                  action: action,
                  actionNonce: nonce,
                  actionEmoji: actionEmoji,
                  needs: pet.needs,
                  size: 236,
                  onTap: onPat,
                ),
              ),
            ),
            // What the pet needs, or a hint to say hi.
            if (urgent != null)
              Positioned(
                right: 18,
                top: 24,
                child: _SpeechBubble(
                  text: 'I\'m ${urgent.complaint}! ${urgent.emoji}',
                ),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 10,
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: cs.surface.withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.touch_app_outlined,
                          size: 14, color: cs.onSurfaceVariant),
                      const SizedBox(width: 4),
                      Text(
                        'Tap to pet',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Window extends StatelessWidget {
  const _Window({required this.hour, required this.dark});
  final int hour;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 86,
      height: 74,
      child: CustomPaint(painter: _WindowPainter(hour: hour, dark: dark)),
    );
  }
}

class _WindowPainter extends CustomPainter {
  _WindowPainter({required this.hour, required this.dark});
  final int hour;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final day = hour >= 7 && hour < 17;
    final dusk = (hour >= 17 && hour < 20) || (hour >= 5 && hour < 7);
    final sky = day
        ? const [Color(0xFF8FD3FF), Color(0xFFCFEFFF)]
        : dusk
            ? const [Color(0xFFFF9E7A), Color(0xFFFFD39A)]
            : const [Color(0xFF1F2A5C), Color(0xFF3B4A86)];

    final frame = dark ? const Color(0xFF8E8A99) : Colors.white;
    final outer =
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(14));
    final inner = outer.deflate(6);

    canvas.drawRRect(
      outer.shift(const Offset(0, 3)),
      Paint()..color = Colors.black.withValues(alpha: 0.08),
    );
    canvas.drawRRect(outer, Paint()..color = frame);
    canvas.drawRRect(
      inner,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: sky,
        ).createShader(inner.outerRect),
    );

    canvas.save();
    canvas.clipRRect(inner);
    final w = size.width, h = size.height;
    if (day) {
      canvas.drawCircle(Offset(w * 0.7, h * 0.32), h * 0.13,
          Paint()..color = const Color(0xFFFFD84D));
      final cloud = Paint()..color = Colors.white.withValues(alpha: 0.95);
      for (final (dx, r) in [(0.22, 0.1), (0.33, 0.13), (0.44, 0.1)]) {
        canvas.drawCircle(Offset(w * dx, h * 0.68), h * r, cloud);
      }
    } else if (dusk) {
      canvas.drawCircle(Offset(w * 0.5, h * 0.82), h * 0.2,
          Paint()..color = const Color(0xFFFFB347));
    } else {
      // Crescent moon and stars.
      final moonC = Offset(w * 0.68, h * 0.36);
      canvas.drawCircle(
          moonC, h * 0.14, Paint()..color = const Color(0xFFFFF2B3));
      canvas.drawCircle(moonC + Offset(h * 0.07, -h * 0.04), h * 0.12,
          Paint()..color = sky[0]);
      final star = Paint()..color = Colors.white;
      for (final (dx, dy, r) in [
        (0.2, 0.25, 1.6),
        (0.35, 0.55, 1.2),
        (0.25, 0.75, 1.4),
        (0.5, 0.2, 1.0),
        (0.82, 0.7, 1.3),
      ]) {
        canvas.drawCircle(Offset(w * dx, h * dy), r, star);
      }
    }
    canvas.restore();

    // Window bars.
    final bar = Paint()
      ..color = frame
      ..strokeWidth = 4;
    canvas.drawLine(Offset(w / 2, 6), Offset(w / 2, h - 6), bar);
    canvas.drawLine(Offset(6, h / 2), Offset(w - 6, h / 2), bar);
  }

  @override
  bool shouldRepaint(covariant _WindowPainter old) =>
      old.hour != hour || old.dark != dark;
}

class _SpeechBubble extends StatelessWidget {
  const _SpeechBubble({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fill = dark ? const Color(0xFF2A2D3A) : Colors.white;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          constraints: const BoxConstraints(maxWidth: 170),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: cs.error.withValues(alpha: 0.45)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.1),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Text(
            text,
            style: TextStyle(fontWeight: FontWeight.w700, color: cs.error),
          ),
        ),
        // Tail pointing down-left, towards the pet.
        Padding(
          padding: const EdgeInsets.only(left: 18),
          child: CustomPaint(
            size: const Size(16, 10),
            painter: _TailPainter(
                fill: fill, line: cs.error.withValues(alpha: 0.45)),
          ),
        ),
      ],
    );
  }
}

class _TailPainter extends CustomPainter {
  _TailPainter({required this.fill, required this.line});
  final Color fill;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, -1)
      ..lineTo(size.width, -1)
      ..lineTo(size.width * 0.15, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawLine(
        Offset(size.width, 0),
        Offset(size.width * 0.15, size.height),
        Paint()
          ..color = line
          ..strokeWidth = 1);
    canvas.drawLine(
        const Offset(0, 0),
        Offset(size.width * 0.15, size.height),
        Paint()
          ..color = line
          ..strokeWidth = 1);
  }

  @override
  bool shouldRepaint(covariant _TailPainter old) =>
      old.fill != fill || old.line != line;
}

// ── Header bits ───────────────────────────────────────────

Color moodColor(PetMood mood) => switch (mood) {
      PetMood.happy => const Color(0xFF22A55B),
      PetMood.content => const Color(0xFF6E9F1C),
      PetMood.sad => const Color(0xFFC98A00),
      PetMood.tired => const Color(0xFFD9691E),
      PetMood.unwell => const Color(0xFFD64550),
    };

class _MoodChip extends StatelessWidget {
  const _MoodChip({required this.mood});
  final PetMood mood;

  @override
  Widget build(BuildContext context) {
    final c = moodColor(mood);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            mood.label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: c,
            ),
          ),
        ],
      ),
    );
  }
}

class _CoinPill extends StatelessWidget {
  const _CoinPill({required this.coins});
  final int coins;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFFF59E0B).withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
        border:
            Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.35)),
      ),
      child: Text(
        '🪙 $coins',
        style: const TextStyle(
          fontWeight: FontWeight.w800,
          color: Color(0xFFD97706),
        ),
      ),
    );
  }
}

// ── Needs ─────────────────────────────────────────────────

Color needColor(double v) {
  if (v >= 60) return const Color(0xFF10B981);
  if (v >= lowNeed) return const Color(0xFFF59E0B);
  return const Color(0xFFEF4444);
}

class _NeedRing extends StatelessWidget {
  const _NeedRing({required this.need, required this.value, this.onTap});
  final PetNeed need;
  final double value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = needColor(value);
    final low = value < lowNeed;
    return Semantics(
      button: onTap != null,
      label: '${need.label} ${value.round()} percent',
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              SizedBox(
                width: 62,
                height: 62,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: value / 100),
                  duration: const Duration(milliseconds: 500),
                  builder: (_, v, __) => Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox.expand(
                        child: CircularProgressIndicator(
                          value: v,
                          strokeWidth: 6,
                          strokeCap: StrokeCap.round,
                          backgroundColor: cs.outline.withValues(alpha: 0.35),
                          valueColor: AlwaysStoppedAnimation(color),
                        ),
                      ),
                      Text(need.emoji, style: const TextStyle(fontSize: 24)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                need.label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: low ? color : null,
                ),
              ),
              Text(
                '${value.round()}%',
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What can help one need: owned items first, then what the store sells.
/// Pops with the chosen item; buying happens in the caller.
class _CareSheet extends ConsumerWidget {
  const _CareSheet({required this.pet, required this.need});

  final PetState pet;
  final PetNeed need;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final coins = ref.watch(coinBalanceProvider);
    final items = [
      for (final i in storeItems)
        if (i.suits(pet.species) && (i.effects[need] ?? 0) > 0) i,
    ]..sort((a, b) {
        int has(StoreItem i) => (pet.inventory[i.id] ?? 0) > 0 ? 1 : 0;
        final owned = has(b) - has(a);
        if (owned != 0) return owned;
        return a.price.compareTo(b.price);
      });

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(need.emoji, style: const TextStyle(fontSize: 26)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${need.label} for ${pet.name}',
                    style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                _CoinPill(coins: coins),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${pet.need(need).round()}% now. Pick something to give.',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            for (final item in items) ...[
              _CareOption(
                item: item,
                need: need,
                owned: pet.inventory[item.id] ?? 0,
                affordable: coins >= item.price,
                onTap: () => Navigator.pop(context, item),
              ),
              const SizedBox(height: 8),
            ],
            if (items.isEmpty)
              Text('Nothing in the store helps with this yet.',
                  style: tt.bodyMedium),
          ],
        ),
      ),
    );
  }
}

class _CareOption extends StatelessWidget {
  const _CareOption({
    required this.item,
    required this.need,
    required this.owned,
    required this.affordable,
    required this.onTap,
  });

  final StoreItem item;
  final PetNeed need;
  final int owned;
  final bool affordable;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final has = owned > 0;
    return SurfaceCard(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        child: Row(
          children: [
            Text(item.emoji, style: const TextStyle(fontSize: 28)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.name,
                      style:
                          tt.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                  Text(
                    '${need.emoji} +${item.effects[need]!.round()}'
                    '${has ? ' · you have $owned' : ''}',
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (has)
              FilledButton(onPressed: onTap, child: const Text('Give'))
            else
              FilledButton.tonal(
                onPressed: affordable ? onTap : null,
                child: Text(affordable
                    ? 'Buy & give · ${item.price}'
                    : '${item.price} coins'),
              ),
          ],
        ),
      ),
    );
  }
}

// ── Items ─────────────────────────────────────────────────

class _ItemTile extends StatelessWidget {
  const _ItemTile(
      {required this.item, required this.count, required this.onTap});
  final StoreItem item;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SurfaceCard(
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(item.emoji, style: const TextStyle(fontSize: 30)),
                    const SizedBox(height: 6),
                    Text(
                      item.name,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        height: 1.15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              right: 6,
              top: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: cs.primary,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '×$count',
                  style: TextStyle(
                    fontSize: 10,
                    color: cs.onPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StoreTile extends StatelessWidget {
  const _StoreTile({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SurfaceCard(
      highlighted: true,
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.storefront_rounded, color: cs.primary, size: 28),
            const SizedBox(height: 6),
            Text(
              'Store',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: cs.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Free tier only: watch a short video for a few coins, a few times a day.
/// Entirely opt-in — nothing plays unless the user taps.
class _WatchAdCard extends ConsumerStatefulWidget {
  const _WatchAdCard();

  @override
  ConsumerState<_WatchAdCard> createState() => _WatchAdCardState();
}

class _WatchAdCardState extends ConsumerState<_WatchAdCard> {
  bool _showing = false;

  @override
  void initState() {
    super.initState();
    AdService.instance.ready.addListener(_refresh);
    AdService.instance.loadRewarded();
  }

  @override
  void dispose() {
    AdService.instance.ready.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _watch() async {
    final ads = AdService.instance;
    if (!ads.rewardedReady) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('No video right now. Try again in a minute.')),
      );
      ads.loadRewarded();
      return;
    }
    setState(() => _showing = true);
    final earned = await ads.showRewarded();
    if (earned) {
      await ref
          .read(petControllerProvider.notifier)
          .addBonusCoins(AdService.rewardCoins);
    }
    if (!mounted) return;
    setState(() => _showing = false);
    if (earned) {
      HapticFeedback.mediumImpact();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('+${AdService.rewardCoins} coins 🪙')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final premium = ref.watch(isPremiumProvider);
    final ads = AdService.instance;
    if (premium || !AdService.supported || !ads.ready.value) {
      return const SizedBox.shrink();
    }
    final cs = Theme.of(context).colorScheme;
    final left = ads.rewardsLeftToday;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: SurfaceCard(
        padding: EdgeInsets.zero,
        child: InkWell(
          onTap: left > 0 && !_showing ? _watch : null,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.play_circle_fill_rounded,
                      color: Color(0xFFD97706)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Watch a short video · +${AdService.rewardCoins} 🪙',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: cs.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        left > 0
                            ? '$left left today'
                            : "That's all for today. More tomorrow.",
                        style:
                            TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                if (_showing)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else if (left > 0)
                  Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EarnCoinsCard extends StatelessWidget {
  const _EarnCoinsCard();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget chip(String label) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFFD97706),
            ),
          ),
        );
    return SurfaceCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: () => showRewardsSheet(context),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Earn coins by getting things done',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                  Text(
                    'How it works',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: cs.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                'Every $xpPerCoin XP you earn is also 1 coin.',
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  chip('Habit +${XpRules.habit ~/ xpPerCoin}'),
                  chip('Task +${XpRules.task ~/ xpPerCoin}'),
                  chip('Focus +1 per $xpPerCoin min'),
                  chip('Perfect day +${XpRules.perfectDay ~/ xpPerCoin}'),
                  chip('Goal +${XpRules.goal ~/ xpPerCoin}'),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Store ─────────────────────────────────────────────────

String effectSummary(StoreItem item) => [
      for (final e in item.effects.entries) '${e.key.emoji}+${e.value.round()}',
    ].join('  ');

String _categoryLabel(ItemCategory c) => switch (c) {
      ItemCategory.food => 'Food',
      ItemCategory.drink => 'Drinks',
      ItemCategory.toy => 'Toys',
      ItemCategory.care => 'Care',
    };

/// Food and supplies for the current pet, paid for with coins.
class StoreSheet extends ConsumerWidget {
  const StoreSheet({super.key});

  static Future<void> show(BuildContext context) => showAdaptiveSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => const StoreSheet(),
      );

  Future<void> _buy(BuildContext context, WidgetRef ref, StoreItem item) async {
    HapticFeedback.lightImpact();
    try {
      await ref.read(petControllerProvider.notifier).purchase(item);
      SoundService.instance.play(Sfx.coin);
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text('Bought ${item.name} ${item.emoji}'),
            duration: const Duration(seconds: 1),
          ));
      }
    } on PetActionError catch (e) {
      SoundService.instance.play(Sfx.nope);
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final pet = ref.watch(petViewProvider);
    final coins = ref.watch(coinBalanceProvider);
    if (pet == null) return const SizedBox.shrink();

    final items = storeItems.where((i) => i.suits(pet.species)).toList()
      ..sort((a, b) => a.price.compareTo(b.price));

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Store for ${pet.name}',
                      style:
                          tt.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                  _CoinPill(coins: coins),
                ],
              ),
            ),
            if (coins < 3)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                child: Text(
                  'Out of coins. Tick a habit or finish a task to earn more.',
                  style: tt.bodySmall?.copyWith(color: cs.error),
                ),
              ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                children: [
                  for (final category in ItemCategory.values)
                    if (items.any((i) => i.category == category)) ...[
                      SectionLabel(_categoryLabel(category)),
                      GridView.count(
                        crossAxisCount: 2,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 1.32,
                        children: [
                          for (final item
                              in items.where((i) => i.category == category))
                            _StoreCard(
                              item: item,
                              owned: pet.inventory[item.id] ?? 0,
                              affordable: coins >= item.price,
                              onBuy: () => _buy(context, ref, item),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                    ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StoreCard extends StatelessWidget {
  const _StoreCard({
    required this.item,
    required this.owned,
    required this.affordable,
    required this.onBuy,
  });

  final StoreItem item;
  final int owned;
  final bool affordable;
  final VoidCallback onBuy;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(item.emoji, style: const TextStyle(fontSize: 28)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      effectSummary(item),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Spacer(),
          if (owned > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                'You have $owned',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: cs.primary,
                ),
              ),
            ),
          FilledButton.tonal(
            onPressed: affordable ? onBuy : null,
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(vertical: 6),
            ),
            child: Text('🪙 ${item.price}'),
          ),
        ],
      ),
    );
  }
}

// ── Adoption ──────────────────────────────────────────────

/// Pick one of the five pets. Also used to switch pets later.
class AdoptView extends ConsumerStatefulWidget {
  const AdoptView({
    super.key,
    this.switching = false,
    this.popWhenAdopted = false,
  });

  /// For a first adoption shown in a sheet (onboarding) rather than as the
  /// Pet tab's own content: close it once the pet is adopted.
  final bool popWhenAdopted;

  final bool switching;

  @override
  ConsumerState<AdoptView> createState() => _AdoptViewState();
}

class _AdoptViewState extends ConsumerState<AdoptView> {
  PetSpecies _selected = PetSpecies.cat;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final info = speciesInfo[_selected]!;
    final stage = dark
        ? Color.lerp(info.body, cs.surface, 0.84)!
        : Color.lerp(info.belly, Colors.white, 0.2)!;

    return ListView(
      shrinkWrap: true,
      padding:
          EdgeInsets.fromLTRB(context.pageGutter, 16, context.pageGutter, 24),
      children: [
        Text(
          widget.switching ? 'Change pet' : 'Adopt a companion',
          style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          widget.switching
              ? 'Your coins and items stay with you.'
              : 'Get things done to earn coins, then spend them on food and '
                  'treats. You start with $adoptionGift coins.',
          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          height: 250,
          decoration: BoxDecoration(
            color: stage,
            borderRadius: BorderRadius.circular(kGroupRadius + 8),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              PetAvatar(
                key: ValueKey(_selected),
                species: _selected,
                mood: PetMood.happy,
                size: 190,
                action: PetAction.love,
                actionNonce: _selected.index,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                child: Text(
                  info.blurb,
                  textAlign: TextAlign.center,
                  style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            for (final s in PetSpecies.values)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: _SpeciesOption(
                    species: s,
                    selected: _selected == s,
                    onTap: () => setState(() => _selected = s),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () async {
            final controller = ref.read(petControllerProvider.notifier);
            SoundService.instance.play(Sfx.sparkle);
            if (widget.switching) {
              await controller.switchSpecies(_selected);
              if (context.mounted) Navigator.pop(context);
            } else {
              await controller.adopt(_selected);
              if (widget.popWhenAdopted && context.mounted) {
                Navigator.pop(context);
              }
            }
          },
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
          child: Text(
            widget.switching
                ? 'Switch to ${info.label}'
                : 'Adopt ${info.defaultName} the ${info.label}',
          ),
        ),
      ],
    );
  }
}

class _SpeciesOption extends StatelessWidget {
  const _SpeciesOption({
    required this.species,
    required this.selected,
    required this.onTap,
  });

  final PetSpecies species;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final info = speciesInfo[species]!;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected
            ? cs.primary.withValues(alpha: 0.1)
            : cs.surfaceContainerHighest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? cs.primary : cs.outline,
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Column(
              children: [
                PetAvatar(
                  species: species,
                  mood: PetMood.happy,
                  size: 56,
                  animate: false,
                ),
                Text(
                  info.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: selected ? cs.primary : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
