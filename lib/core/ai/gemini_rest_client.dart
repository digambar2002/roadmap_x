import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// A failed Gemini call, with Google's own status and message.
class GeminiApiException implements Exception {
  const GeminiApiException({
    required this.httpStatus,
    required this.status,
    required this.message,
    this.details = '',
  });

  /// HTTP status code, or 0 when the response itself was unusable.
  final int httpStatus;

  /// Google's status string ("RESOURCE_EXHAUSTED", "NOT_FOUND", …) or one of
  /// ours: "EMPTY", "TRUNCATED", "BLOCKED".
  final String status;
  final String message;

  /// The raw `details` array (retry delay, quota ids), for classification.
  final String details;

  /// Everything, for matching on quota and retry hints.
  String get fullText => '$httpStatus $status $message $details';

  @override
  String toString() => 'GeminiApiException($httpStatus $status): $message';
}

/// Calls Gemini's `generateContent` REST endpoint directly.
///
/// This replaces the `google_generative_ai` Dart package, which Google has
/// deprecated and which predates the Gemini 3 models: it always sent `topK`,
/// which newer models can reject, it could fail to parse their "thinking"
/// response parts, and its error types hid what Google actually said.
/// Here the request carries only widely supported settings, thought parts
/// are skipped, and every failure keeps Google's status and message.
class GeminiRestClient {
  GeminiRestClient({
    required this.apiKey,
    http.Client? client,
    this.proxyUrl,
    this.authToken,
    this.refreshAuth,
  }) : _client = client ?? http.Client();

  /// The user's own key. Empty when calls go through [proxyUrl].
  final String apiKey;
  final http.Client _client;

  /// The app's server-side AI endpoint (a Supabase Edge Function holding the
  /// Gemini key). When set, requests go there with the signed-in user's
  /// token instead of to Google with a personal key, so Premium users never
  /// need a key of their own. The function replies in Gemini's own format.
  final Uri? proxyUrl;
  final Future<String?> Function()? authToken;

  /// Gets a fresh sign-in token after the server rejected the current one
  /// (it expires hourly and may not have been renewed yet after the app
  /// sat in the background). The request is then sent once more.
  final Future<String?> Function()? refreshAuth;

  bool get usesProxy => proxyUrl != null;

  static const _host = 'generativelanguage.googleapis.com';

  /// Returns the model's JSON text answer.
  Future<String> generateJson({
    required String model,
    required String prompt,
    double temperature = 0.7,
    // Room for the model's thinking as well as the answer: Gemini 3 thinks
    // by default, and 2048 tokens could be used up before any JSON appeared.
    int maxOutputTokens = 8192,
    Duration? timeout,
  }) async {
    // Through the app's server the answer may come from a slower reasoning
    // model; the server allows it up to two minutes.
    final limit =
        timeout ?? Duration(seconds: proxyUrl != null ? 130 : 60);
    final request = {
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': prompt},
          ],
        },
      ],
      'generationConfig': {
        'temperature': temperature,
        'topP': 0.95,
        'maxOutputTokens': maxOutputTokens,
        'responseMimeType': 'application/json',
      },
    };

    final http.Response response;
    if (proxyUrl != null) {
      final token = await authToken?.call();
      if (token == null || token.isEmpty) {
        throw const GeminiApiException(
          httpStatus: 401,
          status: 'UNAUTHENTICATED',
          message: 'Sign in to use the AI included with Premium.',
        );
      }
      Future<http.Response> send(String bearer) => _client
          .post(
            proxyUrl!,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $bearer',
            },
            body: jsonEncode({'model': model, 'request': request}),
          )
          .timeout(limit);
      var first = await send(token);
      // An expired token is rejected before any AI quota is used, so one
      // retry with a renewed token costs the user nothing.
      if (first.statusCode == 401 && refreshAuth != null) {
        final renewed = await refreshAuth!.call();
        if (renewed != null && renewed.isNotEmpty && renewed != token) {
          first = await send(renewed);
        }
      }
      response = first;
    } else {
      response = await _client
          .post(
            Uri.https(_host, '/v1beta/models/$model:generateContent'),
            headers: {
              'Content-Type': 'application/json',
              'x-goog-api-key': apiKey,
            },
            body: jsonEncode(request),
          )
          .timeout(limit);
    }

    // Always UTF-8: without a charset header `response.body` falls back to
    // Latin-1, which garbles emoji and non-English text.
    final decoded =
        _decode(utf8.decode(response.bodyBytes, allowMalformed: true));
    if (response.statusCode != 200) {
      final error = decoded is Map ? decoded['error'] : null;
      throw GeminiApiException(
        httpStatus: response.statusCode,
        status: error is Map ? '${error['status'] ?? ''}' : '',
        message: error is Map
            ? '${error['message'] ?? ''}'
            : 'HTTP ${response.statusCode}',
        details: error is Map && error['details'] != null
            ? jsonEncode(error['details'])
            : '',
      );
    }
    if (decoded is! Map) {
      throw const GeminiApiException(
        httpStatus: 0,
        status: 'EMPTY',
        message: 'The AI returned an unreadable response.',
      );
    }

    final feedback = decoded['promptFeedback'];
    if (feedback is Map && feedback['blockReason'] != null) {
      throw GeminiApiException(
        httpStatus: 200,
        status: 'BLOCKED',
        message: 'The AI declined this request (${feedback['blockReason']}).',
      );
    }

    final candidates = decoded['candidates'];
    final first =
        candidates is List && candidates.isNotEmpty ? candidates.first : null;
    final parts = first is Map && first['content'] is Map
        ? (first['content'] as Map)['parts']
        : null;
    final text = StringBuffer();
    if (parts is List) {
      for (final part in parts) {
        // Skip the model's thinking; keep only the answer.
        if (part is Map && part['thought'] != true && part['text'] is String) {
          text.write(part['text']);
        }
      }
    }
    final answer = _stripFences(text.toString().trim());
    if (answer.isEmpty) {
      final reason = first is Map ? '${first['finishReason'] ?? ''}' : '';
      throw GeminiApiException(
        httpStatus: 200,
        status: reason == 'MAX_TOKENS'
            ? 'TRUNCATED'
            : (reason == 'SAFETY' ? 'BLOCKED' : 'EMPTY'),
        message:
            'The AI returned no answer${reason.isEmpty ? '' : ' ($reason)'}.',
      );
    }
    return answer;
  }

  static Object? _decode(String body) {
    try {
      return jsonDecode(body);
    } catch (_) {
      return null;
    }
  }

  /// Models sometimes wrap JSON in a ```json fence despite the MIME type.
  static String _stripFences(String s) {
    final m = RegExp(r'^```(?:json)?\s*([\s\S]*?)\s*```$').firstMatch(s);
    return m == null ? s : m.group(1)!.trim();
  }
}

