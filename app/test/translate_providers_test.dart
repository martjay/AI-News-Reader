import 'dart:convert';

import 'package:ai_news_reader/core/settings.dart';
import 'package:ai_news_reader/core/translate_providers.dart';
import 'package:ai_news_reader/core/translate_quota.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:news_core/news_core.dart';

void main() {
  test('baidu accepts an API key without the developer secret', () {
    const provider = TranslateProvider(id: 'baidu', kind: 'baidu', appId: 'id', keys: ['key']);
    expect(provider.ready, isTrue);
    expect(baiduText({'trans_result': [{'dst': '苹果'}]}), '苹果');
    expect(() => baiduText({'error_code': 54001, 'error_msg': 'invalid sign'}), throwsA(isA<Exception>()));
  });

  test('an older baidu secret is not treated as an API key', () {
    final applied = applySecretMap(
      const [TranslateProvider(id: 'baidu', kind: 'baidu', appId: 'id')],
      secretMapFromJson('{"baidu":{"keys":["developer-secret"],"token":"old-api-key"}}'),
    );
    expect(applied.single.token, 'developer-secret');
    expect(applied.single.filledKeys, ['old-api-key']);
    final current = applySecretMap(
      const [TranslateProvider(id: 'baidu', kind: 'baidu', appId: 'id')],
      secretMapFromJson('{"baidu":{"keys":["api-1","api-2"],"token":"developer-secret","layout":"baidu-api-keys"}}'),
    );
    expect(current.single.filledKeys, ['api-1', 'api-2']);
    expect(current.single.token, 'developer-secret');
  });

  test('stored secrets keep a list of keys and a separate token', () {
    final secrets = secretMapFromJson('{"baidu":["secret"],"next":{"keys":["one"],"token":"api"}}');
    final applied = applySecretMap(
      const [
        TranslateProvider(id: 'baidu', kind: 'baidu', appId: 'id'),
        TranslateProvider(id: 'next', kind: 'openai', baseUrl: 'https://api.example.com/v1', models: ['demo']),
      ],
      secrets,
    );
    expect(applied.first.token, 'secret');
    expect(applied.first.filledKeys, isEmpty);
    expect(applied.last.token, 'api');
    expect(applied.last.filledKeys, ['one']);
  });

  test('aliyun query uses the documented timestamp and encoding', () {
    expect(aliyunTimestamp(DateTime.utc(2019, 1, 1, 12)), '2019-01-01T12:00:00Z');
    final query = aliyunSignedQuery(secret: 'secret', params: {'SourceText': 'a b', 'Action': 'TranslateGeneral'});
    expect(query.contains('SourceText=a%20b'), isTrue);
    expect(query.contains('SourceText=a+b'), isFalse);
    expect(query.contains('Signature='), isTrue);
    expect(deeplEndpoint('https://api-free.deepl.com/v2'), 'https://api-free.deepl.com/v2/translate');
  });

  test('each keyed translator has an application page', () {
    expect(translateApplyUrl(kind: 'baidu'), 'https://fanyi-api.baidu.com/manage/developer');
    expect(translateApplyUrl(kind: 'youdao'), contains('youdao.com'));
    expect(translateApplyUrl(kind: 'caiyun'), contains('caiyunapp.com'));
    expect(translateApplyUrl(kind: 'deepl'), contains('deepl.com'));
    expect(translateApplyUrl(kind: 'tencent'), contains('cloud.tencent.com'));
    expect(translateApplyUrl(kind: 'aliyun'), contains('aliyun.com'));
    expect(translateApplyUrl(kind: 'openai', baseUrl: 'https://api.deepseek.com/v1'), contains('platform.deepseek.com'));
    expect(translateApplyUrl(kind: 'openai', baseUrl: 'http://127.0.0.1:3425/v1'), isNull);
    expect(translateApplyUrl(kind: 'transmart'), isNull);
  });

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

  test('a monthly cap stops the next request and a new month starts over', () {
    expect(defaultMonthlyFreeChars('baidu'), 1000000);
    expect(defaultMonthlyFreeChars('aliyun'), 1000000);
    expect(defaultMonthlyFreeChars('deepl'), 500000);
    expect(defaultMonthlyFreeChars('deepl', baseUrl: 'https://api.deepl.com'), 0);
    expect(defaultMonthlyFreeChars('tencent'), 0);
    expect(defaultMonthlyFreeChars('youdao'), 0);
    expect(TranslateProvider.fromJson({'id': 'baidu', 'kind': 'baidu'}).freeChars, 1000000);
    expect(TranslateProvider.fromJson({'id': 'baidu', 'kind': 'baidu', 'freeChars': 0}).freeChars, 0);
    final ledger = TranslateLedger(now: () => DateTime(2026, 12, 15));
    const baidu = TranslateProvider(id: 'baidu', kind: 'baidu', appId: 'id', keys: ['k'], freeChars: 10);
    expect(ledger.blockReason(baidu, 4, chinese: true), isNull);
    ledger.note('baidu', 8);
    expect(ledger.blockReason(baidu, 4, chinese: true), contains('免费额度'));
    ledger.halt('baidu', 'Baidu 54004');
    expect(ledger.blockReason(baidu, 1, chinese: true), 'Baidu 54004');
    ledger.resume('baidu');
    expect(ledger.current('baidu').halted, isFalse);
    expect(ledger.current('baidu').chars, 8);
    final nextMonth = TranslateLedger(now: () => DateTime(2027, 1, 1), entries: {'baidu': ledger.current('baidu')});
    expect(nextMonth.current('baidu').chars, 0);
    expect(translationBillingHalt('baidu', 'Baidu 54004 用户余额不足'), isTrue);
    expect(translationBillingHalt('baidu', 'Baidu 54003'), isFalse);
    expect(translationBillingHalt('youdao', 'Youdao 411'), isFalse);
    expect(microsoftText([
      {'translations': [{'text': '你好'}]},
    ]), '你好');
    expect(decodeProviders(const [
      {'id': 'transmart', 'kind': 'transmart'},
    ]).map((item) => item.kind), contains('microsoft'));
  });
}
