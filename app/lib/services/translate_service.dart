import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:news_core/news_core.dart';

import '../core/settings.dart';
import '../core/translate_providers.dart';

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
            if (!_shouldTranslate(cell, cell: true)) {
              cells.add(_Cell.fixed(cell));
              continue;
            }
            final parts = _chunks(cell, _charLimit(settings));
            cells.add(_Cell.pending(segments.length, parts.length));
            segments.addAll(parts);
          }
        }
        pieces.add('');
        fills.add(_Fill(pieces.length - 1, rows, cells));
        continue;
      }
      if (!_shouldTranslate(block.plain, cell: false)) {
        pieces.add(_marked(block, links: true));
        continue;
      }
      final parts = _chunks(block.plain, _charLimit(settings));
      pieces.add('');
      fills.add(_Fill.text(pieces.length - 1, block, segments.length, parts.length));
      segments.addAll(parts);
    }

    final translated = segments.isEmpty ? const <String>[] : await _translateSegments(segments, settings);
    for (final fill in fills) {
      pieces[fill.index] = fill.apply(translated);
    }
    final out = wellFormed(pieces.where((piece) => piece.trim().isNotEmpty).join('\n\n').trim());
    await onPartial?.call(out);
    return out;
  }

  Future<List<String>> _translateSegments(List<String> segments, AppSettings settings) async {
    final groups = _pack(segments, _charLimit(settings));
    final out = <String>[];
    for (final group in groups) {
      out.addAll(await _translateGroup(group, settings));
    }
    return out;
  }

  Future<List<String>> _translateGroup(List<String> group, AppSettings settings) async {
    if (group.isEmpty) return const [];
    if (group.length == 1) {
      try {
        return [(await _translateChunk(group.first, settings)).trim()];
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
      if (parts != null) return parts;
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
    Object? last;
    var tooLong = 0;
    for (final provider in route) {
      if (text.length > provider.charLimit) {
        tooLong++;
        continue;
      }
      try {
        return await _callProvider(provider, text);
      } catch (e, st) {
        last = e;
        final brief = e is TimeoutException || e is HandshakeException;
        debugPrint(brief ? 'translate ${provider.kind} failed: $e' : 'translate ${provider.kind} failed: ${e.runtimeType}\n$st');
      }
    }
    if (tooLong == route.length) throw TranslateException('length', text.length);
    throw last ?? TranslateException('none', 'failed');
  }

  Future<String> _callProvider(TranslateProvider provider, String text) {
    return switch (provider.kind) {
      'transmart' => _viaTransmart(text),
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
      if (row is List && row.isNotEmpty) buf.write(row.first);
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
    final json = await _client.getJson(uri.toString()) as Map;
    final out = ((json['responseData'] as Map?)?['translatedText'] as String?)?.trim() ?? '';
    if (out.isEmpty || out.contains('MYMEMORY WARNING')) throw Exception('MyMemory empty');
    return out;
  }

  Future<String> _viaBaidu(TranslateProvider provider, String text) async {
    Object? last;
    for (final secret in provider.filledKeys) {
      try {
        final salt = Random().nextInt(1 << 30).toString();
        final response = await _client.postForm(
          'https://fanyi-api.baidu.com/api/trans/vip/translate',
          {
            'q': text,
            'from': 'auto',
            'to': 'zh',
            'appid': provider.appId.trim(),
            'salt': salt,
            'sign': baiduSign(provider.appId.trim(), text, salt, secret),
          },
        );
        final json = jsonDecode(utf8.decode(response.bodyBytes));
        if (json is! Map || json['error_code'] != null) throw Exception('Baidu ${json is Map ? json['error_code'] : 'empty'}');
        final rows = json['trans_result'] as List? ?? const [];
        final out = rows.map((row) => row is Map ? '${row['dst'] ?? ''}'.trim() : '').where((row) => row.isNotEmpty).join('\n');
        if (out.isEmpty) throw Exception('Baidu empty');
        return out;
      } catch (e) {
        last = e;
      }
    }
    throw last ?? Exception('Baidu empty');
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
            'source': text,
            'trans_type': 'auto2zh',
            'request_id': 'news',
            'detect': true,
          },
          headers: {'X-Authorization': 'token $token'},
        ) as Map;
        final out = '${json['target'] ?? ''}'.trim();
        if (out.isEmpty) throw Exception('Caiyun empty');
        return out;
      } catch (e) {
        last = e;
      }
    }
    throw last ?? Exception('Caiyun empty');
  }

  Future<String> _viaDeepL(TranslateProvider provider, String text) async {
    var base = provider.baseUrl.trim();
    if (base.isEmpty) base = 'https://api-free.deepl.com';
    if (base.endsWith('/')) base = base.substring(0, base.length - 1);
    if (!base.endsWith('/v2/translate')) base = '$base/v2/translate';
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
        final timestamp = DateTime.now().toUtc().toIso8601String().split('.').first;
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
        params['Signature'] = aliyunSignature(secret: secret, params: params);
        final query = params.entries.map((entry) => '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}').join('&');
        final json = await _client.getJson('https://mt.cn-hangzhou.aliyuncs.com/?$query');
        if (json is! Map) throw Exception('Aliyun empty');
        final data = json['Data'] as Map?;
        final out = '${data?['Translated'] ?? ''}'.trim();
        if (out.isEmpty) throw Exception('Aliyun ${json['Code'] ?? 'empty'}');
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
                  'role': 'system',
                  'content': '你是中文新闻译者。把用户给出的文本译成流畅简体中文。只输出译文，不要引号、不要解释。保留产品名、模型名、序号标记原文。',
                },
                {'role': 'user', 'content': text},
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

  void close() {
    _client.close();
    if (!identical(_slow, _client)) _slow.close();
  }

  int _charLimit(AppSettings settings) {
    final route = translateRoute(settings.providers);
    if (route.isEmpty) return 4000;
    return route.first.charLimit;
  }
}

final _marker = RegExp(r'(?:^|\n)\s*[\[【［]\s*(\d+)\s*[\]】］]\s*');

String _fit(String text, int limit) {
  final chunks = _chunks(text, limit);
  return chunks.isEmpty ? text : chunks.first;
}

bool _shouldTranslate(String text, {required bool cell}) {
  final value = text.trim();
  if (value.isEmpty || isPrimarilyChinese(value)) return false;
  final latin = RegExp(r'[A-Za-z]').allMatches(value).length;
  if (latin == 0) return false;
  if (cell) return true;
  return latin >= 8;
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

List<List<String>> _pack(List<String> segments, int limit) {
  final groups = <List<String>>[];
  var current = <String>[];
  var size = 0;
  for (final segment in segments) {
    final cost = segment.length + 8;
    if (current.isNotEmpty && size + cost > limit) {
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
    parts.add(translated.substring(start, end).trim());
  }
  return parts;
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
