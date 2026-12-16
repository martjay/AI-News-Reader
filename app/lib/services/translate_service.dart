import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:news_core/news_core.dart';

import '../core/settings.dart';
import '../core/translate_providers.dart';
import '../core/translate_quota.dart';

String briefTranslateFailure(Object error) {
  var text = error is TranslateException ? '${error.cause}' : '$error';
  text = text.replaceFirst(RegExp(r'^Exception: '), '').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.contains('timed out') || text.contains('SocketException') || text.contains('HandshakeException')) {
    final host = RegExp(r'host: ([^,\s]+)').firstMatch(text)?.group(1);
    return host == null ? '连接超时' : '连接超时：$host';
  }
  if (text.length > 160) text = text.substring(0, 160);
  return text;
}

class TranslateException implements Exception {
  TranslateException(this.backend, this.cause, {this.previous = const []});

  final String backend;
  final Object cause;
  final List<Object> previous;

  @override
  String toString() => 'TranslateException($backend: $cause)';
}

class TranslateService {
  TranslateService({FetchClient? client, FetchClient? slowClient, Duration timeout = const Duration(seconds: 8)})
      : _client = client ??
            FetchClient(timeout: timeout, connectionTimeout: const Duration(seconds: 4)),
        _slow = slowClient ??
            client ??
            FetchClient(timeout: const Duration(seconds: 60), connectionTimeout: const Duration(seconds: 8));

  final FetchClient _client;
  final FetchClient _slow;
  final Set<String> _unreachable = {};

  Future<String> translateToZh(
    String text,
    AppSettings settings, {
    FutureOr<void> Function(String partial)? onPartial,
  }) async {
    final raw = text.trim();
    if (raw.isEmpty) return raw;
    final blocks = readerBlocks(raw);
    if (blocks.isEmpty) {
      if (isPrimarilyChinese(raw) || !hasTranslatableLatin(raw)) return raw;
      final out = await _translateChunk(_fit(raw, _charLimit(settings)), settings);
      await onPartial?.call(out);
      return out;
    }

    final pieces = <String>[];
    final segments = <String>[];
    final fills = <_Fill>[];
    for (final block in blocks) {
      if (block.kind == ReaderBlockKind.video && block.videoUrl != null) {
        pieces.add(readerVideoLine(ReaderVideoRef(videoUrl: block.videoUrl!, posterUrl: block.imageUrl)));
        continue;
      }
      if (block.kind == ReaderBlockKind.image && block.imageUrl != null) {
        pieces.add('![image](${block.imageUrl})');
        continue;
      }
      if (block.kind == ReaderBlockKind.code) {
        pieces.add('```\n${block.plain}\n```');
        continue;
      }
      if (block.kind == ReaderBlockKind.table && block.rows != null) {
        final rows = [for (final row in block.rows!) [...row]];
        final cells = <_Cell>[];
        for (final row in rows) {
          for (var c = 0; c < row.length; c++) {
            final cell = row[c];
            if (!_shouldTranslate(cell)) {
              cells.add(_Cell.fixed(cell));
              continue;
            }
            final parts = _chunks(cell, _charLimit(settings));
            cells.add(_Cell.pending(segments.length, parts.length));
            segments.addAll(parts);
          }
        }
        pieces.add(_markdownTable(rows));
        fills.add(_Fill(pieces.length - 1, rows, cells));
        continue;
      }
      if (!_shouldTranslate(block.plain)) {
        pieces.add(_marked(block, links: true));
        continue;
      }
      final parts = _chunks(readerInlineMarkdown(block), _charLimit(settings));
      pieces.add(_marked(block, links: true));
      fills.add(_Fill.text(pieces.length - 1, block, segments.length, parts.length));
      segments.addAll(parts);
    }

    final translated = <String>[];
    if (segments.isEmpty) {
      final out = _compose(pieces, fills, translated);
      await onPartial?.call(out);
      return out;
    }
    final groups = _pack(segments, _charLimit(settings), maxItems: _paragraphBatch(settings));
    for (final group in groups) {
      translated.addAll(await _translateGroup(group, settings));
      await onPartial?.call(_compose(pieces, fills, translated));
    }
    return _compose(pieces, fills, translated);
  }

