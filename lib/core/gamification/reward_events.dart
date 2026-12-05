import 'dart:async';

/// XP just earned by a tick, for the little "+10 XP" that floats up.
///
/// Fired from the data layer (habit check-ins, task completion) so every
/// screen that ticks something gets the same feedback without wiring it up.
class RewardEvents {
  RewardEvents._();
  static final RewardEvents instance = RewardEvents._();

  final _controller = StreamController<int>.broadcast();

  Stream<int> get stream => _controller.stream;

  void earned(int xp) {
    if (xp > 0) _controller.add(xp);
  }
}
