import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'ai_access.dart';
import 'gemini_service.dart';

/// Goal planning and "Organise with AI", through the Premium server route;
/// null without AI access.
final geminiServiceProvider = Provider<GeminiService?>((ref) {
  final api = ref.watch(geminiRestClientProvider);
  if (api == null) return null;
  return GeminiService(apiKey: api.apiKey, model: aiModel, api: api);
});
