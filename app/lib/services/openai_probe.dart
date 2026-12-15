import 'dart:convert';

import 'package:news_core/news_core.dart';

import '../core/translate_providers.dart';

Future<List<String>> fetchOpenAiModels({required String baseUrl, required String key}) {
  return _withClient((client) async {
    final response = await client.sendGet(
      '${normalizeOpenAiBase(baseUrl)}/models',
      headers: _auth(key),
    );
    final body = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(openAiFailure(response.statusCode, body));
    }
    return openAiModelIds(jsonDecode(body));
  });
}

Future<String> testOpenAiConnection({
  required String baseUrl,
  required String key,
  required String model,
}) {
  return _withClient((client) async {
    final response = await client.sendPost(
      '${normalizeOpenAiBase(baseUrl)}/chat/completions',
      {
        'model': model,
        'temperature': 0,
        'messages': [
          {'role': 'user', 'content': 'Reply with OK.'},
        ],
      },
      headers: _auth(key),
    );
    final body = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(openAiFailure(response.statusCode, body));
    }
    final reply = openAiReply(jsonDecode(body));
    if (reply == null) throw Exception('接口有响应，但没有返回文本');
    return reply;
  });
}

Map<String, String> _auth(String key) => {
      'Authorization': 'Bearer $key',
      'Accept': 'application/json',
    };

Future<T> _withClient<T>(Future<T> Function(FetchClient client) action) async {
  final client = FetchClient(timeout: const Duration(seconds: 25));
  try {
    return await action(client);
  } finally {
    client.close();
  }
}
