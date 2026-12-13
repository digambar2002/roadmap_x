import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/premium/providers/premium_provider.dart';
import '../subscription/entitlements.dart';
import '../sync/account_service.dart';
import '../sync/sync_config.dart';
import 'ai_rate_limiter.dart';
import 'gemini_rest_client.dart';

/// How this user gets AI, if at all.
///
/// There is no "bring your own key": AI costs real money, so every request
/// goes through the app's server, which holds the one Gemini key and applies
/// the limits the admin set (see supabase/functions/gemini).
enum AiAccess {
  /// No AI: signed out, or the build has no server.
  none,

  /// Signed in on the free plan: a few AI-built plans a month. Enough to try
  /// the app's best feature; the coach (briefings, reviews, chat) stays with
  /// Premium.
  free,

  /// Premium: the coach and plans, within the admin's daily/monthly limits.
  premium,
}

/// The one model the app asks for. The server decides what it actually runs.
const aiModel = AiRateLimiter.freeModel;

final aiAccessProvider = Provider<AiAccess>((ref) {
  final account = ref.watch(accountProvider).valueOrNull;
  final signedIn =
      account?.isSignedIn ?? AccountService.instance.state.isSignedIn;
  if (SyncConfig.isConfigured && signedIn) {
    return ref.watch(isPremiumProvider) ? AiAccess.premium : AiAccess.free;
  }
  return AiAccess.none;
});

/// Whether AI can build a plan for this user at all (any access but none).
final canUseAiPlansProvider = Provider<bool>(
  (ref) => ref.watch(aiAccessProvider) != AiAccess.none,
);

/// The Gemini client for the current access, or null with no AI.
final geminiRestClientProvider = Provider<GeminiRestClient?>((ref) {
  switch (ref.watch(aiAccessProvider)) {
    case AiAccess.none:
      return null;
    case AiAccess.free:
    case AiAccess.premium:
      return GeminiRestClient(
        apiKey: '',
        proxyUrl: Uri.parse('${SyncConfig.supabaseUrl}/functions/v1/gemini'),
        authToken: _freshAccessToken,
        refreshAuth: _renewAccessToken,
      );
  }
});

/// The signed-in user's token, renewed first if it has expired or is about
/// to. The app may have been in the background past the hourly expiry, and
/// the AI call would otherwise be rejected as "session expired".
Future<String?> _freshAccessToken() async {
  final auth = AccountService.instance.client.auth;
  final session = auth.currentSession;
  if (session == null) return null;
  final expiresAt = session.expiresAt;
  final soon = expiresAt != null &&
      DateTime.fromMillisecondsSinceEpoch(expiresAt * 1000)
          .isBefore(DateTime.now().add(const Duration(minutes: 1)));
  if (session.isExpired || soon) return _renewAccessToken();
  return session.accessToken;
}

Future<String?> _renewAccessToken() async {
  final auth = AccountService.instance.client.auth;
  try {
    final res = await auth.refreshSession();
    return res.session?.accessToken ?? auth.currentSession?.accessToken;
  } catch (_) {
    return auth.currentSession?.accessToken;
  }
}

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
    required this.isPremium,
    required this.usedToday,
    required this.dailyLimit,
    required this.usedMonth,
    required this.monthlyLimit,
  });

  factory AiUsageStatus.fromJson(Map<String, dynamic> j) {
    final premium = j['is_premium'] != false;
    return AiUsageStatus(
      enabled: j['enabled'] == true,
      isPremium: premium,
      usedToday: (j['used_today'] as num?)?.toInt() ?? 0,
      dailyLimit: (j['daily_limit'] as num?)?.toInt() ?? 0,
      usedMonth: (j['used_month'] as num?)?.toInt() ?? 0,
      // Free accounts are limited by the month only.
      monthlyLimit:
          ((premium ? j['monthly_limit'] : j['free_monthly_limit']) as num?)
                  ?.toInt() ??
              (premium ? 0 : Entitlements.freeAiPlansPerMonth),
    );
  }

  final bool enabled;
  final bool isPremium;
  final int usedToday;
  final int dailyLimit;
  final int usedMonth;
  final int monthlyLimit;

  int get leftToday => (dailyLimit - usedToday).clamp(0, dailyLimit);
  int get leftThisMonth => (monthlyLimit - usedMonth).clamp(0, monthlyLimit);
}

/// Reads the caller's usage from the server.
Future<AiUsageStatus?> _fetchUsageStatus() async {
  final result = await AccountService.instance.client
      .rpc<dynamic>('ai_usage_status')
      .timeout(const Duration(seconds: 8));
  if (result is! Map) return null;
  return AiUsageStatus.fromJson(Map<String, dynamic>.from(result));
}

/// Null when there is no AI access. Refresh with `ref.invalidate`.
final aiUsageStatusProvider =
    FutureProvider.autoDispose<AiUsageStatus?>((ref) async {
  if (ref.watch(aiAccessProvider) == AiAccess.none) return null;
  return _fetchUsageStatus();
});

/// Free AI plans left this month, or null when the user isn't on the free
/// allowance or the count can't be fetched (the server still enforces it).
///
/// Not auto-disposed: [PremiumGate.ensureAi] reads its future once, and an
/// auto-disposed provider could be thrown away before it answered.
final freeAiPlansLeftProvider = FutureProvider<int?>((ref) async {
  if (ref.watch(aiAccessProvider) != AiAccess.free) return null;
  try {
    final status = await _fetchUsageStatus();
    if (status == null || !status.enabled) return null;
    return status.leftThisMonth;
  } catch (_) {
    return null;
  }
});