  /// Several short strings, such as headlines, go out in one request.
  Future<List<String>> translateLines(List<String> lines, AppSettings settings) async {
    if (lines.isEmpty) return const [];
    final groups = _pack(lines, _charLimit(settings), maxItems: _paragraphBatch(settings));
    final out = <String>[];
    for (final group in groups) {
      final translated = await _translateGroup(group, settings);
      if (translated.length != group.length) {
        throw TranslateException('none', 'batch');
      }
      out.addAll(translated);
    }
    return out;
  }

  Future<List<String>> _translateGroup(List<String> group, AppSettings settings) async {
    if (group.isEmpty) return const [];
    if (group.length == 1) {
      try {
        return [_cleanPart(await _translateChunk(group.first, settings), group.first)];
      } on TranslateException catch (error) {
        if (error.backend != 'length' || group.first.length < 80) rethrow;
        final mid = group.first.length ~/ 2;
        final parts = [
          group.first.substring(0, mid).trim(),
          group.first.substring(mid).trim(),
        ].where((part) => part.isNotEmpty).toList();
        final translated = await _translateGroup(parts, settings);
        return [translated.join(' ')];
      }
    }
    try {
      final raw = await _translateChunk(_packMarked(group), settings);
      final parts = _unpackMarked(raw, group.length);
      if (parts != null) {
        return [for (var i = 0; i < parts.length; i++) _cleanPart(parts[i], group[i])];
      }
    } on TranslateException catch (error) {
      final text = '${error.cause}';
      if (text.contains('429') || text.contains('额度') || text.contains('quota')) rethrow;
      debugPrint('batched translate failed, splitting ${group.length}: $error');
    } catch (e, st) {
      debugPrint('batched translate failed, splitting ${group.length}: ${e.runtimeType}\n$st');
    }
    final mid = group.length ~/ 2;
    return [
      ...await _translateGroup(group.sublist(0, mid), settings),
      ...await _translateGroup(group.sublist(mid), settings),
    ];
  }

  Future<String> _translateChunk(String clipped, AppSettings settings) async {
    final text = clipped.trim();
    if (text.isEmpty) return text;
    if (!hasTranslatableLatin(text) && isPrimarilyChinese(text)) return text;
    final route = translateRoute(settings.providers);
    if (route.isEmpty) throw TranslateException('none', 'no provider');
    final failures = <String>[];
    var tooLong = 0;
    for (final provider in route) {
      if (text.length > provider.charLimit) {
        tooLong++;
        continue;
      }
      if (_unreachable.contains(provider.id)) continue;
      final ledger = await TranslateLedger.read();
      final blocked = ledger.blockReason(provider, text.length, chinese: settings.isZh);
      if (blocked != null) {
        failures.add('${provider.kind}: $blocked');
        continue;
      }
      try {
        final out = await _callProvider(provider, text);
        await TranslateLedger.record(provider.id, text.length);
        return out;
      } catch (e, st) {
        final failure = briefTranslateFailure(e);
        if (_transportDown(e)) _unreachable.add(provider.id);
        if (translationBillingHalt(provider.kind, failure)) {
          await TranslateLedger.pause(provider.id, failure);
        }
        failures.add('${provider.kind}: $failure');
        final brief = _transportDown(e);
        debugPrint(brief ? 'translate ${provider.kind} failed: $e' : 'translate ${provider.kind} failed: ${e.runtimeType}\n$st');
      }
    }
    if (tooLong == route.length) throw TranslateException('length', text.length);
    throw TranslateException('none', failures.isEmpty ? 'failed' : failures.join('；'));
  }

