import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:news_core/news_core.dart';
import 'package:test/test.dart';

void main() {
  test('parses http proxy host and port', () {
    expect(parseHttpProxy('127.0.0.1:7890'), '127.0.0.1:7890');
    expect(parseHttpProxy('http://127.0.0.1:7890'), '127.0.0.1:7890');
    expect(parseHttpProxy('https=127.0.0.1:7890;http=127.0.0.1:7890'), '127.0.0.1:7890');
    expect(parseHttpProxy('socks5://127.0.0.1:7891'), isNull);
    expect(parseHttpProxy('DIRECT'), isNull);
  });

  test('canonicalize strips tracking params', () {
    expect(
      canonicalizeUrl('https://Example.com/a?utm_source=x&id=1/'),
      'https://example.com/a?id=1',
    );
    expect(canonicalizeUrl('https://Example.com/p?utm_source=x'), canonicalizeUrl('https://example.com/p/'));
  });

  test('article ids are namespaced by source and ignore tracking params', () {
    final a = articleIdFor(sourceId: 'a', url: 'https://Example.com/p?utm_source=x');
    final b = articleIdFor(sourceId: 'b', url: 'https://example.com/p');
    final again = articleIdFor(sourceId: 'a', url: 'https://example.com/p/');
    expect(a, isNot(b));
    expect(a, again);
    expect(a.length, 64);
  });

  test('mergeIncoming keeps stored id and extra sources', () {
    final stored = [
      const NewsItem(
        id: 'stored-1',
        sourceId: 'a',
        title: 'OpenAI releases GPT',
        url: 'https://x.com/p',
        summary: 'short',
      ),
    ];
    final incoming = [
      const NewsItem(
        id: 'fresh-2',
        sourceId: 'b',
        title: 'OpenAI releases GPT',
        url: 'https://x.com/p?utm_source=1',
        summary: 'a longer summary from the second feed',
      ),
    ];
    final merged = mergeIncoming(stored, incoming);
    expect(merged.length, 1);
    expect(merged.first.id, 'stored-1');
    expect(merged.first.extraSourceIds, ['b']);
    expect(merged.first.summary, 'a longer summary from the second feed');
  });

  test('foldIncoming returns only the row that changed', () {
    final kept = const NewsItem(id: 'kept', sourceId: 'a', title: 'Other story', url: 'https://x.com/other');
    final stored = [
      kept,
      const NewsItem(id: 'stored-1', sourceId: 'a', title: 'OpenAI releases GPT', url: 'https://x.com/p', summary: 'short'),
    ];
    final incoming = [
      const NewsItem(
        id: 'fresh-2',
        sourceId: 'b',
        title: 'OpenAI releases GPT',
        url: 'https://x.com/p?utm_source=1',
        summary: 'a longer summary from the second feed',
      ),
    ];
    final folded = foldIncoming(stored, incoming);
    expect(folded.changed.map((item) => item.id), ['stored-1']);
    expect(folded.changed.single.summary, 'a longer summary from the second feed');
    expect(folded.known.map((item) => item.id), containsAll(['kept', 'stored-1']));
    expect(foldIncoming(stored, const []).changed, isEmpty);
  });

  test('snapshot url rejects http and loopback', () {
    expect(isAllowedSnapshotUrl('https://cdn.jsdelivr.net/gh/a/b@main/data/snapshot.json'), isTrue);
    expect(isAllowedSnapshotUrl('http://cdn.jsdelivr.net/gh/a/b@main/data/snapshot.json'), isFalse);
    expect(isAllowedSnapshotUrl('https://127.0.0.1/snapshot.json'), isFalse);
    expect(isAllowedSnapshotUrl('https://localhost/snapshot.json'), isFalse);
    expect(jsdelivrUrlForRepo('../etc/passwd'), isNull);
    expect(jsdelivrUrlForRepo('owner/repo'), contains('owner/repo'));
  });

  test('older pages step through sspai, jiqizhixin, and a long feed', () {
    final sspai = sspaiPageUrl(
      'https://sspai.com/api/v1/article/tag/page/get?limit=30&offset=0&tag=%E7%83%AD%E9%97%A8%E6%96%87%E7%AB%A0',
      1,
    );
    expect(Uri.parse(sspai).queryParameters['offset'], '30');
    expect(jiqizhixinLibraryUrl(0), contains('page=1'));
    expect(jiqizhixinLibraryUrl(1), contains('page=2'));
    expect(olderFeedSlice([1, 2, 3, 4, 5], page: 1, pageSize: 2), [3, 4]);
    expect(olderFeedSlice([1, 2], page: 1, pageSize: 2), isEmpty);
    expect(nextOlderPageIndex(20, 20), 1);
    expect(nextOlderPageIndex(40, 40), 1);
    expect(nextOlderPageIndex(15, 40), 1);
    expect(nextOlderPageIndex(0, 40), -1);
    expect(rssOlderPageUrl('https://www.qbitai.com/feed', 1), contains('paged=2'));
    expect(hfDailyPapersUrl(1, now: DateTime.utc(2026, 12, 16)), 'https://huggingface.co/api/daily_papers?date=2026-12-15');
    expect(sourceServesOlderPages(SourceType.sspai), isTrue);
    expect(sourceServesOlderPages(SourceType.rss), isTrue);
    expect(sourceServesOlderPages(SourceType.hfPapers), isTrue);
    expect(sourceServesOlderPages(SourceType.hot), isFalse);
    expect(sourceServesOlderPages(SourceType.hot, 'cls-telegraph'), isTrue);
    expect(
      olderPageSizeFor(
        type: SourceType.sspai,
        id: 'sspai',
        url: 'https://sspai.com/api/v1/article/tag/page/get?limit=30&offset=0',
      ),
      30,
    );
  });

  test('jiqizhixin library items keep the article link and time', () {
    final items = jiqizhixinItemsFromJson('jiqizhixin', {
      'articles': [
        {
          'title': '谷歌 Gemini 4',
          'slug': '2026-12-16-7',
          'content': '科学进步长期以来一直依赖于工具。',
          'publishedAt': '2026/12/16 16:51',
        },
      ],
    });
    expect(items, hasLength(1));
    expect(items.single.url, 'https://www.jiqizhixin.com/articles/2026-12-16-7');
    expect(items.single.pubDate, DateTime(2026, 12, 16, 16, 51));
  });

  test('retention keeps saved and recently seen, drops stale unsaved', () {
    const now = 1_000_000_000_000;
    const window = 21 * 24 * 60 * 60 * 1000;
    expect(shouldKeepArticle(saved: true, seenMs: 1, nowMs: now, retentionMs: window), isTrue);
    expect(shouldKeepArticle(saved: false, seenMs: now - 1000, nowMs: now, retentionMs: window), isTrue);
    expect(shouldKeepArticle(saved: false, seenMs: now - window - 1, nowMs: now, retentionMs: window), isFalse);
    expect(shouldKeepArticle(saved: false, seenMs: null, nowMs: now, retentionMs: window), isFalse);
  });

  test('merge duplicate urls and similar titles', () {
    final items = [
      const NewsItem(id: '1', sourceId: 'a', title: 'OpenAI releases GPT', url: 'https://x.com/p?utm_source=1'),
      const NewsItem(id: '2', sourceId: 'b', title: 'OpenAI releases GPT', url: 'https://x.com/p'),
    ];
    final merged = mergeAndDedupe(items);
    expect(merged.length, 1);
    expect(merged.first.extraSourceIds, ['b']);
  });

  test('detects chinese vs english', () {
    expect(isPrimarilyChinese('OpenAI releases GPT-5'), isFalse);
    expect(isPrimarilyChinese('量子位：大模型新进展'), isTrue);
    expect(
      isPrimarilyChinese('导读指出机器人仍依赖人类。Very insightful survey paper from MIT Stanford Google Microsoft about robot self-improvement studies.'),
      isFalse,
    );
    expect(hasTranslatableLatin('导读 MIT Stanford Google Microsoft robot'), isTrue);
  });

  test('brief groups similar titles across sources', () {
    final now = DateTime(2026, 10, 15, 18);
    final stories = buildBrief(
      now: now,
      unreadIds: {'1'},
      items: [
        NewsItem(
          id: '1',
          sourceId: 'openai',
          title: 'OpenAI releases GPT-5',
          url: 'https://a',
          summary: 'labs',
          pubDate: now.subtract(const Duration(hours: 2)),
        ),
        NewsItem(
          id: '2',
          sourceId: 'qbit',
          title: 'OpenAI releases GPT-5',
          url: 'https://b',
          pubDate: now.subtract(const Duration(hours: 1)),
        ),
        NewsItem(
          id: '3',
          sourceId: 'qbit',
          title: '量子位独家快讯',
          url: 'https://c',
          pubDate: now.subtract(const Duration(hours: 1)),
        ),
      ],
    );
    expect(stories.first.sourceIds.toSet(), {'openai', 'qbit'});
    expect(stories.length, 2);
  });

  test('uses host selectors and drops site bylines', () {
    const html = '''
      <html><body>
        <div class="post_recommend">相关阅读 别的新闻标题占位足够长</div>
        <div id="paragraph">
          <p>韩国特检组申请延长金建希羁押期限，并说明案件目前仍在最高法院审理当中。</p>
          <p>IT之家讯 这是短署名行应被丢掉。</p>
          <p>财联社15日电，韩国特别检察组向大法院提交申请，要求对金建希签发新的逮捕令。</p>
        </div>
      </body></html>
    ''';
    final text = extractReadableHtml(html, url: 'https://www.ithome.com/0/123/456.htm');
    expect(text.contains('金建希羁押'), isTrue);
    expect(text.contains('相关阅读'), isFalse);
    expect(text.contains('IT之家讯'), isFalse);
  });

  test('keeps article images as markdown', () {
    const html = '''
      <html><body>
        <article>
          <p>First paragraph of the story with enough length to keep.</p>
          <img src="/photos/hero.jpg" alt="hero">
          <p>Second paragraph continues the argument for the reader.</p>
        </article>
      </body></html>
    ''';
    final text = extractReadableHtml(html, url: 'https://example.com/post');
    expect(text.contains('First paragraph'), isTrue);
    expect(text.contains('![image](https://example.com/photos/hero.jpg)'), isTrue);
    expect(readerImageUrl('![image](https://example.com/photos/hero.jpg)'), 'https://example.com/photos/hero.jpg');
  });

  test('a video figure keeps its poster and a paywall preview keeps the paragraph', () {
    const html = '''
      <html><body>
        <article class="entry-content">
          <uni-video-player poster-image-url="https://cdn.example.com/poster.webp" video-url="https://cdn.example.com/clip.mp4"></uni-video-player>
          <iframe src="https://www.youtube.com/embed/WLRDC_aGCr8"></iframe>
          <div class="paywall-preview">
            <p>Google releases the music model in the app and through the API, with longer tracks and editable vocals.</p>
          </div>
          <div class="paywall-gate"><p>Subscribe</p></div>
        </article>
      </body></html>
    ''';
    final text = extractReadableHtml(html, url: 'https://the-decoder.com/story');
    expect(text.contains('![image](https://cdn.example.com/poster.webp)'), isTrue);
    expect(text.contains('[video](https://cdn.example.com/clip.mp4)'), isTrue);
    final video = readerBlocks(text).where((block) => block.kind == ReaderBlockKind.video).single;
    expect(video.imageUrl, 'https://cdn.example.com/poster.webp');
    expect(video.videoUrl, 'https://cdn.example.com/clip.mp4');
    expect(text.contains('https://i.ytimg.com/vi/WLRDC_aGCr8/hqdefault.jpg'), isTrue);
    expect(text.contains('editable vocals'), isTrue);
    expect(text.contains('Subscribe'), isFalse);
  });

  test('keeps an html table as one table', () {
    const html = '''
      <html><body><article>
        <p>The training environments are listed below so the reader can compare them.</p>
        <table>
          <tr><th>Environment</th><th>Task</th><th>Train</th><th>Held out</th></tr>
          <tr><td>Exact Math</td><td>Solve a math problem exactly, without tools</td><td>797</td><td>85</td></tr>
          <tr><td>Parametric CAD</td><td>Design a part in FreeCAD which we can subsequently resize</td><td>500</td><td>16</td></tr>
        </table>
      </article></body></html>
    ''';
    final text = extractReadableHtml(html, url: 'https://example.com/table');
    final blocks = readerBlocks(text);
    final table = blocks.firstWhere((block) => block.kind == ReaderBlockKind.table);
    expect(table.rows, [
      ['Environment', 'Task', 'Train', 'Held out'],
      ['Exact Math', 'Solve a math problem exactly, without tools', '797', '85'],
      ['Parametric CAD', 'Design a part in FreeCAD which we can subsequently resize', '500', '16'],
    ]);
    expect(blocks.where((block) => block.plain == '797'), isEmpty);
  });

  test('keeps a figure image on its own line and the caption after it', () {
    const html = '''
      <html><body><article>
        <p>The training environments are described before the figures in this section.</p>
        <figure><img src="/api/img-proxy?u=https%3A%2F%2Fcdn.example.com%2Fgraph.png&amp;mode=reading&amp;sig=abc" alt="Figure 2a" width="965" height="728"></figure>
        <p>Figure 2a. <em>Graph Navigation</em>.</p>
      </article></body></html>
    ''';
    final text = extractReadableHtml(html, url: 'https://aihot.news/items/example');
    final lines = text.split('\n\n');
    expect(
      lines,
      contains('![image](https://aihot.news/api/img-proxy?u=https%3A%2F%2Fcdn.example.com%2Fgraph.png&mode=reading&sig=abc)'),
    );
    expect(lines, contains('Figure 2a. *Graph Navigation*.'));
    final blocks = readerBlocks(text);
    final image = blocks.firstWhere((b) => b.kind == ReaderBlockKind.image);
    expect(
      image.imageUrl,
      'https://aihot.news/api/img-proxy?u=https%3A%2F%2Fcdn.example.com%2Fgraph.png&mode=reading&sig=abc',
    );
    expect(blocks.map((b) => b.plain).any((line) => line.startsWith('!image')), isFalse);
  });

  test('the lead image outside the article is kept from the social tag', () {
    const html = '''
      <html><head>
        <meta property="og:image" content="https://cdn.example.com/hero.jpg">
      </head><body><article>
        <p>The article explains the funding plan in enough detail to stand on its own without the picture.</p>
      </article></body></html>
    ''';
    final text = extractReadableHtml(html, url: 'https://techcrunch.com/story');
    expect(text, startsWith('![image](https://cdn.example.com/hero.jpg)'));
  });

  test('lazy, picture, and noscript images keep the full-size address', () {
    const html = '''
      <html><body><article>
        <p>The article explains how the model was trained and why the figures belong in the body.</p>
        <img src="data:image/gif;base64,AAAA" data-src="https://cdn.example.com/real.jpg">
        <img src="https://cdn.example.com/loading.gif" data-original="//images.example.com/story.png">
        <picture>
          <source srcset="https://cdn.example.com/wide.jpg 1600w, https://cdn.example.com/narrow.jpg 400w">
          <img src="https://cdn.example.com/tiny.jpg,w_40,h_40" alt="wide">
        </picture>
        <img src="https://cdn.example.com/blank.gif">
        <noscript><img src="https://cdn.example.com/from-noscript.jpg" alt="fallback"></noscript>
      </article></body></html>
    ''';
    final text = extractReadableHtml(html, url: 'https://news.example.com/posts/1');
    expect(text, contains('![image](https://cdn.example.com/real.jpg)'));
    expect(text, contains('![image](https://images.example.com/story.png)'));
    expect(text, contains('![image](https://cdn.example.com/wide.jpg)'));
    expect(text, contains('![image](https://cdn.example.com/from-noscript.jpg)'));
    expect(text.contains('loading.gif'), isFalse);
    expect(text.contains('blank.gif'), isFalse);
    expect(text.contains('w_40'), isFalse);
    expect(text.contains('narrow.jpg'), isFalse);
  });

  test('a caption glued to an image markdown line still becomes an image', () {
    const line =
        '![image](https://cdn.example.com/graph.png)Figure 2a. *Graph Navigation* .';
    final blocks = readerBlocks(line);
    expect(blocks.first.kind, ReaderBlockKind.image);
    expect(blocks.first.imageUrl, 'https://cdn.example.com/graph.png');
    expect(blocks.last.plain, 'Figure 2a. Graph Navigation .');
  });

  test('extracts readable text from article html', () {
    const html = '''
      <html><body>
        <nav>ignore</nav>
        <article>
          <p>First paragraph of the story with enough length to keep.</p>
          <p>Second paragraph continues the argument for the reader.</p>
        </article>
      </body></html>
    ''';
    final text = extractReadableHtml(html);
    expect(text.contains('First paragraph'), isTrue);
    expect(text.contains('ignore'), isFalse);
    expect(text.contains('\n'), isTrue);
  });

  test('strips jina markdown wrapper and nav links', () {
    const md = '''
Title: 快讯：当地时间15日，伊朗军队海军宣布，数小时前，伊朗海军监视小队在霍尔木兹海峡东部巡逻期间，发现一艘违规油轮起火。伊朗海军强调，霍尔木兹海峡目前完全处于伊朗军队海军和伊朗伊斯兰革命卫队海军的控制和监督中。（央视新闻）

URL Source: https://wallstreetcn.com/livenews/3179511

Markdown Content:
[](https://wallstreetcn.com/)
* [首页](https://wallstreetcn.com/)
* [资讯](https://wallstreetcn.com/news)
* [快讯](https://wallstreetcn.com/live)
* [行情](https://wallstreetcn.com/markets)
* [日历](https://wallstreetcn.com/calendar)
* [APP](https://wallstreetcn.com/download)
''';
    final text = cleanReadableMarkdown(md);
    expect(text.contains('违规油轮起火'), isTrue);
    expect(text.contains('Title:'), isFalse);
    expect(text.contains('URL Source'), isFalse);
    expect(text.contains('Markdown Content'), isFalse);
    expect(text.contains('wallstreetcn.com/news'), isFalse);
    expect(text.contains('[首页]'), isFalse);
  });

  test('keeps a link to the quoted post', () {
    const html = '''
      <html><body><article>
        <p>Our ThreeRT team just made three.js pages run as native desktop apps 🦀, with no browser bundled in.</p>
        <p>One small native process, no Chromium, no WebView👇</p>
        <blockquote><p>Introducing native desktop apps with ThreeRT, built as one small native process.</p></blockquote>
        <p><a href="https://x.com/ThreeRT3D/status/2132730000000000000">在 X 查看被引用的帖子</a></p>
        <p>来源：<a href="https://x.com/MeshyAI/status/2132739119428321650">MeshyAI</a> · x.com</p>
      </article></body></html>
    ''';
    final text = extractReadableHtml(html, url: 'https://aihot.news/items/example');
    expect(text, contains('[在 X 查看被引用的帖子](https://x.com/ThreeRT3D/status/2132730000000000000)'));
    expect(text, contains('[MeshyAI](https://x.com/MeshyAI/status/2132739119428321650)'));
    expect(text, contains('no WebView👇'));
    expect(text.runes, contains(0x1F447));
    final restored = restoreReaderLinks(
      '来源：MeshyAI · x.com',
      '来源：[MeshyAI](https://x.com/MeshyAI/status/2132739119428321650) · x.com',
    );
    expect(restored, contains('https://x.com/MeshyAI/status/2132739119428321650'));
  });

  test('drops English and forum chrome from readable extract', () {
    const html = '''
      <html><body>
        <div id="Top">V2EX</div>
        <div class="cell">请不要在回答技术问题时复制粘贴 AI 生成的内容</div>
        <div class="topic_content">
          <div class="markdown_body">
            <p>AI 太牛逼了，总想用 ai 来搞点副业，但是用 ai 扫了一圈不少的苹果论坛， reddit 啥的， ai 都不太建议做，大家有啥好想法么？</p>
          </div>
        </div>
        <div>iamnotorobot0 · Just Now · 1 views</div>
        <div>No Comments Yet</div>
        <div id="Bottom">
          About · Help · Advertise · Blog · API · FAQ · Privacy · Solana
          World is powered by solitude
          VERSION: 3.9.8.5 · 31ms · UTC 12:44 · PVG 20:44
        </div>
      </body></html>
    ''';
    final text = extractReadableHtml(html);
    expect(text.contains('苹果论坛'), isTrue);
    expect(text.contains('请不要在回答技术问题'), isFalse);
    expect(text.contains('No Comments Yet'), isFalse);
    expect(text.contains('Advertise'), isFalse);
    expect(text.contains('powered by'), isFalse);
    expect(text.contains('VERSION'), isFalse);
  });

  test('drops site chrome from readable extract', () {
    const html = '''
      <html><body>
        <main>
          <div>关于我们 网站声明 联系方式 用户反馈 网站地图 帮助</div>
          <article>
            <p>韩国特检组申请延长金建希羁押期限，并说明案件目前仍在最高法院审理。</p>
            <p>财联社10月15日电，韩国特别检察组15日向韩国大法院提交申请，要求对前总统尹锡悦妻子金建希签发新的逮捕令。</p>
          </article>
          <div>关于我们 | 网站声明 | 联系方式 | 用户反馈 | 网站地图 | 友情链接</div>
          <div>财联社©2018-2026上海界面财联社科技股份有限公司 版权所有 沪ICP备14040942号-9</div>
        </main>
      </body></html>
    ''';
    final text = extractReadableHtml(html);
    expect(text.contains('金建希'), isTrue);
    expect(text.contains('关于我们'), isFalse);
    expect(text.contains('沪ICP'), isFalse);
    expect(text.contains('友情链接'), isFalse);
  });

  test('does not glue adjacent inline nodes', () {
    const html = '''
      <html><body><article>
        <div><span>Rohan Paul</span><span>Rohan Paul</span></div>
        <p>Second paragraph continues the argument for the reader.</p>
      </article></body></html>
    ''';
    final text = extractReadableHtml(html);
    expect(text.contains('Rohan Paul Rohan Paul') || text.contains('Rohan Paul\n'), isTrue);
    expect(splitReaderParagraphs(text).length, greaterThan(1));
  });

  test('rejects waf json as unreadable', () {
    const waf = '{"_waf_":true,"rid":"abc","status":403,"data":{"a":1}}';
    expect(looksUnreadable(waf), isTrue);
    expect(looksUnreadable('## 访问触发保护，请完成人机验证\n\n检测到当前网络环境的访问频率异常。'), isTrue);
    expect(looksUnreadable('韩国特检组申请延长金建希羁押期限，并说明案件目前仍在最高法院审理当中。'), isFalse);
  });

  test('reader preview strips markdown markers and keeps the words', () {
    const body = '''
## 披露期限
* 2026 年 11 月 13 日起，取消原 30 天补丁缓冲期，报告后 **90 天**公开
来源：[IT之家](https://www.ithome.com/0/1.htm)
来源：\$1 · ithome.com
''';
    final blocks = readerBlocks(body);
    expect(blocks.map((b) => b.kind), [
      ReaderBlockKind.heading,
      ReaderBlockKind.bullet,
      ReaderBlockKind.paragraph,
      ReaderBlockKind.paragraph,
    ]);
    expect(blocks[0].plain, '披露期限');
    expect(blocks[1].plain, '2026 年 11 月 13 日起，取消原 30 天补丁缓冲期，报告后 90 天公开');
    expect(blocks[1].spans.any((s) => s.bold && s.text == '90 天'), isTrue);
    expect(blocks[2].plain, '来源：IT之家');
    expect(blocks[2].spans.firstWhere((s) => s.text == 'IT之家').href, 'https://www.ithome.com/0/1.htm');
    expect(blocks[3].plain.contains('\$1'), isFalse);
    expect(blocks[3].plain, '来源：ithome.com');
    final spoken = speechPlaintext(body);
    expect(spoken.contains('**'), isFalse);
    expect(spoken.contains('* 2026'), isFalse);
    expect(spoken.contains('90 天'), isTrue);
  });

  test('a repeated title is removed from the body for every source', () {
    const qbit = '# 蚂蚁顾进杰：医疗模型的真正考场不在榜单｜MEET2027\n\n![image](https://www.qbitai.com/a.jpg)\n\n正文从这里开始。';
    final qbitBody = dropRepeatedTitle(qbit, const ['蚂蚁顾进杰：医疗模型的真正考场不在榜单｜MEET2027']);
    expect(qbitBody.startsWith('![image]'), isTrue);
    expect(qbitBody.contains('蚂蚁顾进杰'), isFalse);
    expect(qbitBody.contains('正文从这里开始'), isTrue);

    const deepmind = 'Developing Gemini 4 Argon responsibly and safely\n\nThe model card follows.';
    final deepmindBody = dropRepeatedTitle(deepmind, const ['Developing Gemini 4 Argon responsibly and safely']);
    expect(deepmindBody, 'The model card follows.');

    const kept = '第一段没有重复标题。\n\n蚂蚁顾进杰：医疗模型的真正考场不在榜单｜MEET2027';
    expect(
      dropRepeatedTitle(kept, const ['蚂蚁顾进杰：医疗模型的真正考场不在榜单｜MEET2027']),
      kept,
    );

    expect(
      dropRepeatedTitle('金建希羁押期限延长，财联社继续报道了后续进展。', const ['金建希羁押期限延长']),
      '财联社继续报道了后续进展。',
    );
    expect(
      dropRepeatedTitle('# 只有站点后缀不同\n\n后面还有正文。', const ['只有站点后缀不同 | QbitAI']),
      '后面还有正文。',
    );
  });

  test('plain prose is not rewritten as markdown', () {
    const body = '2 * 3 = 6，这不是列表。\n\n用 Kimi Work 自动化你的工作流 - 教程 #3';
    final blocks = readerBlocks(body);
    expect(blocks.map((b) => b.plain), ['2 * 3 = 6，这不是列表。', '用 Kimi Work 自动化你的工作流 - 教程 #3']);
    expect(blocks.every((b) => b.kind == ReaderBlockKind.paragraph), isTrue);
  });

  test('markdown links keep their label and target when cleaned', () {
    const md = '''
谷歌将分阶段披露期限从 90 天缩短到 30 天，详见 [IT之家](https://www.ithome.com/news/1.htm) 的报道。这段文字需要足够长，避免被当成标题回退。
''';
    final text = cleanReadableMarkdown(md);
    expect(text.contains('[IT之家](https://www.ithome.com/news/1.htm)'), isTrue);
    expect(text.contains('\$1'), isFalse);
    final link = readerBlocks(text).expand((b) => b.spans).firstWhere((s) => s.text == 'IT之家');
    expect(link.href, 'https://www.ithome.com/news/1.htm');
    expect(speechPlaintext(text).contains('https://'), isFalse);
    expect(speechPlaintext(text).contains('IT之家'), isTrue);
  });

  test('article html keeps links, headings, lists, quotes, and code', () {
    const html = '''
      <html><body><article>
        <h2>披露期限</h2>
        <p>详见 <a href="/0/1.htm">IT之家</a> 的报道，这段文字需要足够长，避免被短行规则丢掉。</p>
        <ul><li><p>第一项说明取消缓冲期</p></li></ul>
        <blockquote><p>法院认为延期申请仍然成立，需要单独成段。</p></blockquote>
        <pre><code>patch = 90</code></pre>
        <p><a href="javascript:void(0)">点这里</a> 不是链接，后面仍是一段正常句子。</p>
        <p>他说好。</p>
      </article></body></html>
    ''';
    final text = extractReadableHtml(html, url: 'https://www.ithome.com/news/1.htm');
    expect(text.contains('## 披露期限'), isTrue);
    expect(text.contains('[IT之家](https://www.ithome.com/0/1.htm)'), isTrue);
    expect(text.contains('- 第一项说明取消缓冲期'), isTrue);
    expect(text.contains('> 法院认为延期申请仍然成立'), isTrue);
    expect(text.contains('patch = 90'), isTrue);
    expect(text.contains('javascript:'), isFalse);
    expect(text.contains('他说好。'), isTrue);
    final link = readerBlocks(text).expand((b) => b.spans).firstWhere((s) => s.href != null);
    expect(link.text, 'IT之家');
    expect(link.href, 'https://www.ithome.com/0/1.htm');
  });

  test('speech plaintext drops 阅读原文 and urls', () {
    const body =
        '腾讯云回应称这是对第三方开发者所建模型的评估活动，并非混元团队模型，未发现蓄意针对或协同行动的证据。 🔗 阅读原文 via AIHOT · https://aihot.news/items/mixkq919lfpp7nhtni3dearqm';
    final spoken = speechPlaintext(body);
    expect(spoken.contains('腾讯云回应'), isTrue);
    expect(spoken.contains('阅读原文'), isFalse);
    expect(spoken.contains('https://'), isFalse);
  });

  test('puts 阅读原文 on its own paragraph', () {
    const body =
        '腾讯云回应称这是对第三方开发者所建模型的评估活动，并非混元团队模型，未发现蓄意针对或协同行动的证据。 🔗 阅读原文 via AIHOT · https://aihot.news/items/mixkq919lfpp7nhtni3dearqm';
    final paras = splitReaderParagraphs(body);
    expect(paras, [
      '腾讯云回应称这是对第三方开发者所建模型的评估活动，并非混元团队模型，未发现蓄意针对或协同行动的证据。',
      '阅读原文 via AIHOT',
      '🔗 https://aihot.news/items/mixkq919lfpp7nhtni3dearqm',
    ]);
  });

  test('reader paragraphs keep mixed product names on one line', () {
    const body = '用 Kimi Work 自动化你的工作流 - 教程 #3\n\n- 用 Swarm 拆解复杂任务';
    final paras = splitReaderParagraphs(body);
    expect(paras, ['用 Kimi Work 自动化你的工作流 - 教程 #3', '- 用 Swarm 拆解复杂任务']);
  });

  test('marks ranking sources as boards', () {
    expect(defaultBoardIds.contains('weibo'), isTrue);
    expect(defaultBoardIds.contains('openai'), isFalse);
  });

  test('groups items by RSS source order', () {
    final catalog = {
      'openai': const SourceDef(
        id: 'openai',
        name: 'OpenAI',
        nameEn: 'OpenAI',
        category: SourceCategory.labs,
        access: SourceAccess.snapshot,
        type: SourceType.rss,
        url: 'https://example.com',
        home: 'https://example.com',
        intervalMinutes: 30,
      ),
      'qbit': const SourceDef(
        id: 'qbit',
        name: '量子位',
        nameEn: 'Qbit',
        category: SourceCategory.china,
        access: SourceAccess.direct,
        type: SourceType.rss,
        url: 'https://example.com',
        home: 'https://example.com',
        intervalMinutes: 30,
      ),
    };
    final now = DateTime(2026, 10, 14, 15);
    final sections = buildBySource(
      catalog: catalog,
      sourceOrder: const ['qbit', 'openai'],
      items: [
        NewsItem(id: '1', sourceId: 'openai', title: '实验室', url: 'https://b', pubDate: now.subtract(const Duration(hours: 1))),
        NewsItem(id: '2', sourceId: 'qbit', title: '国内新', url: 'https://a', pubDate: now),
        NewsItem(id: '3', sourceId: 'qbit', title: '国内旧', url: 'https://c', pubDate: now.subtract(const Duration(hours: 2))),
      ],
    );
    expect(sections.map((s) => s.id).toList(), ['qbit', 'openai']);
    expect(sections.first.items.map((e) => e.title).toList(), ['国内新', '国内旧']);
  });

  test('readerImageUrl ignores ordinary paragraphs', () {
    expect(readerImageUrl('Just a sentence about models.'), isNull);
    expect(readerImageUrl('![image](https://cdn.example.com/a.png)'), 'https://cdn.example.com/a.png');
  });

  test('fetchReadable reports fail and keeps the seed when the remote errors', () async {
    final client = FetchClient(
      client: MockClient((request) async => http.Response('blocked', 500)),
    );
    addTearDown(client.close);
    final result = await fetchReadable(
      client,
      'https://example.com/post',
      seedHtml: '<p>${List.filled(40, 'word').join(' ')}</p>',
      preferRemote: true,
    );
    expect(result.status, 'fail');
    expect(result.text.toLowerCase(), contains('word'));
  });

  test('mergeSnapshot keeps previous items when this fetch is empty', () {
    final previous = NewsSnapshot(
      generatedAt: DateTime.utc(2026, 10, 29),
      sources: {
        'openai': SourceFetchResult(
          sourceId: 'openai',
          status: 'ok',
          updatedAt: DateTime.utc(2026, 10, 29, 1),
          items: const [
            NewsItem(id: 'old', sourceId: 'openai', title: 'Old', url: 'https://openai.com/a'),
          ],
        ),
        'empty-before': SourceFetchResult(
          sourceId: 'empty-before',
          status: 'error',
          updatedAt: DateTime.utc(2026, 10, 29, 1),
        ),
      },
    );
    final fresh = {
      'openai': SourceFetchResult(
        sourceId: 'openai',
        status: 'error',
        updatedAt: DateTime.utc(2026, 10, 30),
        error: 'timeout',
      ),
      'nvidia': SourceFetchResult(
        sourceId: 'nvidia',
        status: 'ok',
        updatedAt: DateTime.utc(2026, 10, 30, 2),
        items: const [
          NewsItem(id: 'new', sourceId: 'nvidia', title: 'New', url: 'https://nvidia.com/b'),
        ],
      ),
      'empty-before': SourceFetchResult(
        sourceId: 'empty-before',
        status: 'error',
        updatedAt: DateTime.utc(2026, 10, 30),
        error: 'HTTP 403',
      ),
    };
    final merged = mergeSnapshot(previous, fresh, DateTime.utc(2026, 10, 30, 3));
    expect(merged.sources['openai']!.status, 'stale');
    expect(merged.sources['openai']!.items.single.id, 'old');
    expect(merged.sources['openai']!.error, 'timeout');
    expect(merged.sources['nvidia']!.items.single.id, 'new');
    expect(merged.sources['empty-before']!.items, isEmpty);
    expect(merged.sources['empty-before']!.status, 'error');
  });

  test('full text drops the aggregator preface and keeps the publish time', () {
    const raw = '''
The Decoder：AI News · Tomislav Bezmalinović · 2026-12-12 19:58 AI 评分 43

# Andon Labs 新基准

Real-world business test shows leading AI agents still cannot turn a profit

AI 导读

AI 安全研究机构发布了基准，十五家公司全部亏损。

推荐理由

原文引用了实验里的亏损数字。

正文 · 原文

The models each received a thousand dollars and every company lost money.

来源：[The Decoder：AI News](https://the-decoder.com/story) · the-decoder.com

[Agent 智能体](https://aihot.news/topics/agent) [论文研究](https://aihot.news/topics/papers)
''';
    final shown = readerBlocks(raw).map((b) => b.plain).join('\n');
    expect(shown, contains('2026-12-12 19:58'));
    expect(shown, contains('thousand dollars'));
    expect(shown.contains('AI 导读'), isFalse);
    expect(shown.contains('十五家公司'), isFalse);
    expect(shown.contains('推荐理由'), isFalse);
    expect(shown.contains('AI 评分'), isFalse);
    expect(shown.contains('Andon Labs 新基准'), isFalse);
    expect(shown, contains('the-decoder.com'));
    expect(shown.contains('论文研究'), isFalse);

    final spoken = speechPlaintext(raw);
    expect(spoken.contains('2026-12-12'), isFalse);
    expect(spoken, contains('thousand dollars'));
  });

  test('full text drops a translated-body preface the same way', () {
    const raw = '''
# OpenAI 目标未达成

AI 导读

据报道，季度目标没有完成。

正文 · AI 翻译

The company missed the quarter and still talked about an IPO.
''';
    final shown = readerBlocks(raw).map((b) => b.plain).join('\n');
    expect(shown.contains('AI 导读'), isFalse);
    expect(shown.contains('季度目标没有完成'), isFalse);
    expect(shown, contains('missed the quarter'));
  });

  test('speech still reads a date that belongs to a sentence', () {
    const raw = '实验记录写在 2026-12-12 这一天，十五家公司全部亏损。';
    expect(speechPlaintext(raw), contains('2026-12-12'));
    expect(readerBlocks(raw).single.plain, contains('十五家公司'));
  });

  test('a bare 正文 heading ends the aggregator preface', () {
    const raw = '''
来源名 · 2026-12-14 21:48 AI 评分 52

# 重复标题

AI 导读

这是导读，不是正文。

正文

IT之家 12 月 14 日消息，数据中心项目已经租下土地，正文从这里开始。
''';
    final shown = readerBlocks(raw).map((b) => b.plain).join('\n');
    expect(shown, contains('2026-12-14 21:48'));
    expect(shown, contains('数据中心项目已经租下土地'));
    expect(shown.contains('AI 导读'), isFalse);
    expect(shown.contains('这是导读'), isFalse);
  });

  test('embedded article html supplies the body and a full-size image', () {
    const html = '''
<html><body>
<script>{"body_html":"\\u003cp\\u003eThe laboratories borrowed RoPE and wrote down the lineage across both countries.\\u003c/p\\u003e\\u003cimg src=\\"https://cdn.example.com/hero.jpg\\">\\u003cimg src=\\"https://cdn.example.com/a.jpg,w_40,h_40\\">"}</script>
<p>AI 导读只有一句。</p>
</body></html>
''';
    final text = extractReadableHtml(html, url: 'https://magazine.example.com/p/story');
    expect(text, contains('borrowed RoPE'));
    expect(text.contains('AI 导读只有一句'), isFalse);
    expect(text, contains('https://cdn.example.com/hero.jpg'));
    expect(text.contains('w_40'), isFalse);
  });

  test('fetchReadable follows the original link when the wrapper has no article body', () async {
    const wrapper = 'https://aihot.news/items/abc';
    const original = 'https://magazine.example.com/p/story';
    http.Response page(String body) => http.Response.bytes(
          utf8.encode(body),
          200,
          headers: {'content-type': 'text/html; charset=utf-8'},
        );
    final client = FetchClient(
      client: MockClient((request) async {
        final url = request.url.toString();
        if (request.url.host == 'r.jina.ai') return http.Response('nope', 500);
        if (url == wrapper) {
          return page('''
<html><body><article>
<p>AI 导读只有这一小段，没有展开后的文章。</p>
<a href="$original">打开原文</a>
</article></body></html>
''');
        }
        return page('''
<html><script>{"body_html":"\\u003cp\\u003eThe full story explains how the twelve companies lost the stake and what the models did next in the market over the following weeks.\\u003c/p\\u003e\\u003cimg src=\\"https://cdn.example.com/story.jpg\\">"}</script></html>
''');
      }),
    );
    addTearDown(client.close);
    final result = await fetchReadable(client, wrapper, preferRemote: true);
    expect(result.status, 'ok');
    expect(result.text, contains('twelve companies'));
    expect(result.text, contains('https://cdn.example.com/story.jpg'));
    expect(result.text.contains('AI 导读只有这一小段'), isFalse);
  });

  test('pcbeta list survives the environment check and the slide check', () async {
    var gets = 0;
    final client = FetchClient(
      client: MockClient((request) async {
        if (request.method == 'POST') {
          return http.Response('{"ok":true}', 200, headers: {'set-cookie': 'access_env_verified=abc; Path=/'});
        }
        gets += 1;
        if (gets == 1) {
          return http.Response('<html>action=environment __access_review</html>', 200);
        }
        if (gets == 2) {
          return http.Response('<html data-challenge="c1" data-distance="12"></html>', 403);
        }
        return http.Response(
          '<rss><channel><item><title>Windows 11 patch</title><link>https://bbs.pcbeta.com/thread-1.html</link></item></channel></rss>',
          200,
        );
      }),
    );
    addTearDown(client.close);
    final result = await SourceFetcher(client: client).fetch(const SourceDef(
      id: 'pcbeta-windows11',
      name: '远景',
      nameEn: 'PCBeta',
      category: SourceCategory.industry,
      access: SourceAccess.direct,
      type: SourceType.hot,
      url: 'https://bbs.pcbeta.com',
      home: 'https://bbs.pcbeta.com',
      intervalMinutes: 30,
    ));
    expect(result.status, 'ok');
    expect(result.items.single.title, 'Windows 11 patch');
  });

  test('fetchReadable reads the page when the reader service returns only a short blurb', () async {
    const page = 'https://aihot.news/items/abc';
    final article = List.filled(12, 'The laboratories borrowed RoPE and then wrote down the lineage.').join(' ');
    final client = FetchClient(
      client: MockClient((request) async {
        if (request.url.host == 'r.jina.ai') {
          return http.Response('Title: Blurb\n\nMarkdown Content:\n\nJust a short blurb.', 200);
        }
        return http.Response('<article><p>$article</p></article>', 200);
      }),
    );
    addTearDown(client.close);
    final result = await fetchReadable(
      client,
      page,
      seedHtml: '<p>${List.filled(30, '摘要').join('')}</p>',
      preferRemote: true,
    );
    expect(result.status, 'ok');
    expect(result.text, contains('borrowed RoPE'));
  });

  test('fetchReadable reports fail when the remote errors and the seed is empty', () async {
    final client = FetchClient(
      client: MockClient((request) async => http.Response('blocked', 500)),
    );
    addTearDown(client.close);
    final result = await fetchReadable(
      client,
      'https://example.com/post',
      seedHtml: '',
      preferRemote: true,
    );
    expect(result.status, 'fail');
    expect(result.text, isEmpty);
  });

  test('a 36Kr flash time is a real publish time', () {
    final now = DateTime(2026, 12, 16, 16, 30);
    expect(kr36RelativeTime('刚刚', now), now);
    expect(kr36RelativeTime('14分钟前', now), now.subtract(const Duration(minutes: 14)));
    expect(kr36RelativeTime('6小时前', now), now.subtract(const Duration(hours: 6)));
    expect(kr36RelativeTime('账号设置', now), isNull);
  });

  test('a 36Kr flash keeps the item and drops the site chrome', () {
    const html = '''
      <html><head>
        <meta property="og:image" content="https://img.36krcdn.com/20191024/v2_1571894049839_img_jpg">
      </head><body>
        <div class="kr-header"><a href="https://www.36kr.com/usercenter/account-password">账号设置</a>退出登录</div>
        <div class="kr-channel-nav"><a href="https://36kr.com/auto">36氪Auto</a>搜索</div>
        <div class="kr-newsflash-detaile-content">
          <div class="item-other"><div class="share-code"><img class="qrcode" src="https://img.36krcdn.com/qr.png"></div>意见反馈</div>
          <div class="item-desc"><pre class="pre-item-des">36氪获悉，火山引擎总裁回应视频模型竞争，表示不存在价格战，视频模型版权保护成为核心。<a href="https://example.com/source">原文链接</a></pre></div>
        </div>
        <div class="kr-newsflash-detaile-rightlist">
          <a href="https://www.36kr.com/newsflashes/1">GPT-6.3 Astra面世，20小时前</a>
        </div>
        <main><p>账号设置我的关注我的收藏申请的项目退出登录。搜索。36氪Auto 数字时氪 未来消费。</p></main>
      </body></html>
    ''';
    final text = extractReadableHtml(html, url: 'https://www.36kr.com/newsflashes/4114640133211911');
    expect(text, contains('火山引擎总裁'));
    expect(text, contains('[原文链接](https://example.com/source)'));
    expect(text.contains('账号设置'), isFalse);
    expect(text.contains('36氪Auto'), isFalse);
    expect(text.contains('Astra'), isFalse);
    expect(text.contains('意见反馈'), isFalse);
    expect(text.contains('qr.png'), isFalse);
    expect(text.contains('1571894049839'), isFalse);
    expect(text.contains('```'), isFalse);
  });

  test('a 36Kr challenge cookie solves the published proof', () {
    const json = '{"v":{"a":"zDvJAf2bm8Ey1A5tJscbOMPD+YTpk9R7kkW0wgzXFoU=","b":1797395847,"c":"Mr7F+CONLCKMYv4LnWbzzmj1awz6PKvMGR7Bgg5AyE8=","e":"Rv7nCQ4C1-dtN4xAc63LmA"},"s":"9vAn0lkSCuFzX8Gu01tOPgKon7Kwix5BW4rJB5p+XNU="}';
    final html = "atob('${base64Encode(utf8.encode(json))}')";
    final cookie = kr36WafCookie(html);
    expect(cookie, isNotNull);
    final solved = jsonDecode(utf8.decode(base64Decode(cookie!)));
    expect(solved['d'], 'OA==');
  });

  test('an HF paper keeps the abstract and figure, not the avatar', () {
    final text = hfPaperMarkdown({
      'summary': 'A model grows a world as the camera moves through it.',
      'authors': [
        {'name': 'Ada', 'hidden': false},
        {'name': 'hidden one', 'hidden': true},
      ],
      'mediaUrls': [
        'https://cdn-uploads.huggingface.co/figure.png',
        'https://cdn-uploads.huggingface.co/clip.mp4',
      ],
    });
    final blocks = readerBlocks(text);
    expect(blocks.map((block) => block.plain).join('\n'), contains('Ada'));
    expect(blocks.map((block) => block.plain).join('\n'), isNot(contains('hidden one')));
    expect(text, contains('A model grows'));
    expect(blocks.where((block) => block.imageUrl != null).map((block) => block.imageUrl), [
      'https://cdn-uploads.huggingface.co/figure.png',
    ]);
    expect(readerBlocks('-\n\nThe result holds.\n\n—').map((block) => block.plain), ['The result holds.']);
  });

  test('a video glued to its poster still plays', () {
    const line =
        '![image](https://aihot.news/api/img-proxy?u=https%3A%2F%2Fpbs.twimg.com%2Fthumb.jpg&mode=thumb&sig=abc)[video](https://aihot.news/api/img-proxy?u=https%3A%2F%2Fvideo.twimg.com%2Fclip.mp4&mode=x-video&sig=def)[在 X 查看原视频](https://x.com/i/status/2133221269218926723)';
    final blocks = readerBlocks(line);
    final video = blocks.where((block) => block.kind == ReaderBlockKind.video).single;
    expect(video.imageUrl, contains('thumb.jpg'));
    expect(video.videoUrl, contains('clip.mp4'));
    expect(blocks.last.plain, contains('在 X 查看原视频'));
  });

  test('an X status video replaces the lone poster and prefers a mid-size mp4', () {
    final clips = xStatusClips({
      'tweet': {
        'media': {
          'videos': [
            {
              'thumbnail_url': 'https://pbs.twimg.com/media/poster.jpg',
              'variants': [
                {'url': 'https://video.twimg.com/clip.m3u8', 'content_type': 'application/x-mpegURL', 'bitrate': 0},
                {'url': 'https://video.twimg.com/small.mp4', 'content_type': 'video/mp4', 'bitrate': 256000},
                {'url': 'https://video.twimg.com/mid.mp4', 'content_type': 'video/mp4', 'bitrate': 2176000},
                {'url': 'https://video.twimg.com/huge.mp4', 'content_type': 'video/mp4', 'bitrate': 10368000},
              ],
            },
          ],
        },
      },
    });
    expect(clips.single.videoUrl, 'https://video.twimg.com/mid.mp4');
    const article = '''
Kling 4.5 Preview is now available.

![image](https://aihot.news/api/img-proxy?u=poster)

来源：Kling AI

🔗 阅读原文 https://x.com/Kling_ai/status/2133128956073120079
''';
    final text = withXStatusVideos(article, clips);
    final video = readerBlocks(text).where((block) => block.kind == ReaderBlockKind.video).single;
    expect(video.imageUrl, 'https://aihot.news/api/img-proxy?u=poster');
    expect(video.videoUrl, 'https://video.twimg.com/mid.mp4');
    expect(text.contains('![image]('), isFalse);
    expect(xStatusIds(article), ['2133128956073120079']);
  });

  test('an AIHOT api item keeps the public item address', () {
    final item = aihotItemFromMap('aihot', {
      'title': '豆包 Seed ASR 2.5',
      'summary': '登上语音榜',
      'publishedAt': '2026-12-25T11:30:00.000Z',
      'links': {'aihot': 'https://aihot.news/items/abc', 'original': 'https://example.com/story'},
    });
    expect(item, isNotNull);
    expect(item!.title, '豆包 Seed ASR 2.5');
    expect(item.url, 'https://aihot.news/items/abc');
    expect(item.summary, '登上语音榜');
    expect(item.pubDate!.toUtc().toIso8601String(), '2026-12-25T11:30:00.000Z');
    expect(aihotItemFromMap('aihot', {'title': '缺链接'}), isNull);
  });
}
