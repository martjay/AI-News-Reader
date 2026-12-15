import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_news_reader/core/article_export.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  const article = ArticleExport(
    title: '开源配方',
    originalTitle: 'Nibbling',
    url: 'https://example.com/nibbling',
    kicker: 'AIHOT · 1小时前',
    body: '![image](https://cdn.example.com/graph.jpg)\n\nFigure 2a. Graph Navigation.',
    bodyZh: '![image](https://cdn.example.com/graph.jpg)\n\n图 2a。图形导航。',
  );

  test('markdown and html keep the picture address once', () async {
    final markdown = await buildArticleExport(article, ArticleExportFormat.markdown);
    final html = await buildArticleExport(article, ArticleExportFormat.html);
    final md = utf8.decode(markdown.bytes);
    final page = utf8.decode(html.bytes);
    expect(md, contains('# 开源配方'));
    expect(md, contains('图 2a。图形导航。'));
    expect(md, contains('> Figure 2a. Graph Navigation.'));
    expect('![image](https://cdn.example.com/graph.jpg)'.allMatches(md), hasLength(1));
    expect(page, contains('<h1>开源配方</h1>'));
    expect(page, contains('src="https://cdn.example.com/graph.jpg"'));
    expect(page, contains('图 2a。图形导航。'));
  });

  test('word and pdf embed a fetched picture', () async {
    final jpeg = Uint8List.fromList(img.encodeJpg(img.Image(width: 2, height: 2)));
    Future<Uint8List?> load(String url) async => url.endsWith('graph.jpg') ? jpeg : null;
    final docx = await buildArticleExport(
      article,
      ArticleExportFormat.docx,
      loadImage: load,
    );
    final archive = ZipDecoder().decodeBytes(docx.bytes);
    final document = archive.findFile('word/document.xml');
    expect(document, isNotNull);
    final xml = utf8.decode(document!.content as List<int>);
    expect(xml, contains('开源配方'));
    expect(xml, contains('图 2a。图形导航。'));
    expect(archive.findFile('word/media/image1.jpg'), isNotNull);

    final pdf = await buildArticleExport(
      article,
      ArticleExportFormat.pdf,
      loadImage: load,
    );
    expect(String.fromCharCodes(pdf.bytes.take(5)), '%PDF-');
  });

  test('html and word tables keep borders and separate cells', () async {
    const table = ArticleExport(
      title: '表',
      originalTitle: '',
      url: '',
      kicker: '',
      body: '| Environment | Task |\n| --- | --- |\n| Exact Math | Solve a math problem exactly without tools |',
      bodyZh: '',
    );
    final html = utf8.decode((await buildArticleExport(table, ArticleExportFormat.html)).bytes);
    expect(html, contains('border-collapse:collapse'));
    expect(html, contains('<th>Environment</th>'));
    expect(html, contains('<td>Exact Math</td>'));
    expect(html, contains('<td>Solve a math problem exactly without tools</td>'));

    final docx = await buildArticleExport(table, ArticleExportFormat.docx);
    final archive = ZipDecoder().decodeBytes(docx.bytes);
    final xml = utf8.decode(archive.findFile('word/document.xml')!.content as List<int>);
    expect(xml, contains('w:tblBorders'));
    expect(xml, contains('Exact Math'));
    expect(xml, contains('Solve a math problem exactly without tools'));
    expect(xml, isNot(contains('Exact MathSolve')));
  });
}