  Future<String> _callProvider(TranslateProvider provider, String text) {
    return switch (provider.kind) {
      'transmart' => _viaTransmart(text),
      'microsoft' => _viaMicrosoft(text),
      'mymemory' => _viaMyMemory(text),
      'google' => _viaGoogle(text),
      'baidu' => _viaBaidu(provider, text),
      'youdao' => _viaYoudao(provider, text),
      'caiyun' => _viaCaiyun(provider, text),
      'deepl' => _viaDeepL(provider, text),
      'tencent' => _viaTencent(provider, text),
      'aliyun' => _viaAliyun(provider, text),
      'openai' => _viaOpenAi(provider, text),
      _ => Future<String>.error(TranslateException(provider.kind, 'unknown provider')),
    };
  }

  Future<String> _viaTransmart(String text) async {
    final json = await _client.postJson(
      'https://transmart.qq.com/api/imt',
      {
        'header': {
          'fn': 'auto_translation',
          'client_key': 'browser-chrome-130.0.0-windows',
        },
        'type': 'plain',
        'model_category': 'normal',
        'source': {
          'lang': 'en',
          'text_list': [text],
        },
        'target': {'lang': 'zh'},
      },
    ) as Map;
    final list = json['auto_translation'] as List? ?? const [];
    final out = list.map((e) => '$e'.trim()).where((e) => e.isNotEmpty).join('\n').trim();
    if (out.isEmpty) throw Exception('Transmart empty');
    return out;
  }

