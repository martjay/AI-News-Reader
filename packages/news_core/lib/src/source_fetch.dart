import 'package:xml/xml.dart';

import 'article_id.dart';
import 'fetch_client.dart';
import 'models.dart';
import 'newsnow_fetch.dart';

class SourceFetcher {
  SourceFetcher({FetchClient? client}) : client = client ?? FetchClient();

  final FetchClient client;

  Future<SourceFetchResult> fetch(SourceDef source, {int page = 0}) async {
    if (page > 0) return _fetchOnce(source, page: page);
    final first = await _fetchOnce(source);
    if (first.items.isNotEmpty) return first;
    return _fetchOnce(source);
  }

  Future<SourceFetchResult> _fetchOnce(SourceDef source, {int page = 0}) async {
    final started = DateTime.now();
    try {
      if (page > 0 && !sourceServesOlderPages(source.type, source.id)) {
        return SourceFetchResult(
          sourceId: source.id,
          status: 'ok',
          updatedAt: started,
          items: const [],
        );
      }
      List<NewsItem> items;
      switch (source.type) {
        case SourceType.rss:
          items = await _rss(source, page: page);
        case SourceType.sspai:
          items = await _sspai(source, page: page);
        case SourceType.juejin:
          items = await _juejin(source);
        case SourceType.hfPapers:
          items = await _hfPapers(source, page: page);
        case SourceType.kr36:
          items = await _kr36(source);
        case SourceType.hot:
          items = await fetchNewsnow(client, source, page: page);
      }
      final limit = source.id == 'aihot'
          ? aihotWindowCap
          : source.type == SourceType.hfPapers
              ? 80
              : rssOlderPageSize;
      final capped = items.take(limit).toList();
      return SourceFetchResult(
        sourceId: source.id,
        status: capped.isEmpty ? 'empty' : 'ok',
        updatedAt: started,
        items: capped,
        error: capped.isEmpty ? 'No items' : null,
      );
    } catch (e) {
      return SourceFetchResult(
        sourceId: source.id,
        status: 'error',
        updatedAt: started,
        error: e.toString(),
      );
    }
  }

  Future<List<NewsItem>> _rss(SourceDef source, {int page = 0}) async {
    if (source.id == 'aihot' && page == 0) {
      try {
        final window = await aihotWindow(client, source);
        if (window.isNotEmpty) return window;
      } catch (_) {}
    }
    if (source.id == 'jiqizhixin') {
      try {
        return await _jiqizhixin(source, page: page);
      } catch (_) {
        if (page > 0) rethrow;
      }
    }
    final urls = [
      source.url,
      if (source.fallbackUrl.trim().isNotEmpty) source.fallbackUrl.trim(),
    ];
    Object? last;
    List<NewsItem>? all;
    for (final url in urls) {
      try {
        all = await _rssFromUrl(source, url);
        break;
      } catch (e) {
        last = e;
      }
    }
    if (all == null) {
      if (page > 0) return const [];
      throw last ?? Exception('RSS failed for ${source.id}');
    }
    final slice = olderFeedSlice(all, page: page);
    if (slice.isNotEmpty || page == 0) return slice;
    // The first document is one screen. WordPress feeds keep older posts on paged=2.
    if (all.length > rssOlderPageSize) return const [];
    try {
      return await _rssFromUrl(source, rssOlderPageUrl(source.url, page));
    } catch (_) {
      return const [];
    }
  }

  Future<List<NewsItem>> _jiqizhixin(SourceDef source, {int page = 0}) async {
    final json = await client.getJson(jiqizhixinLibraryUrl(page));
    final items = jiqizhixinItemsFromJson(source.id, json);
    if (items.isEmpty) {
      if (page > 0) return const [];
      throw Exception('Empty article library for ${source.id}');
    }
    return items;
  }

  Future<List<NewsItem>> _rssFromUrl(SourceDef source, String feedUrl) async {
    final xmlText = await client.getText(feedUrl);
    final lead = xmlText.trimLeft();
    if (lead.startsWith('<!DOCTYPE') || lead.toLowerCase().startsWith('<html')) {
      throw Exception('Expected RSS, got HTML from $feedUrl');
    }
    return rssItemsFromXml(source.id, xmlText);
  }

