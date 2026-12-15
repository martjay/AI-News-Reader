import 'package:ai_news_reader/core/feed_filter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:news_core/news_core.dart';

void main() {
  test('first launch uses catalog defaults when nothing is stored', () {
    expect(
      resolveEnabledSourceIds(
        enabledSources: const [],
        seenSourceIds: const [],
        catalogEnabledIds: const ['aihot', 'qbit'],
      ),
      {'aihot', 'qbit'},
    );
  });

  test('returning users who disabled every source see an empty set', () {
    expect(
      resolveEnabledSourceIds(
        enabledSources: const [],
        seenSourceIds: const ['aihot'],
        catalogEnabledIds: const ['aihot', 'qbit'],
      ),
      isEmpty,
    );
  });

  test('explicit enabled sources win', () {
    expect(
      resolveEnabledSourceIds(
        enabledSources: const ['openai'],
        seenSourceIds: const ['aihot', 'openai'],
        catalogEnabledIds: const ['aihot', 'qbit'],
      ),
      {'openai'},
    );
  });

  test('toggling off one default source does not disable the rest', () {
    expect(
      applySourceEnabled(
        enabledSources: const [],
        seenSourceIds: const [],
        catalogEnabledIds: const ['aihot', 'qbit', 'openai'],
        id: 'openai',
        on: false,
      ),
      ['aihot', 'qbit'],
    );
  });

  test('unseen default sources are enabled for returning users', () {
    final adopted = adoptUnseenSources(
      enabledSources: const ['aihot'],
      seenSourceIds: const ['aihot'],
      sources: [
        _source('aihot'),
        _source('openai'),
        _source('zhihu', board: true),
        _source('hidden', enabled: false),
      ],
    );
    expect(adopted.seen, ['aihot', 'openai', 'zhihu', 'hidden']);
    expect(adopted.enabled, ['aihot', 'openai']);
  });

  test('sources the user already saw stay disabled', () {
    final adopted = adoptUnseenSources(
      enabledSources: const ['aihot'],
      seenSourceIds: const ['aihot', 'openai'],
      sources: [
        _source('aihot'),
        _source('openai'),
      ],
    );
    expect(adopted.enabled, ['aihot']);
    expect(adopted.seen, ['aihot', 'openai']);
  });

  test('turning every source off is unchanged when nothing new appears', () {
    final adopted = adoptUnseenSources(
      enabledSources: const [],
      seenSourceIds: const ['aihot'],
      sources: [_source('aihot')],
    );
    expect(adopted.enabled, isEmpty);
  });

  test('toggling on a source starts from catalog defaults', () {
    expect(
      applySourceEnabled(
        enabledSources: const [],
        seenSourceIds: const [],
        catalogEnabledIds: const ['aihot'],
        id: 'qbit',
        on: true,
      ),
      ['aihot', 'qbit'],
    );
  });

  test('a failed probe turns that source off and an empty feed stays on', () {
    final plan = planSourceCheck(
      enabled: {'aihot', 'qbit', 'openai'},
      results: [
        _result('aihot', 'ok'),
        _result('qbit', 'error'),
        _result('openai', 'empty'),
        _result('ignored', 'error'),
      ],
    );
    expect(plan.outage, isFalse);
    expect(plan.deactivate, ['qbit']);
  });

  test('every probe failing is an outage and turns nothing off', () {
    final plan = planSourceCheck(
      enabled: {'aihot', 'qbit'},
      results: [_result('aihot', 'error'), _result('qbit', 'error')],
    );
    expect(plan.outage, isTrue);
    expect(plan.deactivate, isEmpty);
  });

  test('an inconclusive source is not turned off', () {
    final plan = planSourceCheck(
      enabled: {'aihot', 'overseas'},
      results: [_result('aihot', 'ok'), _result('overseas', 'error')],
      inconclusive: {'overseas'},
    );
    expect(plan.deactivate, isEmpty);
    expect(plan.outage, isFalse);
    expect(plan.unchecked, 1);
  });

  test('turning sources off is idempotent and records them as seen', () {
    final once = disableSourceIds(
      enabledSources: const ['aihot', 'qbit'],
      seenSourceIds: const ['aihot', 'qbit'],
      catalogEnabledIds: const ['aihot', 'qbit'],
      turnOff: const ['qbit'],
    );
    final twice = disableSourceIds(
      enabledSources: once.enabled,
      seenSourceIds: once.seen,
      catalogEnabledIds: const ['aihot', 'qbit'],
      turnOff: const ['qbit'],
    );
    expect(once.enabled, ['aihot']);
    expect(twice.enabled, ['aihot']);
    expect(twice.seen, contains('qbit'));
    final adopted = adoptUnseenSources(
      enabledSources: twice.enabled,
      seenSourceIds: twice.seen,
      sources: [_source('qbit'), _source('fresh')],
    );
    expect(adopted.enabled.contains('qbit'), isFalse);
    expect(adopted.enabled.contains('fresh'), isTrue);
  });
}

SourceFetchResult _result(String id, String status) {
  return SourceFetchResult(sourceId: id, status: status, updatedAt: DateTime.utc(2026, 12, 12));
}

SourceDef _source(String id, {bool enabled = true, bool board = false}) {
  return SourceDef(
    id: id,
    name: id,
    nameEn: id,
    category: SourceCategory.china,
    access: SourceAccess.direct,
    type: SourceType.rss,
    url: 'https://example.com/$id',
    home: 'https://example.com/$id',
    intervalMinutes: 30,
    enabled: enabled,
    board: board,
  );
}