  Future<String> _viaGoogle(String text) async {
    final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
      'client': 'gtx',
      'sl': 'auto',
      'tl': 'zh-CN',
      'dt': 't',
      'q': text,
    });
    final json = await _client.getJson(uri.toString());
    if (json is! List || json.isEmpty || json.first is! List) {
      throw Exception('Google empty');
    }
    final buf = StringBuffer();
    for (final row in json.first as List) {
      if (row is! List || row.isEmpty || row.first == null) continue;
      final piece = '${row.first}';
      buf.write(piece);
      final source = row.length > 1 ? '${row[1]}' : '';
      if (source.endsWith('\n') && !piece.endsWith('\n')) buf.writeln();
    }
    final out = buf.toString().trim();
    if (out.isEmpty) throw Exception('Google empty');
    return out;
  }

  Future<String> _viaMyMemory(String text) async {
    final uri = Uri.https('api.mymemory.translated.net', '/get', {
      'q': text,
      'langpair': 'en|zh-CN',
    });
    final response = await _client.sendGet(uri.toString());
    final json = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    if (json is! Map) throw Exception('MyMemory empty');
    final details = '${json['responseDetails'] ?? ''} ${((json['responseData'] as Map?)?['translatedText'] ?? '')}';
    if (response.statusCode == 429 || details.contains('USED ALL AVAILABLE FREE') || details.contains('MYMEMORY WARNING')) {
      throw Exception('MyMemory 今日免费额度已用完');
    }
    final out = ((json['responseData'] as Map?)?['translatedText'] as String?)?.trim() ?? '';
    if (out.isEmpty) throw Exception('MyMemory HTTP ${response.statusCode}');
    return out;
  }

  Future<String> translateSample(TranslateProvider provider) async {
    try {
      return await _callProvider(provider, 'hello');
    } catch (e) {
      final failure = briefTranslateFailure(e);
      if (provider.id != 'probe' && translationBillingHalt(provider.kind, failure)) {
        await TranslateLedger.pause(provider.id, failure);
      }
      rethrow;
    }
  }

  Future<String> _viaMicrosoft(String text) async {
    final response = await _client.sendPost(
      'https://edge.microsoft.com/translate/translatetext?from=&to=zh-Hans&isEnterpriseClient=false',
      [text],
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final body = utf8.decode(response.bodyBytes, allowMalformed: true).replaceAll(RegExp(r'\s+'), ' ').trim();
      final brief = body.length > 120 ? body.substring(0, 120) : body;
      throw Exception(brief.isEmpty ? 'Microsoft HTTP ${response.statusCode}' : 'Microsoft HTTP ${response.statusCode} $brief');
    }
    return microsoftText(jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true)));
  }

  Future<String> _viaBaidu(TranslateProvider provider, String text) async {
    final appId = provider.appId.trim();
    Object? last;
    for (final apiKey in provider.filledKeys) {
      try {
        return await _baiduJson(
          {
            'appid': appId,
            'from': 'auto',
            'to': 'zh',
            'q': text,
          },
          headers: {'Authorization': 'Bearer $apiKey'},
        );
      } catch (e) {
        last = e;
      }
    }
    final secret = provider.token.trim();
    if (secret.isNotEmpty) {
      final salt = Random().nextInt(1 << 30);
      final signed = {
        'appid': appId,
        'from': 'auto',
        'to': 'zh',
        'q': text,
        'salt': salt,
        'sign': baiduSign(appId, text, '$salt', secret),
      };
      try {
        return await _baiduJson(signed);
      } catch (e) {
        last = e;
      }
      try {
        final response = await _client.postForm(
          'https://fanyi-api.baidu.com/api/trans/vip/translate',
          {
            'q': text,
            'from': 'auto',
            'to': 'zh',
            'appid': appId,
            'salt': '$salt',
            'sign': baiduSign(appId, text, '$salt', secret),
          },
        );
        return baiduText(jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true)));
      } catch (e) {
        last = e;
      }
    }
    throw last ?? Exception('Baidu empty');
  }

  Future<String> _baiduJson(Map<String, Object> body, {Map<String, String>? headers}) async {
    final response = await _client.sendPost(
      'https://fanyi-api.baidu.com/ait/api/aiTextTranslate',
      body,
      headers: headers,
    );
    return baiduText(jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true)));
  }

  Future<String> _viaYoudao(TranslateProvider provider, String text) async {
    Object? last;
    for (final secret in provider.filledKeys) {
      try {
        final salt = Random().nextInt(1 << 30).toString();
        final curtime = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
        final appKey = provider.appId.trim();
        final response = await _client.postForm(
          'https://openapi.youdao.com/api',
          {
            'q': text,
            'from': 'auto',
            'to': 'zh-CHS',
            'appKey': appKey,
            'salt': salt,
            'sign': youdaoSign(appKey, text, salt, curtime, secret),
            'signType': 'v3',
            'curtime': curtime,
          },
        );
        final json = jsonDecode(utf8.decode(response.bodyBytes));
        if (json is! Map || '${json['errorCode']}' != '0') throw Exception('Youdao ${json is Map ? json['errorCode'] : 'empty'}');
        final rows = json['translation'] as List? ?? const [];
        final out = rows.map((row) => '$row'.trim()).where((row) => row.isNotEmpty).join('\n');
        if (out.isEmpty) throw Exception('Youdao empty');
        return out;
      } catch (e) {
        last = e;
      }
    }
    throw last ?? Exception('Youdao empty');
  }

  Future<String> _viaCaiyun(TranslateProvider provider, String text) async {
    Object? last;
    for (final token in provider.filledKeys) {
      try {
        final json = await _client.postJson(
          'https://api.interpreter.caiyunai.com/v1/translator',
          {
            'source': [text],
            'trans_type': 'auto2zh',
            'request_id': 'news',
            'detect': true,
          },
          headers: {'X-Authorization': 'token $token'},
        );
        return caiyunText(json);
      } catch (e) {
        last = e;
      }
    }
    throw last ?? Exception('Caiyun empty');
  }

  Future<String> _viaDeepL(TranslateProvider provider, String text) async {
    final base = deeplEndpoint(provider.baseUrl);
    Object? last;
    for (final key in provider.filledKeys) {
      try {
        final json = await _client.postJson(
          base,
          {
            'text': [text],
            'target_lang': 'ZH',
          },
          headers: {'Authorization': 'DeepL-Auth-Key $key'},
        ) as Map;
        final rows = json['translations'] as List? ?? const [];
        final out = rows.map((row) => row is Map ? '${row['text'] ?? ''}'.trim() : '').where((row) => row.isNotEmpty).join('\n');
        if (out.isEmpty) throw Exception('DeepL empty');
        return out;
      } catch (e) {
        last = e;
      }
    }
    throw last ?? Exception('DeepL empty');
  }

  Future<String> _viaTencent(TranslateProvider provider, String text) async {
    final body = {
      'SourceText': text,
      'Source': 'auto',
      'Target': 'zh',
      'ProjectId': 0,
    };
    final payload = jsonEncode(body);
    Object? last;
    for (final secret in provider.filledKeys) {
      try {
        final timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        final json = await _client.postJson(
          'https://tmt.tencentcloudapi.com',
          body,
          headers: {
            'Authorization': tencentAuthorization(
              secretId: provider.appId.trim(),
              secretKey: secret,
              payload: payload,
              timestamp: timestamp,
            ),
            'Content-Type': 'application/json; charset=utf-8',
            'Host': 'tmt.tencentcloudapi.com',
            'X-TC-Action': 'TextTranslate',
            'X-TC-Timestamp': '$timestamp',
            'X-TC-Version': '2018-03-21',
            'X-TC-Region': 'ap-guangzhou',
          },
        ) as Map;
        final response = json['Response'] as Map? ?? const {};
        if (response['Error'] != null) throw Exception('Tencent ${response['Error']}');
        final out = '${response['TargetText'] ?? ''}'.trim();
        if (out.isEmpty) throw Exception('Tencent empty');
        return out;
      } catch (e) {
        last = e;
      }
    }
    throw last ?? Exception('Tencent empty');
  }

  Future<String> _viaAliyun(TranslateProvider provider, String text) async {
    Object? last;
    for (final secret in provider.filledKeys) {
      try {
        final timestamp = aliyunTimestamp(DateTime.now());
        final params = <String, String>{
          'AccessKeyId': provider.appId.trim(),
          'Action': 'TranslateGeneral',
          'Format': 'JSON',
          'FormatType': 'text',
          'RegionId': 'cn-hangzhou',
          'Scene': 'general',
          'SignatureMethod': 'HMAC-SHA1',
          'SignatureNonce': Random().nextInt(1 << 30).toString(),
          'SignatureVersion': '1.0',
          'SourceLanguage': 'auto',
          'SourceText': text,
          'TargetLanguage': 'zh',
          'Timestamp': timestamp,
          'Version': '2018-10-12',
        };
        final query = aliyunSignedQuery(secret: secret, params: params);
        final response = await _client.sendGet('https://mt.cn-hangzhou.aliyuncs.com/?$query');
        final json = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
        if (json is! Map) throw Exception('Aliyun empty');
        final data = json['Data'] as Map?;
        final out = '${data?['Translated'] ?? ''}'.trim();
        if (out.isEmpty) throw Exception('Aliyun ${json['Code'] ?? ''} ${json['Message'] ?? 'empty'}'.trim());
        return out;
      } catch (e) {
        last = e;
      }
    }
    throw last ?? Exception('Aliyun empty');
  }

  Future<String> _viaOpenAi(TranslateProvider provider, String text) async {
    final base = normalizeOpenAiBase(provider.baseUrl);
    Object? last;
    for (final model in provider.filledModels) {
      for (final key in provider.filledKeys) {
        try {
          final json = await _slow.postJson(
            '$base/chat/completions',
            {
              'model': model,
              'temperature': 0.2,
              'messages': [
                {
                  'role': 'user',
                  'content': '把下面的文本翻译成简体中文，不要额外解释。保留行首的 [数字] 标记，保留 Markdown 链接中的网址，只翻译链接里的可见文字。不要合并段落，也不要漏掉任何一段。\n\n$text',
                },
              ],
            },
            headers: {'Authorization': 'Bearer $key'},
          ) as Map;
          final content = (((json['choices'] as List?)?.first as Map?)?['message'] as Map?)?['content'] as String?;
          final out = content?.trim() ?? '';
          if (out.isEmpty) throw Exception('OpenAI empty');
          return out;
        } catch (e) {
          last = e;
        }
      }
    }
    throw last ?? Exception('OpenAI empty');
  }

  bool _transportDown(Object error) {
    return error is TimeoutException ||
        error is SocketException ||
        error is HandshakeException ||
        error is http.ClientException ||
        '$error'.contains('SocketException') ||
        '$error'.contains('HandshakeException');
  }

  void close() {
    _client.close();
    if (!identical(_slow, _client)) _slow.close();
  }

  int _charLimit(AppSettings settings) {
    final route = translateRoute(settings.providers);
    if (route.isEmpty) return 4000;
    return route.first.charLimit;
  }

  /// OpenAI-compatible calls are slow, so each request stays within about four paragraphs.
  int _paragraphBatch(AppSettings settings) {
    final route = translateRoute(settings.providers);
    if (route.isEmpty || route.first.kind != 'openai') return 0;
    return 4;
  }
}