  Future<List<NewsItem>> _sspai(SourceDef source, {int page = 0}) async {
    final paged = sspaiPageUrl(source.url, page);
    final url = paged.contains('created_at=')
        ? paged
        : '${paged}${paged.contains('?') ? '&' : '?'}created_at=${DateTime.now().millisecondsSinceEpoch}';
    final json = await client.getJson(url);
    final data = (json as Map)['data'] as List? ?? const [];
    return [
      for (final raw in data)
        makeItem(
          sourceId: source.id,
          title: (raw as Map)['title'] as String? ?? '',
          url: 'https://sspai.com/post/${raw['id']}',
          summary: (raw['summary'] as String?) ?? '',
          pubDate: raw['released_time'] != null
              ? DateTime.fromMillisecondsSinceEpoch((raw['released_time'] as num).toInt() * 1000)
              : null,
        ),
    ].where((e) => e.title.isNotEmpty).toList();
  }

  Future<List<NewsItem>> _juejin(SourceDef source) async {
    final json = await client.getJson(source.url);
    final data = (json as Map)['data'] as List? ?? const [];
    return [
      for (final raw in data)
        makeItem(
          sourceId: source.id,
          title: ((raw as Map)['content'] as Map?)?['title'] as String? ?? '',
          url: 'https://juejin.cn/post/${(raw['content'] as Map?)?['content_id']}',
        ),
    ].where((e) => e.title.isNotEmpty && e.url.contains('/post/') && !e.url.endsWith('/post/')).toList();
  }

  Future<List<NewsItem>> _kr36(SourceDef source) async {
    final json = await client.postJson(source.url, {
      'partner_id': 'wap',
      'param': {'siteId': 1, 'platformId': 2},
    });
    final list = (((json as Map)['data'] as Map?)?['hotRankList'] as List?) ?? const [];
    final items = <NewsItem>[];
    for (final raw in list) {
      final map = raw as Map;
      final id = '${map['itemId'] ?? ''}';
      final material = map['templateMaterial'] as Map? ?? const {};
      final title = '${material['widgetTitle'] ?? ''}';
      if (id.isEmpty || title.isEmpty) continue;
      final ms = map['publishTime'] ?? material['publishTime'];
      items.add(makeItem(
        sourceId: source.id,
        title: title,
        url: 'https://www.36kr.com/p/$id',
        summary: '${material['widgetContent'] ?? ''}',
        pubDate: ms is num ? DateTime.fromMillisecondsSinceEpoch(ms.toInt()) : null,
      ));
    }
    return items;
  }

  Future<List<NewsItem>> _hfPapers(SourceDef source, {int page = 0}) async {
    final json = await client.getJson(page <= 0 ? source.url : hfDailyPapersUrl(page));
    final list = json as List? ?? const [];
    final items = <NewsItem>[];
    for (final raw in list) {
      final map = raw as Map;
      final paper = map['paper'] as Map? ?? map;
      final id = '${paper['id'] ?? map['paperId'] ?? ''}';
      final title = '${paper['title'] ?? ''}';
      if (id.isEmpty || title.isEmpty) continue;
      items.add(makeItem(
        sourceId: source.id,
        title: title,
        url: 'https://huggingface.co/papers/$id',
        summary: '${paper['summary'] ?? ''}',
        pubDate: DateTime.tryParse('${map['publishedAt'] ?? paper['publishedAt'] ?? ''}'),
      ));
    }
    return items;
  }
}

const rssOlderPageSize = 40;

/// The public feed document only carries about a day. The items API keeps seven.
const aihotWindowCap = 1200;
const jiqizhixinOlderPageSize = 20;

const olderHotSourceIds = {
  'wallstreetcn-quick',
  'cls-telegraph',
  'bilibili-hot-video',
  'producthunt',
  'kaopu',
};

/// RSS documents and a few list APIs can return the next screen. A hot rank cannot.
bool sourceServesOlderPages(SourceType type, [String id = '']) =>
    type == SourceType.rss || type == SourceType.sspai || type == SourceType.hfPapers || olderHotSourceIds.contains(id);

