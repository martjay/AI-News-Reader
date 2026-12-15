import 'package:ai_news_reader/core/article_record.dart';
import 'package:ai_news_reader/core/tts_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:news_core/news_core.dart';

ArticleRecord _spokenRecord({
  required String title,
  String body = '',
  String titleZh = '',
  String bodyZh = '',
}) {
  return ArticleRecord(
    item: NewsItem(id: '1', sourceId: 's', title: title, url: 'https://example.com/a', summary: ''),
    titleZh: titleZh,
    body: body,
    bodyZh: bodyZh,
  );
}

void main() {
  test('packs short paragraphs until the 1400-character budget', () {
    final text = List.generate(5, (i) => '段落$i：${'字' * 40}').join('\n\n');
    final chunks = speechChunks(text);
    expect(chunks, isNotEmpty);
    expect(chunks.first.firstPart, 0);
    expect(chunks.last.lastPart, 4);
    expect(chunks.every((c) => c.text.length <= 1400), isTrue);
  });

  test('hard-splits a paragraph longer than the budget', () {
    final long = '字' * 3000;
    final chunks = speechChunks(long, maxChars: 1400);
    expect(chunks.length, 3);
    expect(chunks.every((c) => c.firstPart == 0 && c.lastPart == 0), isTrue);
    expect(chunks.map((c) => c.text).join(), long);
  });

  test('maps packed chunks back to part ranges', () {
    const text = '标题在此足够长了吧\n\n第一段正文也要足够长才不会被丢掉。\n\n第二段继续讲故事给读者听。';
    final parts = speechPartsOf(text);
    final chunks = speechChunks(text, maxChars: 80);
    expect(parts.length, 3);
    expect(chunks, isNotEmpty);
    expect(chunks.first.firstPart, 0);
    expect(chunks.last.lastPart, parts.length - 1);
  });

  test('speaksText matches only the current part range', () {
    const state = TtsState(
      status: TtsStatus.playing,
      speechParts: ['标题足够长了吧这个', '第一段正文也要足够长才不会被丢掉。', '第二段继续讲故事给读者听。'],
      partFrom: 1,
      partTo: 1,
    );
    expect(state.speaksText('第一段正文也要足够长才不会被丢掉。'), isTrue);
    expect(state.speaksText('第二段继续讲故事给读者听。'), isFalse);
    expect(state.speaksText('标题足够长了吧这个'), isFalse);
  });

  test('speaks a repeated title once', () {
    final spoken = speechTextFor(_spokenRecord(
      title: '金建希羁押期限延长',
      body: '金建希羁押期限延长\n\n财联社报道了后续进展，正文需要留在朗读里。',
    ));
    expect('金建希羁押期限延长'.allMatches(spoken).length, 1);
    expect(spoken.startsWith('金建希羁押期限延长'), isTrue);
    expect(spoken.contains('财联社报道了后续进展'), isTrue);
  });

  test('speaks a title once when the first sentence continues past it', () {
    final spoken = speechTextFor(_spokenRecord(
      title: '金建希羁押期限延长',
      body: '金建希羁押期限延长，财联社继续报道了后续进展。',
    ));
    expect('金建希羁押期限延长'.allMatches(spoken).length, 1);
    expect(spoken.contains('财联社继续报道了后续进展'), isTrue);
  });

  test('speaks the headline once when the body repeats it as a heading', () {
    const title = '蚂蚁顾进杰：医疗模型的真正考场不在榜单｜MEET2027';
    final spoken = speechTextFor(_spokenRecord(
      title: title,
      body: '# $title\n\n![image](https://www.qbitai.com/a.jpg)\n\n一水\n\n正文从这里开始讲医疗模型。',
    ));
    expect(title.allMatches(spoken).length, 1);
    expect(spoken.startsWith(title), isTrue);
    expect(spoken.contains('正文从这里开始讲医疗模型'), isTrue);
  });

  test('still speaks a title the body does not repeat', () {
    final spoken = speechTextFor(_spokenRecord(
      title: '只有这一次的标题',
      body: '正文另起一段，并不重复上面的标题内容。',
    ));
    expect(spoken.startsWith('只有这一次的标题'), isTrue);
    expect('只有这一次的标题'.allMatches(spoken).length, 1);
    expect(spoken.contains('正文另起一段'), isTrue);
  });

  test('translated speech uses the translated title once', () {
    final spoken = speechTextFor(_spokenRecord(
      title: 'English headline',
      titleZh: '中文标题在这里',
      body: 'English body that is long enough to count as the original article.',
      bodyZh: '中文标题在这里。\n\n译文正文继续往下读，不要再念一遍标题。',
    ));
    expect('中文标题在这里'.allMatches(spoken).length, 1);
    expect(spoken.contains('English'), isFalse);
    expect(spoken.contains('译文正文继续往下读'), isTrue);
  });

  test('clock formatting is mm:ss', () {
    expect(formatTtsClock(Duration.zero), '0:00');
    expect(formatTtsClock(const Duration(seconds: 5)), '0:05');
    expect(formatTtsClock(const Duration(minutes: 2, seconds: 9)), '2:09');
  });
}