/// A refusal from the app's own server (AI switched off, account blocked,
/// or one of the admin-set limits), as opposed to one from Google. Its
/// message is already written for the user.
///
/// Quota ids are `RoadmapX:<reason>`; older deployments used names such as
/// `RoadmapXFreePlansPerMonth`, which are matched too.
bool isAppQuotaError(GeminiApiException e) =>
    RegExp(r'RoadmapX[:A-Z]').hasMatch(e.details);

/// What to tell the user about a failed call, and whether the free model
/// should be tried instead.
enum GeminiFailure {
  rateLimited,
  modelNotFound,
  badKey,
  overloaded,
  rejected,
  truncated,
  blocked,
  empty,
}

GeminiFailure classifyGeminiError(GeminiApiException e) {
  final s = e.status.toUpperCase();
  final m = e.message.toLowerCase();
  if (e.httpStatus == 429 || s == 'RESOURCE_EXHAUSTED') {
    return GeminiFailure.rateLimited;
  }
  if (e.httpStatus == 404 || s == 'NOT_FOUND')
    return GeminiFailure.modelNotFound;
  if (e.httpStatus == 401 ||
      e.httpStatus == 403 ||
      s == 'PERMISSION_DENIED' ||
      s == 'UNAUTHENTICATED' ||
      m.contains('api key not valid') ||
      m.contains('api_key_invalid')) {
    return GeminiFailure.badKey;
  }
  if (e.httpStatus >= 500 || s == 'UNAVAILABLE' || s == 'INTERNAL') {
    return GeminiFailure.overloaded;
  }
  if (s == 'TRUNCATED') return GeminiFailure.truncated;
  if (s == 'BLOCKED') return GeminiFailure.blocked;
  if (s == 'EMPTY') return GeminiFailure.empty;
  return GeminiFailure.rejected;
}

/// A short, honest message for each failure. Unknown rejections show
/// Google's own words so the cause is never hidden again.
String geminiFailureMessage(
        GeminiFailure f, GeminiApiException e, String model) =>
    switch (f) {
      GeminiFailure.modelNotFound =>
        'AI is temporarily unavailable. Please try again later.',
      // 401 from our server ("Session expired. Sign in again.") is worth
      // showing; anything else would be a key problem the user can't fix.
      GeminiFailure.badKey => e.httpStatus == 401 && e.message.isNotEmpty
          ? e.message
          : 'AI isn\'t available right now. Please try again later.',
      GeminiFailure.overloaded =>
        'The AI is busy right now. Try again in a minute.',
      GeminiFailure.truncated =>
        'The answer was cut off. Try again, or shorten the text.',
      GeminiFailure.blocked =>
        'The AI declined this request. Try rewording it.',
      GeminiFailure.empty => 'The AI returned an empty answer. Try again.',
      GeminiFailure.rejected =>
        'The AI couldn\'t process this: ${_short(e.message)}',
      GeminiFailure.rateLimited => 'Too many requests. Try again shortly.',
    };

String _short(String s) => s.length > 160
    ? '${s.substring(0, 157)}…'
    : (s.isEmpty ? 'unknown error' : s);
