import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../../core/ai/ai_access.dart';

/// One line under an "AI builds your plan" option saying what it costs this
/// user: nothing, with how many free plans are left when that applies.
///
/// The free allowance is set by the admin on the server, so this never
/// quotes a fixed number it can't read.
class AiPlanAllowanceText extends ConsumerWidget {
  const AiPlanAllowanceText({super.key, this.style, this.textAlign});

  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(aiAccessProvider);
    final left = ref.watch(freeAiPlansLeftProvider).valueOrNull;
    final text = switch (access) {
      AiAccess.none => 'Free with sign-in: a few AI plans every month',
      AiAccess.free => left == null
          ? 'Free: a few AI plans every month'
          : left == 0
              ? 'No free AI plans left this month'
              : '$left free AI plan${left == 1 ? '' : 's'} left this month',
      AiAccess.premium => 'Describe your goal, AI builds the plan',
    };
    return Text(text, style: style, textAlign: textAlign);
  }
}