int olderPageSizeFor({required SourceType type, required String id, required String url}) {
  if (type == SourceType.hfPapers) return 80;
  if (id == 'jiqizhixin') return jiqizhixinOlderPageSize;
  if (type == SourceType.sspai) {
    final limit = int.tryParse(Uri.parse(url).queryParameters['limit'] ?? '') ?? 30;
    if (limit < 1 || limit > rssOlderPageSize) return 30;
    return limit;
  }
  return rssOlderPageSize;
}

/// The next 0-based page, or -1 when the stored rows are not a full page.
int nextOlderPageIndex(int storedCount, int pageSize) {
  if (pageSize < 1 || storedCount <= 0) return -1;
  final page = storedCount ~/ pageSize;
  // A short first screen can still have another page on the site.
  return page < 1 ? 1 : page;
}

String rssOlderPageUrl(String url, int page) {
  final uri = Uri.parse(url);
  final index = page < 1 ? 2 : page + 1;
  return uri.replace(queryParameters: {...uri.queryParameters, 'paged': '$index'}).toString();
}

String hfDailyPapersUrl(int page, {DateTime? now}) {
  if (page <= 0) return 'https://huggingface.co/api/daily_papers';
  final day = (now ?? DateTime.now()).toUtc().subtract(Duration(days: page));
  final month = day.month.toString().padLeft(2, '0');
  final date = day.day.toString().padLeft(2, '0');
  return 'https://huggingface.co/api/daily_papers?date=${day.year}-$month-$date';
}

String jiqizhixinLibraryUrl(int page) {
  final index = page < 0 ? 1 : page + 1;
  return 'https://www.jiqizhixin.com/api/article_library/articles.json?sort=time&page=$index';
}

String sspaiPageUrl(String url, int page) {
  final uri = Uri.parse(url);
  final limit = int.tryParse(uri.queryParameters['limit'] ?? '') ?? 30;
  final size = limit < 1 ? 30 : limit;
  final index = page < 0 ? 0 : page;
  return uri.replace(queryParameters: {
    ...uri.queryParameters,
    'offset': '${size * index}',
  }).toString();
}

List<T> olderFeedSlice<T>(List<T> items, {required int page, int pageSize = rssOlderPageSize}) {
  final size = pageSize < 1 ? rssOlderPageSize : pageSize;
  final start = (page < 0 ? 0 : page) * size;
  if (start >= items.length) return <T>[];
  final end = start + size;
  return items.sublist(start, end > items.length ? items.length : end);
}

List<NewsItem> jiqizhixinItemsFromJson(String sourceId, Object? json) {
  final list = json is Map ? json['articles'] as List? ?? const [] : const [];
  final items = <NewsItem>[];
  for (final raw in list) {
    if (raw is! Map) continue;
    final title = '${raw['title'] ?? ''}'.trim();
    final slug = '${raw['slug'] ?? ''}'.trim();
    if (title.isEmpty || slug.isEmpty) continue;
    final summary = '${raw['content'] ?? raw['description'] ?? ''}'.trim();
    items.add(makeItem(
      sourceId: sourceId,
      title: title,
      url: 'https://www.jiqizhixin.com/articles/$slug',
      summary: summary,
      pubDate: jiqizhixinTime('${raw['publishedAt'] ?? ''}'),
    ));
  }
  return items;
}

DateTime? jiqizhixinTime(String raw) {
  final match = RegExp(r'(\d{4})/(\d{1,2})/(\d{1,2})(?:\s+(\d{1,2}):(\d{2}))?').firstMatch(raw.trim());
  if (match == null) return DateTime.tryParse(raw);
  return DateTime(
    int.parse(match.group(1)!),
    int.parse(match.group(2)!),
    int.parse(match.group(3)!),
    int.parse(match.group(4) ?? '0'),
    int.parse(match.group(5) ?? '0'),
  );
}