String _compose(List<String> pieces, List<_Fill> fills, List<String> translated) {
  final next = [...pieces];
  for (final fill in fills) {
    if (_fillReady(fill, translated.length)) next[fill.index] = fill.apply(translated);
  }
  return wellFormed(next.where((piece) => piece.trim().isNotEmpty).join('\n\n').trim());
}

bool _fillReady(_Fill fill, int done) {
  if (fill.rows != null) {
    for (final cell in fill.cells) {
      if (cell.pending && cell.index + cell.count > done) return false;
    }
    return true;
  }
  return fill.start + fill.count <= done;
}

final _marker = RegExp(r'(?:^|\n)\s*[\[【［]\s*(\d+)\s*[\]】］]\s*');

String _fit(String text, int limit) {
  final chunks = _chunks(text, limit);
  return chunks.isEmpty ? text : chunks.first;
}

bool _shouldTranslate(String text) {
  final value = text.trim();
  if (value.isEmpty || isPrimarilyChinese(value)) return false;
  if (RegExp(r'^https?://\S+$').hasMatch(value)) return false;
  final latin = RegExp(r'[A-Za-z]').allMatches(value).length;
  if (latin == 0) return false;
  return true;
}

String _marked(ReaderBlock block, {bool links = false}) {
  final plain = (links ? readerInlineMarkdown(block) : block.plain).trim();
  if (block.kind == ReaderBlockKind.heading && block.headingLevel > 0) {
    return '${'#' * block.headingLevel} $plain';
  }
  if (block.kind == ReaderBlockKind.bullet) return '- $plain';
  if (block.kind == ReaderBlockKind.quote) return '> $plain';
  return plain;
}

