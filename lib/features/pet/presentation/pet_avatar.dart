import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../domain/pet_domain.dart';

/// What the pet is doing right now, besides idling.
enum PetAction { none, eat, drink, play, wash, love }

/// A pet drawn entirely in code, so it needs no image or animation files.
///
/// Always alive: it breathes, blinks and wags. On top of that it plays a
/// short animation for each [PetAction] — chomping food that flies into its
/// mouth, sipping, jumping after a toy, splashing in bubbles, or squishing
/// with hearts when patted. Its face and posture follow [mood].
class PetAvatar extends StatefulWidget {
  const PetAvatar({
    super.key,
    required this.species,
    required this.mood,
    this.action = PetAction.none,
    this.actionNonce = 0,
    this.actionEmoji,
    this.size = 220,
    this.onTap,
    this.animate = true,
    this.needs,
  });

  final PetSpecies species;
  final PetMood mood;
  final PetAction action;

  /// Change this to replay [action], even if it is the same as last time.
  final int actionNonce;

  /// The item flying in for eat/drink/play (🐟, 💧, ⚽ …).
  final String? actionEmoji;
  final double size;
  final VoidCallback? onTap;

  /// Off in tests and thumbnails, where looping animations get in the way.
  final bool animate;

  /// The pet's current needs. When given, low ones show: dirt and flies,
  /// a rumbling tummy, panting, a rain cloud of boredom.
  final Map<PetNeed, double>? needs;

  @override
  State<PetAvatar> createState() => _PetAvatarState();
}

