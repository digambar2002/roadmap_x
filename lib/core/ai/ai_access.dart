import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/premium/providers/premium_provider.dart';
import '../sync/account_service.dart';
import '../sync/sync_config.dart';
import 'ai_rate_limiter.dart';
import 'gemini_rest_client.dart';

/// How this user gets AI, if at all.
///
/// There is no "bring your own key" any more: AI costs real money, so every
/// request goes through the app's server, which holds the one Gemini key and
/// applies the limits the admin set (see supabase/functions/gemini).
enum AiAccess {
  /// No AI: signed out, not Premium, or the build has no server.
  none,

  /// Premium: calls go through the app's server.
  premium,
}

/// The one model the app asks for. The server decides what it actually runs.
const aiModel = AiRateLimiter.freeModel;

final aiAccessProvider = Provider<AiAccess>((ref) {
  final account = ref.watch(accountProvider).valueOrNull;
  final signedIn =
      account?.isSignedIn ?? AccountService.instance.state.isSignedIn;
  if (SyncConfig.isConfigured && signedIn && ref.watch(isPremiumProvider)) {
    return AiAccess.premium;
  }
  return AiAccess.none;
});

/// The Gemini client for the current access, or null with no AI.
final geminiRestClientProvider = Provider<GeminiRestClient?>((ref) {
  switch (ref.watch(aiAccessProvider)) {
    case AiAccess.none:
      return null;
    case AiAccess.premium:
      return GeminiRestClient(
        apiKey: '',
        proxyUrl: Uri.parse('${SyncConfig.supabaseUrl}/functions/v1/gemini'),
        authToken: () async =>
            AccountService.instance.client.auth.currentSession?.accessToken,
      );
  }
});

/// Earlier builds let people paste their own Gemini key. Drop it from the
/// device so it is not left lying around unused.
Future<void> forgetLegacyAiKey(SharedPreferences prefs) async {
  await prefs.remove('gemini_api_key');
  await prefs.remove('gemini_model');
}

/// How much AI this account has used and may use.
class AiUsageStatus {
  const AiUsageStatus({
    required this.enabled,
    required this.usedToday,
    required this.dailyLimit,
    required this.usedMonth,
    required this.monthlyLimit,
  });

  factory AiUsageStatus.fromJson(Map<String, dynamic> j) => AiUsageStatus(
        enabled: j['enabled'] == true,
        usedToday: (j['used_today'] as num?)?.toInt() ?? 0,
        dailyLimit: (j['daily_limit'] as num?)?.toInt() ?? 0,
        usedMonth: (j['used_month'] as num?)?.toInt() ?? 0,
        monthlyLimit: (j['monthly_limit'] as num?)?.toInt() ?? 0,
      );

  final bool enabled;
  final int usedToday;
  final int dailyLimit;
  final int usedMonth;
  final int monthlyLimit;

  int get leftToday => (dailyLimit - usedToday).clamp(0, dailyLimit);
}

/// Null when there is no AI access. Refresh with `ref.invalidate`.
final aiUsageStatusProvider =
    FutureProvider.autoDispose<AiUsageStatus?>((ref) async {
  if (ref.watch(aiAccessProvider) == AiAccess.none) return null;
  final result =
      await AccountService.instance.client.rpc<dynamic>('ai_usage_status');
  if (result is! Map) return null;
  return AiUsageStatus.fromJson(Map<String, dynamic>.from(result));
});
