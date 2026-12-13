import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/sync/account_service.dart';

/// The global AI switches and limits (one row in `public.ai_settings`).
class AiLimits {
  const AiLimits({
    required this.enabled,
    required this.dailyLimit,
    required this.monthlyLimit,
    required this.perMinuteLimit,
    required this.maxOutputTokens,
    required this.freeMonthlyLimit,
    this.provider = AiProvider.gemini,
  });

  factory AiLimits.fromRow(Map<String, dynamic> r) => AiLimits(
        enabled: r['enabled'] == true,
        dailyLimit: (r['daily_limit'] as num?)?.toInt() ?? 20,
        monthlyLimit: (r['monthly_limit'] as num?)?.toInt() ?? 300,
        perMinuteLimit: (r['per_minute_limit'] as num?)?.toInt() ?? 5,
        maxOutputTokens: (r['max_output_tokens'] as num?)?.toInt() ?? 8192,
        freeMonthlyLimit: (r['free_monthly_limit'] as num?)?.toInt() ?? 3,
        provider: r['provider'] == 'nvidia' ? AiProvider.nvidia : AiProvider.gemini,
      );

  final bool enabled;
  final int dailyLimit;
  final int monthlyLimit;
  final int perMinuteLimit;
  final int maxOutputTokens;

  /// AI-built plans a free, signed-in account gets each month. 0 = none.
  final int freeMonthlyLimit;

  /// Which model answers AI requests. Saved on its own with
  /// [AdminAiRepository.setProvider], not with the limits.
  final AiProvider provider;

  AiLimits copyWith({
    bool? enabled,
    int? dailyLimit,
    int? monthlyLimit,
    int? perMinuteLimit,
    int? maxOutputTokens,
    int? freeMonthlyLimit,
  }) =>
      AiLimits(
        enabled: enabled ?? this.enabled,
        dailyLimit: dailyLimit ?? this.dailyLimit,
        monthlyLimit: monthlyLimit ?? this.monthlyLimit,
        perMinuteLimit: perMinuteLimit ?? this.perMinuteLimit,
        maxOutputTokens: maxOutputTokens ?? this.maxOutputTokens,
        freeMonthlyLimit: freeMonthlyLimit ?? this.freeMonthlyLimit,
        provider: provider,
      );
}

/// The AI service behind the app's server proxy (supabase/functions/gemini).
enum AiProvider {
  gemini('gemini', 'Gemini', 'Google'),
  nvidia('nvidia', 'NVIDIA', 'Kimi on NVIDIA');

  const AiProvider(this.id, this.label, this.detail);
  final String id;
  final String label;
  final String detail;
}

/// One account's AI use this month.
class AiAccountUsage {
  const AiAccountUsage({
    required this.email,
    required this.isPremium,
    required this.dailyLimit,
    required this.blocked,
    required this.usedToday,
    required this.usedMonth,
    required this.tokensMonth,
  });

  factory AiAccountUsage.fromRow(Map<String, dynamic> r) => AiAccountUsage(
        email: (r['email'] ?? '').toString(),
        isPremium: r['is_premium'] == true,
        dailyLimit: (r['ai_daily_limit'] as num?)?.toInt(),
        blocked: r['ai_blocked'] == true,
        usedToday: (r['used_today'] as num?)?.toInt() ?? 0,
        usedMonth: (r['used_month'] as num?)?.toInt() ?? 0,
        tokensMonth: (r['tokens_month'] as num?)?.toInt() ?? 0,
      );

  final String email;
  final bool isPremium;

  /// Null = the global daily limit.
  final int? dailyLimit;
  final bool blocked;
  final int usedToday;
  final int usedMonth;
  final int tokensMonth;
}

/// Admin-only reads and writes for AI. The server re-checks `is_admin()` in
/// every function used here.
class AdminAiRepository {
  AdminAiRepository._();
  static final AdminAiRepository instance = AdminAiRepository._();

  SupabaseClient get _client => AccountService.instance.client;

  Future<AiLimits> limits() async {
    final row = await _client.from('ai_settings').select().single();
    return AiLimits.fromRow(row);
  }

  Future<void> saveLimits(AiLimits l) => _client.rpc<void>(
        'set_ai_settings',
        params: {
          'enabled': l.enabled,
          'daily_limit': l.dailyLimit,
          'monthly_limit': l.monthlyLimit,
          'per_minute_limit': l.perMinuteLimit,
          'max_output_tokens': l.maxOutputTokens,
          'free_monthly_limit': l.freeMonthlyLimit,
        },
      );

  /// Switches the model for every AI request from now on.
  Future<void> setProvider(AiProvider provider) => _client.rpc<void>(
        'set_ai_provider',
        params: {'provider': provider.id},
      );

  Future<List<AiAccountUsage>> usage() async {
    final rows = await _client.rpc<List<dynamic>>('admin_ai_usage');
    return rows
        .map((r) => AiAccountUsage.fromRow(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  /// [dailyLimit] null resets the account to the global limit.
  Future<void> setUser(String email,
          {required int? dailyLimit, required bool blocked}) =>
      _client.rpc<void>(
        'set_user_ai',
        params: {
          'target_email': email,
          'daily_limit': dailyLimit,
          'blocked': blocked,
        },
      );
}
