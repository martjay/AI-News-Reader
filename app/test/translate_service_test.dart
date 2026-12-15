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
}