class _PetAvatarState extends State<PetAvatar> with TickerProviderStateMixin {
  late final AnimationController _idle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  late final AnimationController _blink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 140),
  );
  late final AnimationController _action = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  /// A slow loop for occasional moments: yawns, tummy rumbles.
  late final AnimationController _slow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 9600),
  );
  Timer? _blinkTimer;
  final _random = math.Random();

  @override
  void initState() {
    super.initState();
    if (widget.animate) {
      _idle.repeat();
      _slow.repeat();
      _scheduleBlink();
    }
    if (widget.action != PetAction.none) _action.forward(from: 0);
  }

  void _scheduleBlink() {
    _blinkTimer?.cancel();
    _blinkTimer = Timer(
      Duration(milliseconds: 2200 + _random.nextInt(3000)),
      () async {
        if (!mounted) return;
        await _blink.forward(from: 0);
        if (!mounted) return;
        await _blink.reverse();
        if (mounted) _scheduleBlink();
      },
    );
  }

  @override
  void didUpdateWidget(covariant PetAvatar old) {
    super.didUpdateWidget(old);
    if (widget.actionNonce != old.actionNonce &&
        widget.action != PetAction.none) {
      _action.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _blinkTimer?.cancel();
    _idle.dispose();
    _slow.dispose();
    _blink.dispose();
    _action.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return GestureDetector(
      onTap: widget.onTap,
      child: SizedBox(
        width: s,
        height: s,
        child: AnimatedBuilder(
          animation: Listenable.merge([_idle, _slow, _blink, _action]),
          builder: (context, _) {
            final acting = _action.isAnimating || _action.value < 1;
            final action = acting ? widget.action : PetAction.none;
            final t = _action.value;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _PetPainter(
                      species: widget.species,
                      mood: widget.mood,
                      idle: _idle.value,
                      blink: _blink.value,
                      action: action,
                      t: t,
                      slow: _slow.value,
                      needs: widget.needs,
                    ),
                  ),
                ),
                ..._overlay(action, t, s),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Emoji effects that sit over the drawing: the item flying in, hearts,
  /// sleepy z's.
  List<Widget> _overlay(PetAction action, double t, double s) {
    final out = <Widget>[];
    final emoji = widget.actionEmoji;

    if ((action == PetAction.eat ||
            action == PetAction.drink ||
            action == PetAction.play) &&
        emoji != null &&
        t < 0.55) {
      // Arc from bottom-right into the mouth, shrinking as it is eaten.
      final p = (t / 0.55).clamp(0.0, 1.0);
      final start = Offset(s * 0.86, s * 0.86);
      final end = action == PetAction.play
          ? Offset(s * 0.5, s * 0.08)
          : Offset(s * 0.5, s * 0.5);
      final x = start.dx + (end.dx - start.dx) * p;
      final y =
          start.dy + (end.dy - start.dy) * p - math.sin(p * math.pi) * s * 0.2;
      final size = s * 0.16 * (action == PetAction.play ? 1 : (1 - p * 0.6));
      out.add(Positioned(
        left: x - size / 2,
        top: y - size / 2,
        child: Opacity(
          opacity: action == PetAction.play ? 1 : (1 - p * 0.7),
          child: Text(emoji, style: TextStyle(fontSize: size)),
        ),
      ));
    }

    if (action == PetAction.love || (action == PetAction.eat && t > 0.55)) {
      for (var i = 0; i < 3; i++) {
        final p = ((t - i * 0.12) / 0.8).clamp(0.0, 1.0);
        if (p <= 0) continue;
        out.add(Positioned(
          left: s * (0.28 + i * 0.22),
          top: s * (0.22 - p * 0.22),
          child: Opacity(
            opacity: 1 - p,
            child: Text('❤️', style: TextStyle(fontSize: s * 0.09)),
          ),
        ));
      }
    }

    if (widget.mood == PetMood.tired && action == PetAction.none) {
      final p = _idle.value;
      out.add(Positioned(
        left: s * (0.7 + p * 0.06),
        top: s * (0.18 - p * 0.08),
        child: Opacity(
          opacity: 1 - p,
          child: Text(
            'z',
            style: TextStyle(
              fontSize: s * 0.08,
              fontWeight: FontWeight.w800,
              color: Colors.blueGrey,
            ),
          ),
        ),
      ));
    }
    return out;
  }
}

/// Chibi-style pet: a big wide head over a small sitting body, large shiny
/// eyes set low on the face, soft outlines, and paws held in front. Each
/// species gets the features that make it read at a glance — the cat's
/// pointed ears and stripes, the puppy's floppy ears and tongue, the bunny's
/// tall ears, the panda's slanted eye patches, the dino's crest and spiky
/// tail.
class _PetPainter extends CustomPainter {
  _PetPainter({
    required this.species,
    required this.mood,
    required this.idle,
    required this.blink,
    required this.action,
    required this.t,
    this.slow = 0,
    this.needs,
  });

  final PetSpecies species;
  final PetMood mood;
  final double idle;
  final double blink;
  final PetAction action;
  final double t;
  final double slow;
  final Map<PetNeed, double>? needs;

  double _need(PetNeed n) => needs?[n] ?? 100;
  bool get _dirty => _need(PetNeed.clean) < lowNeed;
  bool get _hungry => _need(PetNeed.food) < lowNeed;
  bool get _thirsty => _need(PetNeed.water) < lowNeed;
  bool get _bored => _need(PetNeed.fun) < lowNeed;
  bool get _anyLow => _dirty || _hungry || _thirsty || _bored;

  /// 0 when clean enough, up to 1 when filthy: how strong the smudges are.
  double get _dirt => ((50 - _need(PetNeed.clean)) / 50).clamp(0.0, 1.0);

  /// Hungry pets' tummies rumble for a moment every few seconds.
  bool get _rumbling => _hungry && action == PetAction.none && slow < 0.18;

  /// Bored pets yawn now and then: 0 closed, 1 wide open.
  double get _yawn {
    if (!_bored || action != PetAction.none) return 0;
    const start = 0.55, len = 0.14;
    if (slow < start || slow > start + len) return 0;
    return math.sin((slow - start) / len * math.pi);
  }

  static const _ink = Color(0xFF2B2B2B);
  static const _pink = Color(0xFFF7A8C4);
  static const _mouthInside = Color(0xFF8B2E3C);
  static const _tongue = Color(0xFFF2788F);

  double get _breathe => (math.sin(idle * 2 * math.pi) + 1) / 2;

  // Set at the top of paint().
  late double _s;
  late SpeciesInfo _info;

  double get _ow => _s * 0.013;

  Color _line(Color fill) {
    if (fill.computeLuminance() > 0.8) return const Color(0xFFB9B2C2);
    return Color.lerp(fill, Colors.black, 0.3)!;
  }

  /// Fill a shape and give it a soft darker outline.
  void _shape(Canvas canvas, Path path, Color fill, {Color? line}) {
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..color = line ?? _line(fill)
        ..style = PaintingStyle.stroke
        ..strokeWidth = _ow
        ..strokeJoin = StrokeJoin.round,
    );
  }

  Path _oval(Offset c, double w, double h) =>
      Path()..addOval(Rect.fromCenter(center: c, width: w, height: h));

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    _s = s;
    _info = speciesInfo[species]!;
    final info = _info;
    final low = mood == PetMood.tired || mood == PetMood.unwell;

    canvas.save();
    // Whole-body motion for actions and mood.
    final cx = s / 2;
    switch (action) {
      case PetAction.play:
        final jump = math.sin(t * math.pi);
        canvas.translate(0, -jump * s * 0.16);
        canvas.translate(cx, s * 0.7);
        canvas.rotate(math.sin(t * math.pi * 2) * 0.12);
        canvas.translate(-cx, -s * 0.7);
      case PetAction.love:
        final squish = math.sin(t * math.pi * 4) * (1 - t) * 0.1;
        canvas.translate(cx, s * 0.92);
        canvas.scale(1 + squish, 1 - squish);
        canvas.translate(-cx, -s * 0.92);
      case PetAction.wash:
        canvas.translate(math.sin(t * math.pi * 10) * s * 0.012 * (1 - t), 0);
      case PetAction.eat:
      case PetAction.drink:
      case PetAction.none:
        break;
    }
    if (low && action == PetAction.none) {
      canvas.translate(cx, s * 0.92);
      canvas.rotate(mood == PetMood.unwell ? -0.07 : -0.03);
      canvas.translate(-cx, -s * 0.92);
    }
    if (_rumbling) {
      canvas.translate(math.sin(idle * 2 * math.pi * 14) * s * 0.006, 0);
    }

    // Ground shadow.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx, s * 0.925),
        width: s * (0.52 - _breathe * 0.02),
        height: s * 0.06,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.1),
    );

    final breathe = low ? _breathe * 0.4 : _breathe;
    final bodyC = Offset(cx, s * 0.745);
    final bodyW = s * 0.42;
    final bodyH = s * 0.3 * (1 + breathe * 0.035);
    final headDrop = action == PetAction.drink
        ? math.sin(math.min(t / 0.6, 1) * math.pi) * s * 0.03
        : 0.0;
    final head = Offset(
      cx,
      s * 0.43 - breathe * s * 0.01 + headDrop + (low ? s * 0.02 : 0),
    );
    // Face unit: the head is 2.4r wide and 2r tall.
    final r = s * 0.25;
    final headW = r * 2.4;
    final headH = r * 2.0;

    // ── Behind everything ────────────────────────────────
    _tail(canvas, s, bodyC, low);
    _backEars(canvas, head, r);
    if (species == PetSpecies.dino) _crest(canvas, head, r);

    // ── Feet ─────────────────────────────────────────────
    final feetColor = species == PetSpecies.panda ? _ink : info.body;
    for (final side in [-1, 1]) {
      _shape(
        canvas,
        _oval(Offset(cx + side * s * 0.11, s * 0.885), s * 0.14, s * 0.08),
        feetColor,
      );
    }

    // ── Body and belly ───────────────────────────────────
    _shape(canvas, _oval(bodyC, bodyW, bodyH), info.body);
    if (species == PetSpecies.panda) {
      // The panda's black "shoulder band".
      canvas.save();
      canvas.clipPath(_oval(bodyC, bodyW, bodyH));
      canvas.drawRect(
        Rect.fromLTRB(0, bodyC.dy - bodyH * 0.5, s, bodyC.dy + bodyH * 0.04),
        Paint()..color = _ink,
      );
      canvas.restore();
    }
    canvas.drawOval(
      Rect.fromCenter(
        center: bodyC + Offset(0, bodyH * 0.1),
        width: bodyW * 0.6,
        height: bodyH * 0.66,
      ),
      Paint()..color = info.belly,
    );
    if (species == PetSpecies.dino) {
      final stripe = Paint()
        ..color = _line(info.belly).withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = _ow * 0.8
        ..strokeCap = StrokeCap.round;
      for (final dy in [0.0, 0.14, 0.28]) {
        final y = bodyC.dy + bodyH * dy;
        canvas.drawLine(
            Offset(cx - bodyW * 0.17, y), Offset(cx + bodyW * 0.17, y), stripe);
      }
    }

    // ── Paws held in front ───────────────────────────────
    final pawColor = species == PetSpecies.panda ? _ink : info.body;
    final wave =
        action == PetAction.play ? math.sin(t * math.pi * 6).abs() : 0.0;
    for (final side in [-1, 1]) {
      final lift = side == 1 ? wave * s * 0.08 : 0.0;
      _shape(
        canvas,
        _oval(Offset(cx + side * s * 0.125, s * 0.735 - lift), s * 0.09,
            s * 0.075),
        pawColor,
      );
    }

    // ── Head ─────────────────────────────────────────────
    _shape(canvas, _headPath(head, headW, headH), info.body);
    _headMarkings(canvas, head, r);
    if (_dirt > 0) _smudges(canvas, head, r, bodyC, bodyW, bodyH);
    _frontEars(canvas, head, r);

    // ── Muzzle ───────────────────────────────────────────
    if (species == PetSpecies.dog || species == PetSpecies.cat) {
      canvas.drawOval(
        Rect.fromCenter(
          center: head + Offset(0, r * 0.5),
          width: r * 0.82,
          height: r * 0.52,
        ),
        Paint()..color = info.belly,
      );
    }

    // ── Eyes ─────────────────────────────────────────────
    final eyeC = head + Offset(0, r * 0.1);
    final eyeDx = r * 0.5;
    _eyes(canvas, s, eyeC, eyeDx, r);

    // ── Cheeks ───────────────────────────────────────────
    if (mood != PetMood.unwell) {
      final cheek = Paint()..color = _pink.withValues(alpha: 0.6);
      for (final side in [-1, 1]) {
        canvas.drawOval(
          Rect.fromCenter(
            center: head + Offset(side * r * 0.86, r * 0.42),
            width: r * 0.3,
            height: r * 0.17,
          ),
          cheek,
        );
      }
    }

    // ── Nose ─────────────────────────────────────────────
    final noseC = head + Offset(0, r * 0.38);
    switch (species) {
      case PetSpecies.dino:
        for (final side in [-1, 1]) {
          canvas.drawCircle(noseC + Offset(side * r * 0.1, 0), r * 0.035,
              Paint()..color = _line(info.body));
        }
      case PetSpecies.dog:
        canvas.drawPath(_heartNose(noseC, r * 0.24), Paint()..color = _ink);
        canvas.drawCircle(noseC + Offset(-r * 0.05, -r * 0.04), r * 0.03,
            Paint()..color = Colors.white.withValues(alpha: 0.7));
      case PetSpecies.cat:
      case PetSpecies.bunny:
        canvas.drawPath(_heartNose(noseC, r * 0.15), Paint()..color = _pink);
      case PetSpecies.panda:
        canvas.drawPath(_heartNose(noseC, r * 0.17), Paint()..color = _ink);
    }

    // ── Mouth ────────────────────────────────────────────
    _mouth(canvas, s, head + Offset(0, r * 0.5), r);

    // Whiskers.
    if (species == PetSpecies.cat) {
      final w = Paint()
        ..color = _ink.withValues(alpha: 0.45)
        ..strokeWidth = s * 0.006
        ..strokeCap = StrokeCap.round;
      for (final side in [-1, 1]) {
        for (final dy in [-0.04, 0.08]) {
          canvas.drawLine(
            noseC + Offset(side * r * 0.5, dy * r),
            noseC + Offset(side * r * 1.15, dy * r * 2.4 - r * 0.02),
            w,
          );
        }
      }
    }

    // Bunny teeth.
    if (species == PetSpecies.bunny && action != PetAction.eat) {
      final teeth = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: head + Offset(0, r * 0.62),
          width: r * 0.2,
          height: r * 0.15,
        ),
        Radius.circular(r * 0.04),
      );
      canvas.drawRRect(teeth, Paint()..color = Colors.white);
      canvas.drawRRect(
        teeth,
        Paint()
          ..color = _line(info.body)
          ..style = PaintingStyle.stroke
          ..strokeWidth = _ow * 0.6,
      );
      canvas.drawLine(
        head + Offset(0, r * 0.56),
        head + Offset(0, r * 0.69),
        Paint()
          ..color = _line(info.body)
          ..strokeWidth = _ow * 0.5,
      );
    }

    // Sweat drop when unwell or parched.
    if (mood == PetMood.unwell || _thirsty) {
      final drop = head + Offset(r * 0.95, -r * 0.4);
      canvas.drawPath(
        Path()
          ..moveTo(drop.dx, drop.dy - r * 0.16)
          ..quadraticBezierTo(
              drop.dx + r * 0.11, drop.dy, drop.dx, drop.dy + r * 0.07)
          ..quadraticBezierTo(
              drop.dx - r * 0.11, drop.dy, drop.dx, drop.dy - r * 0.16),
        Paint()..color = const Color(0xFF7CC4FF),
      );
    }

    // ── Bubbles while washing ────────────────────────────
    if (action == PetAction.wash) {
      final bubble = Paint()
        ..color = const Color(0xFFBFE6FF).withValues(alpha: 0.75);
      final rim = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.004;
      for (var i = 0; i < 9; i++) {
        final p = ((t * 1.4) - i * 0.07).clamp(0.0, 1.0);
        if (p <= 0 || p >= 1) continue;
        final x = s * (0.2 + (i * 0.37) % 0.6) + math.sin(p * 6 + i) * s * 0.02;
        final y = s * (0.9 - p * 0.75);
        final br = s * (0.025 + (i % 3) * 0.012);
        canvas.drawCircle(Offset(x, y), br, bubble);
        canvas.drawCircle(Offset(x, y), br, rim);
      }
    }

    // ── Need and mood effects ────────────────────────────
    if (action == PetAction.none) {
      if (_hungry) _hungerFx(canvas, head, r, bodyC, bodyW);
      if (_bored) _rainCloud(canvas, head, r);
      if (_dirty) _stinkAndFlies(canvas, head, r, bodyC, bodyW);
      if (mood == PetMood.happy && !_anyLow) _sparkles(canvas, head, r);
    }

    canvas.restore();
  }

  // ── Effects ─────────────────────────────────────────────

  /// Mud smudges on the fur, stronger the dirtier the pet is.
  void _smudges(Canvas canvas, Offset head, double r, Offset bodyC,
      double bodyW, double bodyH) {
    final mud = Paint()
      ..color = const Color(0xFF6B4A2B).withValues(alpha: 0.18 + _dirt * 0.4);
    void blob(Offset c, double size) {
      canvas.drawOval(
          Rect.fromCenter(center: c, width: size * 1.3, height: size), mud);
      canvas.drawCircle(c + Offset(size * 0.5, size * 0.25), size * 0.28, mud);
      canvas.drawCircle(c + Offset(-size * 0.55, -size * 0.2), size * 0.2, mud);
    }

    blob(head + Offset(-r * 0.62, -r * 0.42), r * 0.2);
    blob(head + Offset(r * 0.55, -r * 0.7), r * 0.13);
    blob(bodyC + Offset(-bodyW * 0.3, bodyH * 0.22), r * 0.17);
    if (_dirt > 0.5) {
      blob(bodyC + Offset(bodyW * 0.22, bodyH * 0.3), r * 0.14);
      blob(head + Offset(r * 0.95, r * 0.05), r * 0.1);
    }
  }

  /// Wavy stink lines rising beside the pet, and flies circling its head.
  void _stinkAndFlies(
      Canvas canvas, Offset head, double r, Offset bodyC, double bodyW) {
    final s = _s;
    for (var i = 0; i < 3; i++) {
      final p = (idle + i / 3) % 1.0;
      final x = head.dx + (i - 1) * r * 1.35;
      final y0 = head.dy + r * 0.2 - p * s * 0.2;
      final path = Path()..moveTo(x, y0);
      for (var k = 1; k <= 6; k++) {
        path.lineTo(
          x + math.sin(k * 1.4 + p * 8) * s * 0.012,
          y0 - k * s * 0.014,
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xFF7E9A3E).withValues(alpha: 0.85 * (1 - p))
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.011
          ..strokeCap = StrokeCap.round,
      );
    }

    final flap = math.sin(idle * 2 * math.pi * 18).abs();
    for (var i = 0; i < 3; i++) {
      final a = idle * 2 * math.pi * (i.isEven ? 1 : -1) + i * 2.1;
      final c = head +
          Offset(math.cos(a) * r * (1.25 + i * 0.12),
              -r * 0.75 + math.sin(a * 2) * r * 0.35);
      final wing = Paint()..color = Colors.white.withValues(alpha: 0.8);
      final wingLine = Paint()
        ..color = _ink.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.003;
      for (final side in [-1, 1]) {
        final w = Rect.fromCenter(
          center: c + Offset(side * s * 0.015, -s * 0.014),
          width: s * 0.026,
          height: s * (0.01 + 0.02 * flap),
        );
        canvas.drawOval(w, wing);
        canvas.drawOval(w, wingLine);
      }
      canvas.drawOval(
          Rect.fromCenter(center: c, width: s * 0.026, height: s * 0.02),
          Paint()..color = _ink);
    }
  }

  /// Rumble marks beside the tummy while it growls, and a drip of drool.
  void _hungerFx(
      Canvas canvas, Offset head, double r, Offset bodyC, double bodyW) {
    final s = _s;
    if (_rumbling) {
      final line = Paint()
        ..color = _ink.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.007
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      for (final side in [-1, 1]) {
        final x = bodyC.dx + side * bodyW * 0.62;
        for (final dy in [-0.02, 0.03]) {
          final y = bodyC.dy + s * dy;
          canvas.drawPath(
            Path()
              ..moveTo(x, y)
              ..lineTo(x + side * s * 0.012, y - s * 0.01)
              ..lineTo(x + side * s * 0.024, y)
              ..lineTo(x + side * s * 0.036, y - s * 0.01),
            line,
          );
        }
      }
    }
    // Drool from the corner of the mouth, slowly stretching and dropping.
    final p = slow * 3 % 1.0;
    final top = head + Offset(r * 0.14, r * 0.56);
    final len = r * (0.06 + p * 0.22);
    final drool = Paint()
      ..color = const Color(0xFFBFE6FF).withValues(alpha: 0.9);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(top.dx - r * 0.025, top.dy, r * 0.05, len),
        Radius.circular(r * 0.025),
      ),
      drool,
    );
    canvas.drawCircle(top + Offset(0, len), r * 0.045, drool);
  }

  /// A small grey cloud above the head, raining on the bored pet.
  void _rainCloud(Canvas canvas, Offset head, double r) {
    final c = head +
        Offset(r * 1.05, -r * 1.1 + math.sin(idle * 2 * math.pi) * r * 0.04);
    final cloud = Paint()..color = const Color(0xFF9AA3B5);
    final k = r * 1.3;
    canvas.drawCircle(c + Offset(-k * 0.2, 0), k * 0.17, cloud);
    canvas.drawCircle(c + Offset(k * 0.02, -k * 0.08), k * 0.22, cloud);
    canvas.drawCircle(c + Offset(k * 0.24, k * 0.01), k * 0.16, cloud);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(
            c.dx - k * 0.36, c.dy - k * 0.02, c.dx + k * 0.4, c.dy + k * 0.15),
        Radius.circular(k * 0.08),
      ),
      cloud,
    );
    for (var i = 0; i < 3; i++) {
      final p = (idle * 2 + i / 3) % 1.0;
      final x = c.dx + (i - 1) * r * 0.2;
      final y = c.dy + r * 0.2 + p * r * 0.45;
      canvas.drawLine(
        Offset(x, y),
        Offset(x - r * 0.02, y + r * 0.08),
        Paint()
          ..color = const Color(0xFF7CC4FF).withValues(alpha: 1 - p)
          ..strokeWidth = _s * 0.007
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  /// Twinkling four-point stars around a happy pet.
  void _sparkles(Canvas canvas, Offset head, double r) {
    final spots = [
      Offset(-r * 1.25, -r * 0.7),
      Offset(r * 1.3, -r * 0.2),
      Offset(-r * 1.05, r * 0.9),
    ];
    for (var i = 0; i < spots.length; i++) {
      final tw = (math.sin(idle * 2 * math.pi + i * 2.1) + 1) / 2;
      if (tw < 0.15) continue;
      final c = head + spots[i];
      final k = r * 0.2 * tw;
      final star = Path()
        ..moveTo(c.dx, c.dy - k)
        ..quadraticBezierTo(c.dx, c.dy, c.dx + k, c.dy)
        ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + k)
        ..quadraticBezierTo(c.dx, c.dy, c.dx - k, c.dy)
        ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy - k)
        ..close();
      canvas.drawPath(
        star,
        Paint()
          ..color = const Color(0xFFFFC94D).withValues(alpha: 0.4 + tw * 0.6),
      );
    }
  }

  /// A soft, slightly squarish head: wide cheeks, flatter top.
  Path _headPath(Offset c, double w, double h) {
    final chub = species == PetSpecies.cat || species == PetSpecies.panda;
    return Path()
      ..addRRect(RRect.fromRectAndCorners(
        Rect.fromCenter(center: c, width: w, height: h),
        topLeft: Radius.elliptical(w * 0.5, h * 0.55),
        topRight: Radius.elliptical(w * 0.5, h * 0.55),
        bottomLeft: Radius.elliptical(w * (chub ? 0.42 : 0.5), h * 0.45),
        bottomRight: Radius.elliptical(w * (chub ? 0.42 : 0.5), h * 0.45),
      ));
  }

  /// Small rounded-triangle nose, point down.
  Path _heartNose(Offset c, double w) {
    final h = w * 0.72;
    return Path()
      ..moveTo(c.dx - w / 2, c.dy - h / 2)
      ..quadraticBezierTo(c.dx, c.dy - h * 0.75, c.dx + w / 2, c.dy - h / 2)
      ..quadraticBezierTo(c.dx + w * 0.4, c.dy + h * 0.2, c.dx, c.dy + h / 2)
      ..quadraticBezierTo(
          c.dx - w * 0.4, c.dy + h * 0.2, c.dx - w / 2, c.dy - h / 2)
      ..close();
  }

  void _headMarkings(Canvas canvas, Offset head, double r) {
    switch (species) {
      case PetSpecies.cat:
        // Tabby stripes on the forehead.
        final stripe = Paint()
          ..color = _line(_info.body).withValues(alpha: 0.55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = _ow * 1.2
          ..strokeCap = StrokeCap.round;
        for (final dx in [-0.2, 0.0, 0.2]) {
          canvas.drawLine(head + Offset(r * dx, -r * 0.92),
              head + Offset(r * dx * 0.8, -r * 0.62), stripe);
        }
      case PetSpecies.dog:
        // A patch over one eye.
        canvas.drawOval(
          Rect.fromCenter(
            center: head + Offset(r * 0.52, r * 0.02),
            width: r * 0.62,
            height: r * 0.58,
          ),
          Paint()..color = _info.accent.withValues(alpha: 0.8),
        );
      case PetSpecies.panda:
        // Slanted, droopy eye patches.
        for (final side in [-1, 1]) {
          canvas.save();
          canvas.translate(head.dx + side * r * 0.5, head.dy + r * 0.16);
          canvas.rotate(side * -0.6);
          canvas.drawOval(
            Rect.fromCenter(
                center: Offset.zero, width: r * 0.5, height: r * 0.68),
            Paint()..color = _ink,
          );
          canvas.restore();
        }
      case PetSpecies.dino:
        final spot = Paint()..color = _info.accent.withValues(alpha: 0.5);
        canvas.drawCircle(head + Offset(-r * 0.6, -r * 0.55), r * 0.1, spot);
        canvas.drawCircle(head + Offset(-r * 0.38, -r * 0.72), r * 0.06, spot);
        canvas.drawCircle(head + Offset(r * 0.65, -r * 0.5), r * 0.08, spot);
      case PetSpecies.bunny:
        break;
    }
  }

  void _tail(Canvas canvas, double s, Offset body, bool low) {
    final wagSpeed = species == PetSpecies.dog ? 4 : 1;
    final wag = math.sin(idle * 2 * math.pi * wagSpeed) * (low ? 0.05 : 0.25);
    final base = body + Offset(s * 0.17, s * 0.06);
    canvas.save();
    canvas.translate(base.dx, base.dy);
    canvas.rotate(wag);

    void thickStroke(Path p, Color c, double w) {
      canvas.drawPath(
        p,
        Paint()
          ..color = _line(c)
          ..style = PaintingStyle.stroke
          ..strokeWidth = w + _ow * 2
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawPath(
        p,
        Paint()
          ..color = c
          ..style = PaintingStyle.stroke
          ..strokeWidth = w
          ..strokeCap = StrokeCap.round,
      );
    }

    switch (species) {
      case PetSpecies.cat:
        thickStroke(
          Path()
            ..moveTo(0, 0)
            ..cubicTo(
                s * 0.16, s * 0.02, s * 0.2, -s * 0.14, s * 0.12, -s * 0.22),
          _info.body,
          s * 0.055,
        );
      case PetSpecies.dog:
        thickStroke(
          Path()
            ..moveTo(0, 0)
            ..quadraticBezierTo(s * 0.11, -s * 0.01, s * 0.12, -s * 0.13),
          _info.body,
          s * 0.05,
        );
      case PetSpecies.bunny:
        // Cotton tail: a few overlapping puffs.
        for (final o in [
          Offset(s * 0.02, 0),
          Offset(s * 0.05, -s * 0.02),
          Offset(s * 0.05, s * 0.02),
        ]) {
          _shape(canvas, _oval(o, s * 0.08, s * 0.075), Colors.white);
        }
      case PetSpecies.panda:
        _shape(canvas, _oval(Offset(s * 0.02, 0), s * 0.08, s * 0.07), _ink);
      case PetSpecies.dino:
        final tail = Path()
          ..moveTo(-s * 0.03, -s * 0.07)
          ..quadraticBezierTo(s * 0.18, -s * 0.06, s * 0.27, s * 0.05)
          ..quadraticBezierTo(s * 0.13, s * 0.08, -s * 0.03, s * 0.07)
          ..close();
        // Spikes along the top edge.
        for (final f in [0.3, 0.55, 0.78]) {
          final x = -s * 0.03 + (s * 0.3) * f;
          final y = -s * 0.07 + s * 0.11 * f * f;
          _shape(
            canvas,
            Path()
              ..moveTo(x - s * 0.03, y + s * 0.01)
              ..lineTo(x + s * 0.005, y - s * 0.045)
              ..lineTo(x + s * 0.03, y + s * 0.015)
              ..close(),
            _info.accent,
          );
        }
        _shape(canvas, tail, _info.body);
    }
    canvas.restore();
  }

  /// Three rounded spikes along the top of the dino's head.
  void _crest(Canvas canvas, Offset head, double r) {
    for (final (dx, h) in [(-0.38, 0.32), (0.0, 0.42), (0.38, 0.32)]) {
      final base = head + Offset(r * dx, -r * 0.88);
      _shape(
        canvas,
        Path()
          ..moveTo(base.dx - r * 0.2, base.dy + r * 0.1)
          ..quadraticBezierTo(
              base.dx - r * 0.02, base.dy - r * h, base.dx, base.dy - r * h)
          ..quadraticBezierTo(base.dx + r * 0.02, base.dy - r * h,
              base.dx + r * 0.2, base.dy + r * 0.1)
          ..close(),
        _info.accent,
      );
    }
  }

  void _backEars(Canvas canvas, Offset head, double r) {
    switch (species) {
      case PetSpecies.cat:
        for (final side in [-1, 1]) {
          final b = head + Offset(side * r * 0.72, -r * 0.62);
          final tip = b + Offset(side * r * 0.22, -r * 0.62);
          _shape(
            canvas,
            Path()
              ..moveTo(b.dx - side * r * 0.42, b.dy + r * 0.12)
              ..quadraticBezierTo(
                  tip.dx - side * r * 0.08, tip.dy, tip.dx, tip.dy)
              ..quadraticBezierTo(tip.dx + side * r * 0.06, tip.dy + r * 0.05,
                  b.dx + side * r * 0.36, b.dy + r * 0.3)
              ..close(),
            _info.body,
          );
          canvas.drawPath(
            Path()
              ..moveTo(b.dx - side * r * 0.2, b.dy + r * 0.08)
              ..quadraticBezierTo(tip.dx - side * r * 0.04, tip.dy + r * 0.18,
                  tip.dx - side * r * 0.01, tip.dy + r * 0.2)
              ..lineTo(b.dx + side * r * 0.24, b.dy + r * 0.2)
              ..close(),
            Paint()..color = _pink,
          );
        }
      case PetSpecies.bunny:
        final sway = math.sin(idle * 2 * math.pi) * 0.05;
        for (final side in [-1, 1]) {
          canvas.save();
          canvas.translate(head.dx + side * r * 0.42, head.dy - r * 0.78);
          // The right ear flops over a little.
          canvas.rotate(side * (side == 1 ? 0.42 : 0.1) + sway);
          final outer = RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset(0, -r * 0.55), width: r * 0.5, height: r * 1.3),
            Radius.circular(r * 0.25),
          );
          _shape(canvas, Path()..addRRect(outer), _info.body);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(
                  center: Offset(0, -r * 0.5),
                  width: r * 0.24,
                  height: r * 0.95),
              Radius.circular(r * 0.12),
            ),
            Paint()..color = _pink,
          );
          canvas.restore();
        }
      case PetSpecies.panda:
        for (final side in [-1, 1]) {
          _shape(
            canvas,
            _oval(
                head + Offset(side * r * 0.88, -r * 0.72), r * 0.66, r * 0.62),
            _ink,
          );
        }
      case PetSpecies.dog:
      case PetSpecies.dino:
        break;
    }
  }

  /// The puppy's floppy ears hang in front of the head.
  void _frontEars(Canvas canvas, Offset head, double r) {
    if (species != PetSpecies.dog) return;
    final flop = math.sin(idle * 2 * math.pi) * 0.08;
    for (final side in [-1, 1]) {
      canvas.save();
      canvas.translate(head.dx + side * r * 1.02, head.dy - r * 0.62);
      canvas.rotate(side * (0.28 + flop));
      final ear = Path()
        ..moveTo(-side * r * 0.12, 0)
        ..quadraticBezierTo(side * r * 0.4, -r * 0.05, side * r * 0.32, r * 0.7)
        ..quadraticBezierTo(
            side * r * 0.22, r * 1.12, -side * r * 0.05, r * 1.0)
        ..quadraticBezierTo(-side * r * 0.32, r * 0.5, -side * r * 0.12, 0)
        ..close();
      _shape(canvas, ear, _info.accent);
      canvas.restore();
    }
  }

  void _eyes(Canvas canvas, double s, Offset center, double dx, double r) {
    final happyFace = action == PetAction.love ||
        (action == PetAction.eat && t > 0.55) ||
        (mood == PetMood.happy && action == PetAction.play);
    final eyeR = r * 0.17;
    final panda = species == PetSpecies.panda;
    final lineColor = panda ? Colors.white : _ink;

    for (final side in [-1, 1]) {
      // A bored pet's eyes wander, looking for something to do.
      final drift =
          _bored ? math.sin(slow * 2 * math.pi * 3) * eyeR * 0.35 : 0.0;
      final c = center + Offset(side * dx + drift, 0);
      if (happyFace) {
        // Closed, smiling eyes: ^ ^
        canvas.drawArc(
          Rect.fromCenter(
              center: c + Offset(0, eyeR * 0.5),
              width: eyeR * 2.2,
              height: eyeR * 2),
          math.pi * 1.1,
          math.pi * 0.8,
          false,
          Paint()
            ..color = lineColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = s * 0.014
            ..strokeCap = StrokeCap.round,
        );
        continue;
      }
      final lid = mood == PetMood.unwell
          ? 0.55
          : mood == PetMood.tired
              ? 0.45
              : 0.0;
      final open = (1 - blink) * (1 - lid);
      final eyeH = math.max(eyeR * 2.3 * open, s * 0.01);

      if (open <= 0.2) {
        // Shut or nearly: a soft line.
        canvas.drawLine(
          c + Offset(-eyeR, 0),
          c + Offset(eyeR, 0),
          Paint()
            ..color = lineColor
            ..strokeWidth = s * 0.012
            ..strokeCap = StrokeCap.round,
        );
      } else {
        if (panda && open > 0.9) {
          // Light ring so the eye reads against the black patch.
          canvas.drawOval(
            Rect.fromCenter(
                center: c, width: eyeR * 2.3, height: eyeH + eyeR * 0.3),
            Paint()..color = const Color(0xFF5A5A5A),
          );
        }
        canvas.drawOval(
          Rect.fromCenter(center: c, width: eyeR * 2, height: eyeH),
          Paint()..color = const Color(0xFF231A17),
        );
        if (open > 0.5) {
          // Two highlights make the eyes look glossy.
          canvas.drawCircle(c + Offset(-eyeR * 0.32, -eyeR * 0.42), eyeR * 0.42,
              Paint()..color = Colors.white);
          canvas.drawCircle(c + Offset(eyeR * 0.38, eyeR * 0.42), eyeR * 0.18,
              Paint()..color = Colors.white.withValues(alpha: 0.85));
        }
      }

      // Worried brows when sad or worse.
      if (mood == PetMood.sad ||
          mood == PetMood.tired ||
          mood == PetMood.unwell) {
        final browY = c.dy - eyeR * 1.9;
        canvas.drawLine(
          Offset(c.dx - side * eyeR * 1.0, browY - eyeR * 0.45),
          Offset(c.dx + side * eyeR * 0.8, browY + eyeR * 0.15),
          Paint()
            ..color = (panda ? Colors.white : _ink).withValues(alpha: 0.75)
            ..strokeWidth = s * 0.011
            ..strokeCap = StrokeCap.round,
        );
      }
    }

    // A tear when unwell.
    if (mood == PetMood.unwell && action == PetAction.none) {
      final tear = center + Offset(-dx, eyeR * 1.6 + idle * r * 0.2);
      canvas.drawCircle(
        tear,
        r * 0.055,
        Paint()..color = const Color(0xFF7CC4FF).withValues(alpha: 1 - idle),
      );
    }
  }

  void _mouth(Canvas canvas, double s, Offset c, double r) {
    final stroke = Paint()
      ..color = _ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.011
      ..strokeCap = StrokeCap.round;

    if (action == PetAction.eat && t < 0.75) {
      // Chomp: open and close quickly.
      final open = (math.sin(t * math.pi * 10).abs()) * r * 0.22 + r * 0.04;
      canvas.drawOval(
        Rect.fromCenter(
            center: c + Offset(0, r * 0.04), width: r * 0.3, height: open),
        Paint()..color = _mouthInside,
      );
      return;
    }
    if (action == PetAction.drink && t < 0.8) {
      canvas.drawCircle(
          c + Offset(0, r * 0.04), r * 0.07, Paint()..color = _mouthInside);
      return;
    }

    if (action == PetAction.none && _thirsty) {
      // Panting: mouth open, tongue hanging out and bobbing.
      final bob = (math.sin(idle * 2 * math.pi * 3) + 1) / 2;
      canvas.drawOval(
        Rect.fromCenter(
            center: c + Offset(0, r * 0.07), width: r * 0.3, height: r * 0.2),
        Paint()..color = _mouthInside,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: c + Offset(0, r * (0.2 + bob * 0.04)),
            width: r * 0.18,
            height: r * (0.24 + bob * 0.08),
          ),
          Radius.circular(r * 0.09),
        ),
        Paint()..color = _tongue,
      );
      canvas.drawLine(
        c + Offset(0, r * 0.14),
        c + Offset(0, r * (0.26 + bob * 0.06)),
        Paint()
          ..color = _mouthInside.withValues(alpha: 0.5)
          ..strokeWidth = s * 0.004,
      );
      return;
    }
    final yawn = _yawn;
    if (yawn > 0.05) {
      canvas.drawOval(
        Rect.fromCenter(
          center: c + Offset(0, r * 0.08),
          width: r * (0.2 + yawn * 0.12),
          height: r * (0.06 + yawn * 0.3),
        ),
        Paint()..color = _mouthInside,
      );
      return;
    }

    final happy = mood == PetMood.happy ||
        mood == PetMood.content ||
        action == PetAction.love ||
        action == PetAction.play;
    final w = r * 0.4;
    if (happy) {
      // A little "w" smile.
      final path = Path()
        ..moveTo(c.dx - w / 2, c.dy - r * 0.03)
        ..quadraticBezierTo(
            c.dx - w / 4, c.dy + r * 0.12, c.dx, c.dy - r * 0.01)
        ..quadraticBezierTo(
            c.dx + w / 4, c.dy + r * 0.12, c.dx + w / 2, c.dy - r * 0.03);
      if (action == PetAction.love || mood == PetMood.happy) {
        // Open, smiling mouth with a tongue (the puppy sticks it out).
        final dog = species == PetSpecies.dog;
        canvas.drawPath(
          Path()
            ..moveTo(c.dx - w * 0.28, c.dy + r * 0.04)
            ..quadraticBezierTo(
                c.dx, c.dy + r * 0.32, c.dx + w * 0.28, c.dy + r * 0.04)
            ..close(),
          Paint()..color = _mouthInside,
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: c + Offset(0, r * (dog ? 0.2 : 0.14)),
            width: r * 0.17,
            height: r * (dog ? 0.2 : 0.1),
          ),
          Paint()..color = _tongue,
        );
      }
      canvas.drawPath(path, stroke);
    } else {
      // Frown.
      canvas.drawArc(
        Rect.fromCenter(
            center: c + Offset(0, r * 0.12), width: w * 0.8, height: r * 0.22),
        math.pi * 1.15,
        math.pi * 0.7,
        false,
        stroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PetPainter old) =>
      old.idle != idle ||
      old.blink != blink ||
      old.t != t ||
      old.action != action ||
      old.mood != mood ||
      old.species != species ||
      old.slow != slow ||
      old.needs != needs;
}
