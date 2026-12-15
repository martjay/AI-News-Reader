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
    this.token = '',
    this.models = const [],
    this.freeChars = 0,
  });

  final String id;
  final String kind;
  final bool enabled;
  final String name;
  final String baseUrl;
  final String appId;
  final List<String> keys;
  final String token;
  final List<String> models;

  /// Characters of source text this install may send this month. `0` does not cap.
  final int freeChars;

  static const defaults = [
    TranslateProvider(id: 'transmart', kind: 'transmart'),
    TranslateProvider(id: 'microsoft', kind: 'microsoft'),
    TranslateProvider(id: 'google', kind: 'google'),
    TranslateProvider(id: 'mymemory', kind: 'mymemory'),
  ];

  static const addable = ['baidu', 'youdao', 'caiyun', 'deepl', 'tencent', 'aliyun', 'openai'];

  bool get builtin => kind == 'transmart' || kind == 'microsoft' || kind == 'google' || kind == 'mymemory';

  bool get usesAppId => kind == 'baidu' || kind == 'youdao' || kind == 'tencent' || kind == 'aliyun';

  bool get usesModels => kind == 'openai';

  bool get usesBaseUrl => kind == 'openai' || kind == 'deepl';

  List<String> get filledKeys => [for (final key in keys) if (key.trim().isNotEmpty) key.trim()];

  List<String> get filledModels => [for (final model in models) if (model.trim().isNotEmpty) model.trim()];

  bool get ready {
    if (!enabled) return false;
    if (builtin) return true;
    if (usesAppId && appId.trim().isEmpty) return false;
    if (kind == 'baidu') return filledKeys.isNotEmpty || token.trim().isNotEmpty;
    if (filledKeys.isEmpty) return false;
    if (usesModels && filledModels.isEmpty) return false;
    if (kind == 'openai' && baseUrl.trim().isEmpty) return false;
    return true;
  }

  int get charLimit {
    return switch (kind) {
      'mymemory' => 480,
      'microsoft' => 4000,
      'transmart' || 'caiyun' || 'youdao' || 'aliyun' => 1800,
      'baidu' || 'tencent' => 2000,
      'openai' => 1200,
      _ => 4000,
    };
  }

  String? get applyUrl => translateApplyUrl(kind: kind, baseUrl: baseUrl);

  String label(bool chinese) {
    if (kind == 'openai') {
      if (name.trim().isNotEmpty) return name.trim();
      return chinese ? 'OpenAI 兼容' : 'OpenAI-compatible';
    }
    return switch (kind) {
      'transmart' => chinese ? '腾讯交互翻译' : 'Tencent Transmart',
      'microsoft' => chinese ? '微软翻译' : 'Microsoft Translator',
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
    String? token,
    List<String>? models,
    int? freeChars,
  }) {
    return TranslateProvider(
      id: id,
      kind: kind,
      enabled: enabled ?? this.enabled,
      name: name ?? this.name,
      baseUrl: baseUrl ?? this.baseUrl,
      appId: appId ?? this.appId,
      keys: keys ?? this.keys,
      token: token ?? this.token,
      models: models ?? this.models,
      freeChars: freeChars ?? this.freeChars,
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
        'freeChars': freeChars,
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
      freeChars: json['freeChars'] is num
          ? (json['freeChars'] as num).toInt()
          : defaultMonthlyFreeChars(json['kind'] as String? ?? '', baseUrl: json['baseUrl'] as String? ?? ''),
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

/// Published monthly free allowance. `0` means this app does not invent a cap.
/// Tencent text translation and Youdao have no fixed monthly character grant,
/// and a purchased resource pack would make a guessed cap stop too early.
int defaultMonthlyFreeChars(String kind, {String baseUrl = ''}) {
  return switch (kind) {
    'baidu' => 1000000,
    'aliyun' => 1000000,
    'deepl' => _deeplPro(baseUrl) ? 0 : 500000,
    _ => 0,
  };
}

bool _deeplPro(String baseUrl) {
  final host = Uri.tryParse(baseUrl.trim())?.host.toLowerCase() ?? '';
  return host == 'api.deepl.com';
}

class ProviderSecret {
  const ProviderSecret({this.keys = const [], this.token = '', this.layout = ''});

  final List<String> keys;
  final String token;
  final String layout;

  bool get empty => keys.isEmpty && token.trim().isEmpty;

  Map<String, Object> toJson() => {
        'keys': keys,
        'token': token.trim(),
        if (layout.isNotEmpty) 'layout': layout,
      };
}

const baiduApiKeyLayout = 'baidu-api-keys';

TranslateProvider baiduCredentials(TranslateProvider provider, ProviderSecret secret) {
  if (secret.layout == baiduApiKeyLayout) {
    return provider.copyWith(keys: secret.keys, token: secret.token);
  }
  final developerSecret = secret.keys.isEmpty ? '' : secret.keys.first.trim();
  final apiKey = secret.token.trim();
  return provider.copyWith(keys: apiKey.isEmpty ? const [] : [apiKey], token: developerSecret);
}

List<TranslateProvider> applySecretMap(List<TranslateProvider> providers, Map<String, ProviderSecret> secrets) {
  return [
    for (final provider in providers)
      if (secrets[provider.id] case final secret?)
        provider.kind == 'baidu' ? baiduCredentials(provider, secret) : provider.copyWith(keys: secret.keys, token: secret.token)
      else
        provider,
  ];
}

Map<String, ProviderSecret> secretMapFromJson(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const {};
  final decoded = jsonDecode(raw);
  if (decoded is! Map) return const {};
  final secrets = <String, ProviderSecret>{};
  for (final entry in decoded.entries) {
    final secret = _secretFromStored(entry.value);
    if (secret != null) secrets['${entry.key}'] = secret;
  }
  return secrets;
}

ProviderSecret? _secretFromStored(Object? raw) {
  if (raw is List) {
    return ProviderSecret(keys: [for (final item in raw) '$item']);
  }
  if (raw is Map) {
    final keys = raw['keys'];
    return ProviderSecret(
      keys: keys is List ? [for (final item in keys) '$item'] : const [],
      token: '${raw['token'] ?? ''}',
      layout: '${raw['layout'] ?? ''}',
    );
  }
  return null;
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

String? translateApplyUrl({required String kind, String baseUrl = ''}) {
  return switch (kind) {
    'baidu' => 'https://fanyi-api.baidu.com/manage/developer',
    'youdao' => 'https://ai.youdao.com/console/#/app-overview',
    'caiyun' => 'https://platform.caiyunapp.com/',
    'deepl' => 'https://www.deepl.com/your-account/keys',
    'tencent' => 'https://console.cloud.tencent.com/tmt',
    'aliyun' => 'https://mt.console.aliyun.com/',
    'openai' => _openAiConsole(baseUrl),
    _ => null,
  };
}

String? _openAiConsole(String baseUrl) {
  final uri = Uri.tryParse(baseUrl.trim());
  final host = uri?.host.toLowerCase() ?? '';
  if (host.isEmpty || host == 'localhost' || host == '127.0.0.1' || host == '::1') {
    return host.isEmpty ? 'https://platform.deepseek.com/api_keys' : null;
  }
  if (host.contains('deepseek')) return 'https://platform.deepseek.com/api_keys';
  if (host.contains('openai.com')) return 'https://platform.openai.com/api-keys';
  if (host.contains('moonshot')) return 'https://platform.moonshot.cn/console/api-keys';
  if (host.contains('bigmodel')) return 'https://open.bigmodel.cn/usercenter/apikeys';
  if (host.contains('siliconflow')) return 'https://cloud.siliconflow.cn/account/ak';
  if (host.contains('dashscope') || host.contains('aliyuncs.com')) {
    return 'https://bailian.console.aliyun.com/?tab=model#/api-key';
  }
  if (host.contains('googleapis.com')) return 'https://aistudio.google.com/apikey';
  final scheme = uri?.scheme == 'http' ? 'http' : 'https';
  return '$scheme://$host';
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

String aliyunTimestamp(DateTime time) {
  final utc = time.toUtc();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${utc.year}-${two(utc.month)}-${two(utc.day)}T${two(utc.hour)}:${two(utc.minute)}:${two(utc.second)}Z';
}

String aliyunCanonicalQuery(Map<String, String> params) {
  final keys = params.keys.toList()..sort();
  return keys.map((key) => '${_aliyunEncode(key)}=${_aliyunEncode(params[key]!)}').join('&');
}

String aliyunSignature({
  required String secret,
  required Map<String, String> params,
}) {
  final canonical = aliyunCanonicalQuery(params);
  final toSign = 'GET&${_aliyunEncode('/')}&${_aliyunEncode(canonical)}';
  final mac = Hmac(sha1, utf8.encode('$secret&')).convert(utf8.encode(toSign));
  return base64Encode(mac.bytes);
}

String aliyunSignedQuery({
  required String secret,
  required Map<String, String> params,
}) {
  final signature = aliyunSignature(secret: secret, params: params);
  return '${aliyunCanonicalQuery(params)}&${_aliyunEncode('Signature')}=${_aliyunEncode(signature)}';
}

String deeplEndpoint(String raw) {
  var base = raw.trim();
  if (base.isEmpty) base = 'https://api-free.deepl.com';
  while (base.endsWith('/')) {
    base = base.substring(0, base.length - 1);
  }
  if (base.endsWith('/v2/translate')) return base;
  if (base.endsWith('/v2')) base = base.substring(0, base.length - 3);
  return '$base/v2/translate';
}

String baiduText(Object? json) {
  if (json is! Map) throw Exception('Baidu empty');
  final code = json['error_code'];
  if (code != null && '$code' != '52000') {
    final message = '${json['error_msg'] ?? ''}'.trim();
    throw Exception(message.isEmpty ? 'Baidu $code' : 'Baidu $code $message');
  }
  final rows = json['trans_result'] as List? ?? const [];
  final out = rows.map((row) => row is Map ? '${row['dst'] ?? ''}'.trim() : '').where((row) => row.isNotEmpty).join('\n');
  if (out.isEmpty) throw Exception('Baidu empty');
  return out;
}

String microsoftText(Object? json) {
  if (json is! List || json.isEmpty || json.first is! Map) throw Exception('Microsoft empty');
  final translations = (json.first as Map)['translations'];
  if (translations is! List || translations.isEmpty || translations.first is! Map) {
    throw Exception('Microsoft empty');
  }
  final out = '${(translations.first as Map)['text'] ?? ''}'.trim();
  if (out.isEmpty) throw Exception('Microsoft empty');
  return out;
}

String caiyunText(Object? json) {
  if (json is! Map) throw Exception('Caiyun empty');
  final target = json['target'];
  final out = switch (target) {
    String value => value.trim(),
    List value => value.map((item) => '$item'.trim()).where((item) => item.isNotEmpty).join('\n'),
    _ => '',
  };
  if (out.isEmpty) {
    final message = '${json['message'] ?? json['error'] ?? 'empty'}'.trim();
    throw Exception('Caiyun $message');
  }
  return out;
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
