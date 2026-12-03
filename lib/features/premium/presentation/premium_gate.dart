import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/subscription/entitlements.dart';
import '../../goals/data/goal_repository.dart';
import '../providers/premium_provider.dart';
import '../../../core/layout/adaptive_sheet.dart';

/// Gates for the paid features.
///
/// Every gate is a soft one: nothing already created is hidden, disabled or
/// deleted when a user is not activated. A lapsed subscription costs you the
/// ability to add more and to sync — never access to what you already wrote.
class PremiumGate {
  const PremiumGate._();

  /// Call before creating a goal. Returns false when the free limit is
  /// reached, having already shown the upsell.
  static Future<bool> ensureGoalSlot(
      BuildContext context, WidgetRef ref) async {
    if (ref.read(isPremiumProvider)) return true;

    final active = await GoalRepository.instance.activeCount();
    if (active < Entitlements.freeActiveGoalLimit) return true;
    if (!context.mounted) return false;

    await _showUpsell(
      context,
      title: 'Goal limit reached',
      message: 'The free tier keeps ${Entitlements.freeActiveGoalLimit} goals '
          'active at once. Archive one to free a slot, or activate '
          '${Entitlements.productName} for unlimited goals.',
    );
    return false;
  }

  /// Call before opening an AI feature.
  static Future<bool> ensureAi(BuildContext context, WidgetRef ref) async {
    if (ref.read(isPremiumProvider)) return true;

    await _showUpsell(
      context,
      title: 'AI coach is a premium feature',
      message: 'Daily briefings, weekly reviews and AI-built plans come with '
          '${Entitlements.productName}.',
    );
    return false;
  }

  static Future<void> _showUpsell(
    BuildContext context, {
    required String title,
    required String message,
  }) async {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    await showAdaptiveSheet<void>(
      context: context,
      backgroundColor: cs.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  Navigator.pop(sheetContext);
                  sheetContext.push('/premium');
                },
                child: Text('See ${Entitlements.productName}'),
              ),
            ),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () => Navigator.pop(sheetContext),
                child: const Text('Not now'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