List<String> _chunks(String text, int limit) {
  final value = text.trim();
  if (value.isEmpty) return const [];
  if (value.length <= limit) return [value];
  final out = <String>[];
  var rest = value;
  while (rest.length > limit) {
    var end = limit;
    final unit = rest.codeUnitAt(end - 1);
    if (unit >= 0xD800 && unit <= 0xDBFF) end -= 1;
    final link = _linkCrossing(rest, end);
    if (link != null) end = link;
    if (end <= 0) break;
    final window = rest.substring(0, end);
    final breaks = RegExp(r'[.!?。！？](?=\s|$)').allMatches(window).toList();
    final at = breaks.isEmpty ? end : breaks.last.end;
    final piece = rest.substring(0, at).trim();
    if (piece.isEmpty) break;
    out.add(piece);
    rest = rest.substring(at).trim();
  }
  if (rest.isNotEmpty) out.add(rest);
  return out;
}

List<List<String>> _pack(List<String> segments, int limit, {int maxItems = 0}) {
  final groups = <List<String>>[];
  var current = <String>[];
  var size = 0;
  for (final segment in segments) {
    final cost = segment.length + 8;
    final full = current.isNotEmpty && (size + cost > limit || (maxItems > 0 && current.length >= maxItems));
    if (full) {
      groups.add(current);
      current = [];
      size = 0;
    }
    current.add(segment);
    size += cost;
  }
  if (current.isNotEmpty) groups.add(current);
  return groups;
}

String _packMarked(List<String> group) {
  final buf = StringBuffer();
  for (var i = 0; i < group.length; i++) {
    if (i > 0) buf.writeln();
    buf.write('[${i + 1}] ${group[i]}');
  }
  return buf.toString();
}