Future<List<NewsItem>> aihotWindow(FetchClient client, SourceDef source) async {
  final items = <NewsItem>[];
  final seen = <String>{};
  String? cursor;
  for (var i = 0; i < 12 && items.length < aihotWindowCap; i++) {
    final uri = Uri.https('aihot.news', '/api/v1/items', {
      'mode': 'all',
      'window': '7d',
      'by': 'timeline',
      'limit': '100',
      'lang': 'zh',
      if (cursor != null) 'cursor': cursor,
    });
    final json = await client.getJson(uri.toString(), headers: {'Accept': 'application/json'});
    if (json is! Map) break;
    final list = json['items'];
    if (list is! List || list.isEmpty) break;
    var added = 0;
    for (final raw in list) {
      if (raw is! Map) continue;
      final item = aihotItemFromMap(source.id, raw);
      if (item == null || !seen.add(item.id)) continue;
      items.add(item);
      added++;
    }
    final page = json['page'];
    final next = page is Map ? '${page['nextCursor'] ?? ''}'.trim() : '';
    final more = page is Map && page['hasMore'] == true;
    if (!more || next.isEmpty || added == 0) break;
    cursor = next;
  }
  return items;
}

NewsItem? aihotItemFromMap(String sourceId, Map raw) {
  final links = raw['links'];
  final url = links is Map ? '${links['aihot'] ?? ''}'.trim() : '';
  final title = '${raw['title'] ?? ''}'.trim();
  if (url.isEmpty || title.isEmpty) return null;
  return makeItem(
    sourceId: sourceId,
    title: title,
    url: url,
    summary: '${raw['summary'] ?? ''}'.trim(),
    pubDate: DateTime.tryParse('${raw['publishedAt'] ?? ''}'),
  );
}

List<NewsItem> rssItemsFromXml(String sourceId, String xmlText) {
  final doc = XmlDocument.parse(xmlText);
  final items = <NewsItem>[];
  final rssItems = doc.findAllElements('item');
  if (rssItems.isNotEmpty) {
    for (final node in rssItems) {
      final title = _rssText(node, 'title');
      final link = _rssText(node, 'link');
      if (title.isEmpty || link.isEmpty) continue;
      items.add(makeItem(
        sourceId: sourceId,
        title: _rssStrip(title),
        url: link.trim(),
        summary: _rssStrip(_rssText(node, 'description')),
        pubDate: _rssDate(_rssText(node, 'pubDate')),
      ));
    }
    return items;
  }
  for (final node in doc.findAllElements('entry')) {
    final title = _rssText(node, 'title');
    var link = '';
    for (final candidate in node.findElements('link')) {
      link = candidate.getAttribute('href') ?? candidate.innerText;
      if (link.isNotEmpty) break;
    }
    if (title.isEmpty || link.isEmpty) continue;
    final summary = _rssText(node, 'summary');
    items.add(makeItem(
      sourceId: sourceId,
      title: _rssStrip(title),
      url: link.trim(),
      summary: _rssStrip(summary.isEmpty ? _rssText(node, 'content') : summary),
      pubDate: _rssDate(_rssText(node, 'updated').isEmpty ? _rssText(node, 'published') : _rssText(node, 'updated')),
    ));
  }
  return items;
}

String _rssText(XmlElement node, String name) {
  final els = node.findElements(name);
  if (els.isEmpty) return '';
  return els.first.innerText;
}

String _rssStrip(String html) {
  return html.replaceAll(RegExp(r'<[^>]+>'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
}

DateTime? _rssDate(String raw) {
  if (raw.isEmpty) return null;
  final iso = DateTime.tryParse(raw);
  if (iso != null) return iso.toLocal();
  return parseRssDate(raw);
}

DateTime? parseRssDate(String raw) {
  const months = {
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };
  final re = RegExp(
    r'(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})\s+(\d{2}):(\d{2})(?::(\d{2}))?',
  );
  final m = re.firstMatch(raw);
  if (m == null) return null;
  final month = months[m.group(2)!.toLowerCase()];
  if (month == null) return null;
  return DateTime.utc(
    int.parse(m.group(3)!),
    month,
    int.parse(m.group(1)!),
    int.parse(m.group(4)!),
    int.parse(m.group(5)!),
    int.parse(m.group(6) ?? '0'),
  ).toLocal();
}

