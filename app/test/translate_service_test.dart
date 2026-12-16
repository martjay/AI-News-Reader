import 'dart:async';
import 'dart:convert';

import 'package:ai_news_reader/core/settings.dart';
import 'package:ai_news_reader/core/translate_providers.dart';
import 'package:ai_news_reader/services/translate_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:news_core/news_core.dart';

void main() {
  test('a connection timeout is reported with the host', () {
    expect(
      briefTranslateFailure(
        Exception('ClientException with SocketException: HTTP connection timed out after 0:00:04.000000, host: transmart.qq.com, port: 443'),
      ),
      '连接超时：transmart.qq.com',
    );
  });

  test('shows a translation without waiting for a stalled backend', () async {
    final hosts = <String>[];
    final stalled = Completer<http.Response>();
    addTearDown(() {
      if (!stalled.isCompleted) {
        stalled.complete(
          http.Response.bytes(utf8.encode('{"auto_translation":["晚到"]}'), 200),
        );
      }
    });
    final service = TranslateService(
      client: FetchClient(
        client: MockClient((request) {
          hosts.add(request.url.host);
          if (request.url.host == 'transmart.qq.com') return stalled.future;
          if (request.url.host == 'api.mymemory.translated.net') {
            return Future.value(
              http.Response(
                '{"responseData":{"translatedText":"MYMEMORY WARNING: quota"}}',
                200,
              ),
            );
          }
          final query = request.url.queryParameters['q'] ?? '';
          final marks = RegExp(r'\[(\d+)\]').allMatches(query).map((match) => match.group(1)!).toList();
          final text = marks.length >= 2
              ? [for (final mark in marks) '[$mark] 第一段'].join('\n')
              : '第一段';
          return Future.value(
            http.Response.bytes(utf8.encode(jsonEncode([[[text, 'source']]])), 200),
          );
        }),
      ),
    );
    addTearDown(service.close);

    const article = 'OpenAI released a new model today for long documents.\n\n'
        'Google published research about software agents this week.';
    final sw = Stopwatch()..start();
    const settings = AppSettings(
      providers: [
        TranslateProvider(id: 'google', kind: 'google'),
        TranslateProvider(id: 'transmart', kind: 'transmart'),
      ],
    );
    final translated = await service
        .translateToZh(article, settings)
        .timeout(const Duration(milliseconds: 400));

    expect(translated, '第一段\n\n第一段');
    expect(sw.elapsedMilliseconds, lessThan(400));
    expect(hosts.where((host) => host == 'transmart.qq.com'), isEmpty);
    expect(hosts.where((host) => host == 'translate.googleapis.com'), hasLength(1));
  });

  test('keeps an image address and translates only the caption', () async {
    final sent = <String>[];
    final service = TranslateService(
      client: FetchClient(
        client: MockClient((request) async {
          sent.add(utf8.decode(request.bodyBytes));
          final query = request.url.queryParameters['q'] ?? utf8.decode(request.bodyBytes);
          final marks = RegExp(r'\[(\d+)\]').allMatches(query).map((match) => match.group(1)!).toList();
          final text = marks.isEmpty ? '图注' : [for (final mark in marks) '[$mark] 图注'].join('\n');
          return http.Response.bytes(utf8.encode(jsonEncode([[[text, 'source']]])), 200);
        }),
      ),
    );
    addTearDown(service.close);

    const article = '![image](https://cdn.example.com/graph.png)Figure 2a. Graph Navigation is shown.\n\n'
        'The model improved on the held-out tasks this week.';
    final translated = await service.translateToZh(article, const AppSettings());
    expect(translated, '![image](https://cdn.example.com/graph.png)\n\n图注\n\n图注');
    expect(sent.any((body) => body.contains('cdn.example.com')), isFalse);
  });

  test('translates table cells in one request and keeps numbers', () async {
    final google = <String>[];
    final service = TranslateService(
      client: FetchClient(
        client: MockClient((request) async {
          final query = request.url.queryParameters['q'] ?? '';
          if (request.url.host == 'translate.googleapis.com') google.add(query);
          final marks = RegExp(r'\[(\d+)\]').allMatches(query).map((match) => match.group(1)!).toList();
          final text = marks.isEmpty ? '单元格' : [for (final mark in marks) '[$mark] 单元格'].join('\n');
          if (request.url.host != 'translate.googleapis.com') {
            return http.Response('{}', 500);
          }
          return http.Response.bytes(utf8.encode(jsonEncode([[[text, 'source']]])), 200);
        }),
      ),
    );
    addTearDown(service.close);

    const article = '| Environment | Task | Train |\n'
        '| --- | --- | --- |\n'
        '| Exact Math | Solve a math problem exactly, without tools | 797 |';
    final translated = await service.translateToZh(article, const AppSettings());
    expect(google, hasLength(1));
    expect(translated, contains('| 单元格 | 单元格 | 单元格 |'));
    expect(translated, contains('| 单元格 | 单元格 | 797 |'));
    expect(translated, isNot(contains('Exact Math')));
  });

  test('an OpenAI-compatible article shows each batch of four paragraphs', () async {
    final batches = <int>[];
    final service = TranslateService(
      client: FetchClient(
        client: MockClient((request) async {
          String raw;
          try {
            raw = utf8.decode(request.bodyBytes, allowMalformed: true);
          } catch (error) {
            raw = 'ERR $error';
          }
          final marks = RegExp(r'\[(\d+)\]').allMatches(raw).map((match) => match.group(1)!).toList();
          batches.add(marks.length);
          final reply = [for (final mark in marks) '[$mark] part$mark'].join('\n');
          return http.Response(jsonEncode({
            'choices': [
              {'message': {'content': reply}},
            ],
          }), 200);
        }),
      ),
    );
    addTearDown(service.close);

    final article = [
      for (var i = 1; i <= 6; i++) 'Paragraph $i explains a new model release in enough English words.',
    ].join('\n\n');
    final partials = <String>[];
    final translated = await service.translateToZh(
      article,
      const AppSettings(providers: [
        TranslateProvider(
          id: 'openai',
          kind: 'openai',
          baseUrl: 'https://api.example.com/v1',
          keys: ['key'],
          models: ['demo'],
        ),
      ]),
      onPartial: partials.add,
    );
    expect(batches, [4, 2]);
    expect(partials, hasLength(2));
    expect(partials.first, contains('part1'));
    expect(partials.first, contains('Paragraph 6 explains'));
    expect(translated, contains('part4'));
    expect(translated, isNot(contains('Paragraph 6 explains')));
  });

  test('keeps every paragraph beside its source and repairs the link', () async {
    final service = TranslateService(
      client: FetchClient(
        client: MockClient((request) async {
          final raw = utf8.decode(request.bodyBytes, allowMalformed: true);
          final marks = RegExp(r'\[(\d+)\]').allMatches(raw).map((match) => match.group(1)!).toList();
          const replies = {
            '1': 'OpenAI 发布了一个模型',
            '2': '更新。',
            '3': '请阅读[公告]（https://openai.com/blog/example）了解完整变更。',
            '4': '谷歌本周发表了软件代理研究。',
          };
          final reply = [for (final mark in marks) '[$mark] ${replies[mark]}'].join('\n');
          return http.Response.bytes(utf8.encode(jsonEncode({
            'choices': [
              {'message': {'content': reply}},
            ],
          })), 200);
        }),
      ),
    );
    addTearDown(service.close);

    const article = '# OpenAI ships a model\n\n'
        'Update.\n\n'
        'Read the [announcement](https://openai.com/blog/example) for the full changelog.\n\n'
        'Google published research about software agents this week.';
    final translated = await service.translateToZh(
      article,
      const AppSettings(providers: [
        TranslateProvider(
          id: 'openai',
          kind: 'openai',
          baseUrl: 'https://api.example.com/v1',
          keys: ['key'],
          models: ['demo'],
        ),
      ]),
    );
    final source = readerBlocks(article);
    final blocks = readerBlocks(translated);
    expect(blocks, hasLength(source.length));
    expect(blocks[0].kind, ReaderBlockKind.heading);
    expect(blocks[0].plain, 'OpenAI 发布了一个模型');
    expect(blocks[1].plain, '更新。');
    expect(blocks[2].plain, contains('公告'));
    expect(blocks[2].spans.where((span) => span.href == 'https://openai.com/blog/example'), isNotEmpty);
    expect(blocks[3].plain, '谷歌本周发表了软件代理研究。');
    expect(translated, isNot(contains('Update.')));
  });

  test('an empty batch slot is translated on its own instead of shifting the rest', () async {
    var calls = 0;
    final service = TranslateService(
      client: FetchClient(
        client: MockClient((request) async {
          calls += 1;
          final raw = utf8.decode(request.bodyBytes, allowMalformed: true);
          final marks = RegExp(r'\[(\d+)\]').allMatches(raw).map((match) => match.group(1)!).toList();
          final reply = marks.length >= 2 ? '[1] first\n[2]\n' : 'solo$calls';
          return http.Response.bytes(utf8.encode(jsonEncode({
            'choices': [
              {'message': {'content': reply}},
            ],
          })), 200);
        }),
      ),
    );
    addTearDown(service.close);

    const settings = AppSettings(providers: [
      TranslateProvider(
        id: 'openai',
        kind: 'openai',
        baseUrl: 'https://api.example.com/v1',
        keys: ['key'],
        models: ['demo'],
      ),
    ]);
    final lines = await service.translateLines(
      const ['Alpha title stays first', 'Beta title stays second'],
      settings,
    );
    expect(lines, hasLength(2));
    expect(lines[0], isNot(contains('Beta')));
    expect(lines[1], isNot(contains('Alpha')));
    expect(lines[0], isNotEmpty);
    expect(lines[1], isNotEmpty);
  });

  test('headlines share one request', () async {
    final queries = <String>[];
    final service = TranslateService(
      client: FetchClient(
        client: MockClient((request) {
          final query = request.url.queryParameters['q'] ?? '';
          queries.add(query);
          final marks = RegExp(r'\[(\d+)\]').allMatches(query).map((match) => match.group(1)!).toList();
          final text = [for (final mark in marks) '[$mark] 标题$mark'].join('\n');
          return Future.value(
            http.Response.bytes(utf8.encode(jsonEncode([[[text, 'source']]])), 200),
          );
        }),
      ),
    );
    addTearDown(service.close);

    final translated = await service.translateLines(
      const ['OpenAI ships a model', 'Google ships an agent', 'Microsoft ships a tool'],
      const AppSettings(providers: [TranslateProvider(id: 'google', kind: 'google')]),
    );
    expect(queries, hasLength(1));
    expect(translated, ['标题1', '标题2', '标题3']);
  });
}