List<String>? _unpackMarked(String translated, int count) {
  final matches = _marker.allMatches(translated).toList();
  if (matches.length != count) return null;
  final parts = <String>[];
  for (var i = 0; i < matches.length; i++) {
    if (matches[i].group(1) != '${i + 1}') return null;
    final start = matches[i].end;
    final end = i + 1 < matches.length ? matches[i + 1].start : translated.length;
    final part = translated.substring(start, end).trim();
    if (part.isEmpty) return null;
    parts.add(part);
  }
  return parts;
}

final _mdLink = RegExp(r'\[([^\[\]]+?)\]\s*\((https?://[^)\s]+)\)');

int? _linkCrossing(String text, int end) {
  if (end <= 0 || end >= text.length) return null;
  for (final match in _mdLink.allMatches(text)) {
    if (match.start < end && match.end > end) {
      if (match.start >= 40) return match.start;
      if (match.end < text.length) return match.end;
    }
  }
  return null;
}

String _cleanPart(String translated, String source) {
  var out = translated.trim().replaceFirst(RegExp(r'^[\[【［]\s*\d+\s*[\]】］]\s*'), '');
  out = out.replaceAll(RegExp(r'[ \t]*\r?\n[ \t]*'), ' ').trim();
  out = _repairLinks(out, source);
  if (out.isEmpty) return source.trim();
  return out;
}

String _repairLinks(String translated, String source) {
  final wanted = [for (final match in _mdLink.allMatches(source)) match.group(2)!];
  if (wanted.isEmpty) return translated;
  var out = translated.replaceAllMapped(
    RegExp(r'\[([^\[\]]+?)\]\s*[（(]\s*(https?://[^）)\s]+)\s*[）)]'),
    (match) => '[${match.group(1)!.trim()}](${match.group(2)})',
  );
  final found = _mdLink.allMatches(out).length;
  if (found == wanted.length) {
    var index = 0;
    return out.replaceAllMapped(_mdLink, (match) {
      final url = wanted[index++];
      return '[${match.group(1)!.trim()}]($url)';
    });
  }
  return restoreReaderLinks(out, source);
}

class _Cell {
  const _Cell.fixed(this.text) : index = 0, count = 0;
  const _Cell.pending(this.index, this.count) : text = '';

  final String text;
  final int index;
  final int count;
  bool get pending => count > 0;
}

class _Fill {
  _Fill(this.index, this.rows, this.cells) : block = null, start = 0, count = 0;
  _Fill.text(this.index, this.block, this.start, this.count) : rows = null, cells = const [];

  final int index;
  final List<List<String>>? rows;
  final List<_Cell> cells;
  final ReaderBlock? block;
  final int start;
  final int count;

  String apply(List<String> translated) {
    if (rows != null) {
      var cursor = 0;
      final next = <List<String>>[];
      for (final row in rows!) {
        final line = <String>[];
        for (var c = 0; c < row.length; c++) {
          final cell = cells[cursor++];
          line.add(cell.pending ? _join(translated, cell.index, cell.count) : cell.text);
        }
        next.add(line);
      }
      return _markdownTable(next);
    }
    final source = block;
    final text = source == null
        ? _join(translated, start, count)
        : restoreReaderLinks(_join(translated, start, count), readerInlineMarkdown(source));
    if (source == null) return text;
    if (source.kind == ReaderBlockKind.heading && source.headingLevel > 0) {
      return '${'#' * source.headingLevel} $text';
    }
    if (source.kind == ReaderBlockKind.bullet) return '- $text';
    if (source.kind == ReaderBlockKind.quote) return '> $text';
    return text;
  }
}

String _join(List<String> translated, int index, int count) {
  if (count <= 0 || index < 0 || index + count > translated.length) return '';
  return translated.sublist(index, index + count).join(' ').trim();
}

String _markdownTable(List<List<String>> rows) {
  String line(List<String> cells) => '| ${cells.map((cell) => cell.replaceAll('|', r'\|')).join(' | ')} |';
  final buf = StringBuffer()
    ..writeln(line(rows.first))
    ..writeln('| ${List.filled(rows.first.length, '---').join(' | ')} |');
  for (final row in rows.skip(1)) {
    buf.writeln(line(row));
  }
  return buf.toString().trimRight();
}
