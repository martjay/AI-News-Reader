import 'dart:convert';

import 'package:ai_news_reader/core/settings.dart';
import 'package:ai_news_reader/core/translate_providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:news_core/news_core.dart';

void main() {
  test('baidu sign matches the published example', () {
    expect(
      baiduSign('2015063000000001', 'apple', '1435660288', '12345678'),
      'f89f9594663708c1605f3d736d01d2d4',
    );
  });

  test('a saved key joins the route and an empty one stays out', () {
    const providers = [
      TranslateProvider(id: 'baidu', kind: 'baidu', appId: 'id', keys: ['secret']),
      TranslateProvider(id: 'openai', kind: 'openai', baseUrl: 'https://api.example.com/v1', models: ['demo']),
      TranslateProvider(id: 'google', kind: 'google', enabled: false),
      TranslateProvider(id: 'transmart', kind: 'transmart'),
    ];
    final route = translateRoute(providers);
    expect(route.map((provider) => provider.id), ['baidu', 'transmart']);
  });

  test('an old single key becomes the first OpenAI-compatible service', () {
    final settings = AppSettings.fromJson(const {
      'translationBaseUrl': 'https://api.deepseek.com/v1',
      'translationModel': 'deepseek-chat',
    });
    final migrated = settings.copyWith(
      providers: [
        legacyOpenAiProvider(key: 'sk-old', baseUrl: 'https://api.deepseek.com/v1', model: 'deepseek-chat'),
        ...settings.providers,
      ],
    );
    expect(migrated.providers.first.id, 'legacy-openai');
    expect(migrated.providers.first.ready, isTrue);
    expect(translateRoute(migrated.providers).first.kind, 'openai');
    expect(migrated.toJson()['providers'].first.containsKey('keys'), isFalse);
  });

  test('tencent authorization is stable for the same payload', () {
    const payload = '{"SourceText":"Hello","Source":"auto","Target":"zh","ProjectId":0}';
    final first = tencentAuthorization(secretId: 'id', secretKey: 'secret', payload: payload, timestamp: 1700000000);
    final second = tencentAuthorization(secretId: 'id', secretKey: 'secret', payload: payload, timestamp: 1700000000);
    expect(first, second);
    expect(first, contains('Credential=id/2023-11-14/tmt/tc3_request'));
  });

  test('openai base, model list, and reply parsing', () {
    expect(normalizeOpenAiBase('http://127.0.0.1:3425/v1/'), 'http://127.0.0.1:3425/v1');
    expect(normalizeOpenAiBase('http://127.0.0.1:3425'), 'http://127.0.0.1:3425/v1');
    expect(
      openAiModelIds({
        'data': [
          {'id': 'minimax-code/MiniMax-M3.1-Flash'},
          {'id': '  '},
          {'id': 'minimax-code/MiniMax-M3.1-Flash'},
          {'id': 'other'},
          'skip',
        ],
      }),
      ['minimax-code/MiniMax-M3.1-Flash', 'other'],
    );
    expect(matchingModelIds(const ['MiniMax-M3.1-Flash', 'deepseek-chat'], 'flash'), ['MiniMax-M3.1-Flash']);
    expect(
      openAiReply({
        'choices': [
          {'message': {'content': '  OK  '}},
        ],
      }),
      'OK',
    );
    expect(openAiFailure(401, '{"error":{"message":"invalid key"}}'), 'invalid key');
    expect(FetchClient.proxyForRequest(Uri.parse('http://127.0.0.1:3425/v1/models'), 'PROXY 127.0.0.1:7890'), 'DIRECT');
    expect(FetchClient.proxyForRequest(Uri.parse('https://transmart.qq.com/api/imt'), 'PROXY 127.0.0.1:7890'), 'DIRECT');
    expect(FetchClient.proxyForRequest(Uri.parse('https://api.deepseek.com/v1/models'), 'PROXY 127.0.0.1:7890'), 'PROXY 127.0.0.1:7890');
    final lone = 'bad${String.fromCharCode(0xD800)}url';
    expect(() => utf8.encode(wellFormed(lone)), returnsNormally);
    expect(wellFormed('ok😀'), 'ok😀');
  });
}
