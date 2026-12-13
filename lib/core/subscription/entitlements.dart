/// What the free tier includes, and what activation unlocks.
///
/// The free tier is the whole app running locally: goals, milestones, tasks,
/// schedule, streaks and analytics. Paid adds the things
/// that either cost money to run or only make sense across devices.
class Entitlements {
  const Entitlements._();

  /// Active (non-archived) goals allowed without activation. Archiving frees a
  /// slot, and nothing is ever deleted or hidden when a subscription lapses —
  /// existing goals stay readable and editable, only creating new ones stops.
  static const int freeActiveGoalLimit = 3;

  /// AI-built plans a free, signed-in account gets each calendar month,
  /// through the app's server. Keep in step with AI_FREE_MONTHLY_CAP in
  /// supabase/functions/gemini.
  static const int freeAiPlansPerMonth = 3;

  /// Where users are told to write to ask for activation. Change this to
  /// whichever address you actually watch.
  static const String supportEmail = 'digambar.chaudhari@networcx.io';

  /// Where account and data deletion requests go. The public deletion page
  /// (Play Store requirement) tells people to write here.
  static const String privacyEmail = 'support@naviwix.com';

  /// Public pages, also linked from the Play Store listing.
  static const String privacyPolicyUrl =
      'https://naviwix.com/roadmapx/privacy-policy';
  static const String termsUrl = 'https://naviwix.com/roadmapx/terms';
  static const String deleteAccountUrl =
      'https://naviwix.com/roadmapx/delete-account';

  static const String productName = 'RoadmapX Premium';

  static const List<String> perks = [
    'Realtime sync across all your devices',
    'Cloud backup — restore onto a new phone in seconds',
    'AI coach: daily briefings, weekly reviews, and plan adjustments',
    'Unlimited goals',
    'No ads',
  ];
}
