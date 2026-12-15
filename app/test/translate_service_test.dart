import 'dart:async';
import 'dart:convert';

import 'package:ai_news_reader/core/settings.dart';
import 'package:ai_news_reader/services/translate_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:news_core/news_core.dart';

void main() {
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
          return Future.value(
            http.Response.bytes(utf8.encode('[[["第一段","source"]]]'), 200),
          );
        }),
      ),
    );
    addTearDown(service.close);

    const article = 'OpenAI released a new model today for long documents.\n\n'
        'Google published research about software agents this week.';
    final sw = Stopwatch()..start();
    final translated = await service
        .translateToZh(article, const AppSettings())
        .timeout(const Duration(milliseconds: 400));

    expect(translated, '第一段\n\n第一段');
    expect(sw.elapsedMilliseconds, lessThan(400));
    expect(hosts.where((host) => host == 'transmart.qq.com'), hasLength(1));
    expect(hosts.where((host) => host == 'translate.googleapis.com'), hasLength(2));
  });
}
