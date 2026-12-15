import 'dart:convert';

import 'package:crypto/crypto.dart';

class TranslateProvider {
  const TranslateProvider({
    required this.id,
    required this.kind,
    this.enabled = true,
    this.name = '',
    this.baseUrl = '',
    this.appId = '',
    this.keys = const [],
    this.models = const [],
  });

  final String id;
  final String kind;
  final bool enabled;
  final String name;
  final String baseUrl;
  final String appId;
  final List<String> keys;
  final List<String> models;

  static const defaults = [
    TranslateProvider(id: 'transmart', kind: 'transmart'),
    TranslateProvider(id: 'google', kind: 'google'),
    TranslateProvider(id: 'mymemory', kind: 'mymemory'),
  ];

  static const addable = ['baidu', 'youdao', 'caiyun', 'deepl', 'tencent', 'aliyun', 'openai'];

  bool get builtin => kind == 'transmart' || kind == 'google' || kind == 'mymemory';

  bool get usesAppId => kind == 'baidu' || kind == 'youdao' || kind == 'tencent' || kind == 'aliyun';

  bool get usesModels => kind == 'openai';

  bool get usesBaseUrl => kind == 'openai' || kind == 'deepl';

  List<String> get filledKeys => [for (final key in keys) if (key.trim().isNotEmpty) key.trim()];

  List<String> get filledModels => [for (final model in models) if (model.trim().isNotEmpty) model.trim()];

  bool get ready {
    if (!enabled) return false;
    if (builtin) return true;
    if (usesAppId && appId.trim().isEmpty) return false;
    if (filledKeys.isEmpty) return false;
    if (usesModels && filledModels.isEmpty) return false;
    if (kind == 'openai' && baseUrl.trim().isEmpty) return false;
    return true;
  }

  int get charLimit {
    return switch (kind) {
      'mymemory' => 480,
      'transmart' || 'caiyun' || 'youdao' || 'aliyun' => 1800,
      'baidu' || 'tencent' => 2000,
      'openai' => 1200,
      _ => 4000,
    };
  }

  String label(bool chinese) {
    if (kind == 'openai') {
      if (name.trim().isNotEmpty) return name.trim();
      return chinese ? 'OpenAI 兼容' : 'OpenAI-compatible';
    }
    return switch (kind) {
      'transmart' => chinese ? '腾讯交互翻译' : 'Tencent Transmart',
      'google' => chinese ? '谷歌翻译' : 'Google Translate',
      'mymemory' => 'MyMemory',
      'baidu' => chinese ? '百度翻译' : 'Baidu Translate',
      'youdao' => chinese ? '有道翻译' : 'Youdao Translate',
      'caiyun' => chinese ? '彩云小译' : 'Caiyun',
      'deepl' => 'DeepL',
      'tencent' => chinese ? '腾讯云机器翻译' : 'Tencent Cloud',
      'aliyun' => chinese ? '阿里云机器翻译' : 'Alibaba Cloud',
      _ => name.trim().isEmpty ? kind : name.trim(),
    };
  }

