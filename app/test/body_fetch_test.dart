import 'package:ai_news_reader/core/article_record.dart';
import 'package:ai_news_reader/core/body_fetch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:news_core/news_core.dart';

void main() {
  test('auto-fetch runs when body and status are empty regardless of summary length', () {
    expect(shouldAutoFetchBody('', ''), isTrue);
    expect(shouldAutoFetchBody('already here', ''), isFalse);
    expect(shouldAutoFetchBody('', 'fail'), isFalse);
    expect(shouldAutoFetchBody('', 'ok'), isFalse);
    expect(shouldAutoFetchBody('旧正文没有链接', 'ok'), isTrue);
    expect(shouldAutoFetchBody('旧正文没有表格', 'ok.2'), isTrue);
    expect(shouldAutoFetchBody('新正文保留了链接', currentBodyStatus), isFalse);
  });

  test('keeps existing translation when fetched body is unchanged', () {
    const previous =
        'Full article text that is long enough to count as complete body content for the reader.';
    final stored = applyFetchedBody(
      previousBody: previous,
      previousBodyZh: '已有译文',
      fetchedText: previous,
      fetchedStatus: 'ok',
      summaryFallback: 'summary',
    );
    expect(stored.status, currentBodyStatus);
    expect(stored.bodyZh, '已有译文');
  });

  test('clears translation when fetched body changes', () {
    final stored = applyFetchedBody(
      previousBody: 'old body',
      previousBodyZh: '旧译文',
      fetchedText: List.filled(20, 'paragraph').join(' '),
      fetchedStatus: 'ok',
      summaryFallback: 'summary',
    );
    expect(stored.status, currentBodyStatus);
    expect(stored.bodyZh, isEmpty);
  });

  test('persists fail without dropping a previous body', () {
    final stored = applyFailedBody(
      previousBody: 'kept',
      previousBodyZh: '译文',
      summaryFallback: 'rss summary',
    );
    expect(stored.status, 'fail');
    expect(stored.body, 'kept');
    expect(stored.bodyZh, '译文');
  });

  test('failed fetch with empty body falls back to the summary', () {
    final stored = applyFailedBody(
      previousBody: '',
      previousBodyZh: '',
      summaryFallback: 'rss summary',
    );
    expect(stored.status, 'fail');
    expect(stored.body, 'rss summary');
  });

  test('short remote text is stored as excerpt not full text', () {
    final stored = applyFetchedBody(
      previousBody: '',
      previousBodyZh: '',
      fetchedText: 'too short',
      fetchedStatus: 'ok',
      summaryFallback: 'rss summary',
    );
    expect(stored.status, 'excerpt');
    expect(isFullBodyStatus(stored.status), isFalse);
    expect(isWeakBodyStatus(stored.status), isTrue);
  });

  test('a stale list refresh keeps a body fetched in the meantime', () {
    const full =
        'Full article text that is long enough to count as complete body content for the reader.';
    final item = NewsItem(id: 'a', sourceId: 'aihot', title: '标题', url: 'https://example.com');
    final stale = ArticleRecord(item: item, titleZh: '旧标题');
    final live = ArticleRecord(item: item, titleZh: '旧标题', body: full, bodyStatus: 'ok');
    final kept = preserveFetchedBody(stale.copyWith(titleZh: '新标题'), live);
    expect(kept.titleZh, '新标题');
    expect(kept.body, full);
    expect(kept.bodyStatus, 'ok');
    expect(hasUsableFullBody(kept.body, kept.bodyStatus), isTrue);
  });

  test('a stale list keeps an in-memory translation the database has not stored yet', () {
    final item = NewsItem(id: 'a', sourceId: 'aihot', title: 'Title', url: 'https://example.com');
    final incoming = ArticleRecord(item: item);
    final live = ArticleRecord(item: item, titleZh: '标题', summaryZh: '摘要');
    final kept = preserveFetchedBody(incoming, live);
    expect(kept.titleZh, '标题');
    expect(kept.summaryZh, '摘要');
  });

  test('body banner stays specific and does not hide a network failure', () {
    expect(bannerAfterBodyFetch(current: null, status: 'fail', selected: true), 'body');
    expect(bannerAfterBodyFetch(current: 'body', status: 'ok', selected: true), isNull);
    expect(bannerAfterBodyFetch(current: 'body', status: 'excerpt', selected: true), isNull);
    expect(bannerAfterBodyFetch(current: 'network', status: 'fail', selected: true), 'network');
    expect(bannerAfterBodyFetch(current: 'snapshot', status: 'ok', selected: true), 'snapshot');
  });

  test('failed refetch still counts a long previous body as full text', () {
    const previous =
        'Full article text that is long enough to count as complete body content for the reader.';
    expect(hasUsableFullBody(previous, 'fail'), isTrue);
    expect(hasUsableFullBody('rss only', 'fail'), isFalse);
  });
}