  TranslateProvider copyWith({
    bool? enabled,
    String? name,
    String? baseUrl,
    String? appId,
    List<String>? keys,
    List<String>? models,
  }) {
    return TranslateProvider(
      id: id,
      kind: kind,
      enabled: enabled ?? this.enabled,
      name: name ?? this.name,
      baseUrl: baseUrl ?? this.baseUrl,
      appId: appId ?? this.appId,
      keys: keys ?? this.keys,
      models: models ?? this.models,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'enabled': enabled,
        'name': name,
        'baseUrl': baseUrl,
        'appId': appId,
        'models': models,
      };

  factory TranslateProvider.fromJson(Map<String, dynamic> json) {
    return TranslateProvider(
      id: json['id'] as String? ?? '',
      kind: json['kind'] as String? ?? '',
      enabled: json['enabled'] as bool? ?? true,
      name: json['name'] as String? ?? '',
      baseUrl: json['baseUrl'] as String? ?? '',
      appId: json['appId'] as String? ?? '',
      models: (json['models'] as List?)?.map((item) => '$item').toList() ?? const [],
    );
  }
}

List<TranslateProvider> decodeProviders(Object? raw) {
  if (raw is! List) return TranslateProvider.defaults;
  final parsed = <TranslateProvider>[];
  for (final item in raw) {
    if (item is Map) {
      final provider = TranslateProvider.fromJson(Map<String, dynamic>.from(item));
      if (provider.id.isNotEmpty && provider.kind.isNotEmpty) parsed.add(provider);
    }
  }
  if (parsed.isEmpty) return TranslateProvider.defaults;
  final seen = parsed.map((provider) => provider.id).toSet();
  return [
    ...parsed,
    for (final builtin in TranslateProvider.defaults)
      if (!seen.contains(builtin.id)) builtin,
  ];
}

List<TranslateProvider> translateRoute(List<TranslateProvider> providers) =>
    [for (final provider in providers) if (provider.ready) provider];

List<TranslateProvider> applySecretMap(List<TranslateProvider> providers, Map<String, List<String>> secrets) {
  return [
    for (final provider in providers)
      secrets.containsKey(provider.id) ? provider.copyWith(keys: secrets[provider.id]!) : provider,
  ];
}

Map<String, List<String>> secretMapFromJson(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const {};
  final decoded = jsonDecode(raw);
  if (decoded is! Map) return const {};
  return {
    for (final entry in decoded.entries)
      if (entry.value is List) '${entry.key}': [for (final item in entry.value as List) '$item'],
  };
}

TranslateProvider legacyOpenAiProvider({
  required String key,
  required String baseUrl,
  required String model,
}) {
  return TranslateProvider(
    id: 'legacy-openai',
    kind: 'openai',
    name: 'DeepSeek',
    baseUrl: baseUrl.trim().isEmpty ? 'https://api.deepseek.com/v1' : baseUrl.trim(),
    keys: [key.trim()],
    models: [model.trim().isEmpty ? 'deepseek-chat' : model.trim()],
  );
}

String baiduSign(String appId, String query, String salt, String secret) {
  return md5.convert(utf8.encode('$appId$query$salt$secret')).toString();
}

String youdaoInput(String query) {
  if (query.length <= 20) return query;
  return query.substring(0, 10) + query.length.toString() + query.substring(query.length - 10);
}

String youdaoSign(String appKey, String query, String salt, String curtime, String secret) {
  return sha256.convert(utf8.encode(appKey + youdaoInput(query) + salt + curtime + secret)).toString();
}

String tencentAuthorization({
  required String secretId,
  required String secretKey,
  required String payload,
  required int timestamp,
}) {
  final date = _utcDate(timestamp);
  final hashedPayload = sha256.convert(utf8.encode(payload)).toString();
  const signedHeaders = 'content-type;host;x-tc-action';
  final canonical = 'POST\n/\n\n'
      'content-type:application/json; charset=utf-8\n'
      'host:tmt.tencentcloudapi.com\n'
      'x-tc-action:texttranslate\n'
      '\n$signedHeaders\n$hashedPayload';
  final scope = '$date/tmt/tc3_request';
  final toSign = 'TC3-HMAC-SHA256\n$timestamp\n$scope\n${sha256.convert(utf8.encode(canonical))}';
  final signing = _hmac(_hmac(_hmac(utf8.encode('TC3$secretKey'), date), 'tmt'), 'tc3_request');
  final signature = _hex(_hmac(signing, toSign));
  return 'TC3-HMAC-SHA256 Credential=$secretId/$scope, SignedHeaders=$signedHeaders, Signature=$signature';
}

String aliyunSignature({
  required String secret,
  required Map<String, String> params,
}) {
  final keys = params.keys.toList()..sort();
  final canonical = keys.map((key) => '${_aliyunEncode(key)}=${_aliyunEncode(params[key]!)}').join('&');
  final toSign = 'GET&${_aliyunEncode('/')}&${_aliyunEncode(canonical)}';
  final mac = Hmac(sha1, utf8.encode('$secret&')).convert(utf8.encode(toSign));
  return base64Encode(mac.bytes);
}

String _aliyunEncode(String value) {
  return Uri.encodeComponent(value).replaceAll('+', '%20').replaceAll('*', '%2A').replaceAll('%7E', '~');
}

List<int> _hmac(List<int> key, String message) => Hmac(sha256, key).convert(utf8.encode(message)).bytes;

String _hex(List<int> bytes) => bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

String normalizeOpenAiBase(String raw) {
  var base = raw.trim();
  while (base.endsWith('/')) {
    base = base.substring(0, base.length - 1);
  }
  if (!base.endsWith('/v1')) base = '$base/v1';
  return base;
}

List<String> openAiModelIds(Object? json) {
  if (json is! Map) return const [];
  final data = json['data'];
  if (data is! List) return const [];
  final ids = <String>[];
  for (final item in data) {
    if (item is! Map) continue;
    final id = '${item['id'] ?? ''}'.trim();
    if (id.isEmpty || ids.contains(id)) continue;
    ids.add(id);
  }
  return ids;
}

List<String> matchingModelIds(List<String> ids, String query) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return ids;
  return [for (final id in ids) if (id.toLowerCase().contains(needle)) id];
}

String? openAiReply(Object? json) {
  if (json is! Map) return null;
  final choices = json['choices'];
  if (choices is! List || choices.isEmpty || choices.first is! Map) return null;
  final choice = choices.first as Map;
  final message = choice['message'];
  if (message is Map) {
    for (final key in ['content', 'reasoning_content']) {
      final text = '${message[key] ?? ''}'.trim();
      if (text.isNotEmpty) return text;
    }
  }
  final text = '${choice['text'] ?? ''}'.trim();
  return text.isEmpty ? null : text;
}

String openAiFailure(int status, String body) {
  try {
    final json = jsonDecode(body);
    if (json is Map) {
      final error = json['error'];
      if (error is Map) {
        final message = '${error['message'] ?? ''}'.trim();
        if (message.isNotEmpty) return message;
      }
      final message = '${json['message'] ?? ''}'.trim();
      if (message.isNotEmpty) return message;
    }
  } catch (_) {}
  final snippet = body.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (snippet.isEmpty) return 'HTTP $status';
  final clipped = snippet.length > 160 ? snippet.substring(0, 160) : snippet;
  return 'HTTP $status $clipped';
}

String _utcDate(int seconds) {
  final date = DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
  String two(int value) => value.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)}';
}
