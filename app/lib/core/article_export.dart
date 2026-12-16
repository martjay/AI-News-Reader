import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_selector/file_selector.dart';
import 'package:image/image.dart' as img;
import 'package:news_core/news_core.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

enum ArticleExportFormat { markdown, html, docx, pdf }

class ArticleExport {
  const ArticleExport({
    required this.title,
    required this.originalTitle,
    required this.url,
    required this.kicker,
    required this.body,
    required this.bodyZh,
  });

  final String title;
  final String originalTitle;
  final String url;
  final String kicker;
  final String body;
  final String bodyZh;
}

class ExportFile {
  const ExportFile({required this.name, required this.bytes, required this.extension, required this.label});

  final String name;
  final Uint8List bytes;
  final String extension;
  final String label;
}

class ExportPiece {
  const ExportPiece.text(
    this.text, {
    this.heading = 0,
    this.quote = false,
    this.bullet = false,
    this.code = false,
  })  : imageUrl = null,
        rows = null;

  const ExportPiece.image(this.imageUrl)
      : text = '',
        heading = 0,
        quote = false,
        bullet = false,
        code = false,
        rows = null;

  const ExportPiece.table(this.rows)
      : text = '',
        imageUrl = null,
        heading = 0,
        quote = false,
        bullet = false,
        code = false;

  final String text;
  final String? imageUrl;
  final List<List<String>>? rows;
  final int heading;
  final bool quote;
  final bool bullet;
  final bool code;
}

List<ExportPiece> articlePieces(String body, String bodyZh) {
  final original = readerBlocks(body);
  final translated = bodyZh.trim().isEmpty ? const <ReaderBlock>[] : readerBlocks(bodyZh);
  if (translated.isEmpty) return original.map(_pieceFromBlock).whereType<ExportPiece>().toList();
  final count = translated.length > original.length ? translated.length : original.length;
  final out = <ExportPiece>[];
  for (var i = 0; i < count; i++) {
    final zh = i < translated.length ? translated[i] : null;
    final source = i < original.length ? original[i] : null;
    final image = zh?.imageUrl ?? source?.imageUrl;
    if (image != null && image.isNotEmpty) {
      out.add(ExportPiece.image(image));
      continue;
    }
    final table = zh?.kind == ReaderBlockKind.table ? zh?.rows : source?.rows;
    if (table != null && table.isNotEmpty) {
      out.add(ExportPiece.table(table));
      continue;
    }
    final zhPiece = zh == null ? null : _pieceFromBlock(zh);
    final sourcePiece = source == null ? null : _pieceFromBlock(source, quote: true);
    if (zhPiece != null) out.add(zhPiece);
    if (sourcePiece != null && sourcePiece.text != zhPiece?.text) out.add(sourcePiece);
  }
  return out;
}

ExportPiece? _pieceFromBlock(ReaderBlock block, {bool quote = false}) {
  if (block.kind == ReaderBlockKind.table && block.rows != null) {
    return ExportPiece.table(block.rows!);
  }
  if (block.kind == ReaderBlockKind.video) {
    final poster = block.imageUrl;
    if (poster == null || poster.isEmpty) return null;
    return ExportPiece.image(poster);
  }
  if (block.kind == ReaderBlockKind.image) {
    final url = block.imageUrl;
    if (url == null || url.isEmpty) return null;
    return ExportPiece.image(url);
  }
  final text = block.plain.trim();
  if (text.isEmpty) return null;
  return ExportPiece.text(
    text,
    heading: block.kind == ReaderBlockKind.heading ? block.headingLevel : 0,
    quote: quote || block.kind == ReaderBlockKind.quote,
    bullet: block.kind == ReaderBlockKind.bullet,
    code: block.kind == ReaderBlockKind.code,
  );
}

Future<ExportFile> buildArticleExport(
  ArticleExport article,
  ArticleExportFormat format, {
  Future<Uint8List?> Function(String url)? loadImage,
  Future<Uint8List?> Function()? loadFont,
}) async {
  final pieces = articlePieces(article.body, article.bodyZh);
  final images = <String, Uint8List>{};
  if (format == ArticleExportFormat.docx || format == ArticleExportFormat.pdf) {
    final load = loadImage ?? _downloadImage;
    for (final piece in pieces) {
      final url = piece.imageUrl;
      if (url == null || images.containsKey(url)) continue;
      final bytes = await load(url);
      final jpeg = bytes == null ? null : _asJpeg(bytes);
      if (jpeg != null) images[url] = jpeg;
    }
  }
  final stem = _fileStem(article.title);
  return switch (format) {
    ArticleExportFormat.markdown => ExportFile(
        name: '$stem.md',
        bytes: Uint8List.fromList(utf8.encode(_markdown(article, pieces))),
        extension: 'md',
        label: 'Markdown',
      ),
    ArticleExportFormat.html => ExportFile(
        name: '$stem.html',
        bytes: Uint8List.fromList(utf8.encode(_html(article, pieces))),
        extension: 'html',
        label: 'HTML',
      ),
    ArticleExportFormat.docx => ExportFile(
        name: '$stem.docx',
        bytes: _docx(article, pieces, images),
        extension: 'docx',
        label: 'Word',
      ),
    ArticleExportFormat.pdf => ExportFile(
        name: '$stem.pdf',
        bytes: await _pdf(article, pieces, images, loadFont: loadFont),
        extension: 'pdf',
        label: 'PDF',
      ),
  };
}

Future<String?> saveArticleExport(ArticleExport article, ArticleExportFormat format) async {
  final file = await buildArticleExport(article, format);
  final path = await _savePath(file);
  if (path == null) return null;
  await File(path).writeAsBytes(file.bytes, flush: true);
  return path;
}

String _markdown(ArticleExport article, List<ExportPiece> pieces) {
  final buf = StringBuffer()
    ..writeln('# ${article.title.trim()}')
    ..writeln();
  if (article.originalTitle.trim().isNotEmpty && article.originalTitle.trim() != article.title.trim()) {
    buf
      ..writeln(article.originalTitle.trim())
      ..writeln();
  }
  if (article.kicker.trim().isNotEmpty) buf.writeln(article.kicker.trim());
  if (article.url.trim().isNotEmpty) buf.writeln(article.url.trim());
  buf.writeln();
  for (final piece in pieces) {
    final url = piece.imageUrl;
    final table = piece.rows;
    if (table != null) {
      buf.writeln(_markdownTable(table));
    } else if (url != null) {
      buf.writeln('![image]($url)');
    } else if (piece.code) {
      buf.writeln('```\n${piece.text}\n```');
    } else if (piece.heading > 0) {
      buf.writeln('${'#' * piece.heading} ${piece.text}');
    } else if (piece.bullet) {
      buf.writeln('- ${piece.text}');
    } else if (piece.quote) {
      buf.writeln('> ${piece.text}');
    } else {
      buf.writeln(piece.text);
    }
    buf.writeln();
  }
  return buf.toString().trimRight();
}

String _html(ArticleExport article, List<ExportPiece> pieces) {
  final buf = StringBuffer()
    ..writeln('<!DOCTYPE html>')
    ..writeln('<html lang="zh-CN"><head><meta charset="utf-8">')
    ..writeln('<title>${_escapeHtml(article.title)}</title>')
    ..writeln('<style>body{font-family:"Segoe UI","Microsoft YaHei",sans-serif;max-width:920px;margin:40px auto;line-height:1.7;padding:0 20px}')
    ..writeln('img{max-width:100%;height:auto} .original{color:#666} pre{white-space:pre-wrap}')
    ..writeln('table{border-collapse:collapse;width:100%;margin:16px 0;table-layout:auto}')
    ..writeln('th,td{border:1px solid #c5c5c5;padding:8px 10px;vertical-align:top;text-align:left}')
    ..writeln('th{background:#f3f1ec;font-weight:600}</style></head><body>')
    ..writeln('<h1>${_escapeHtml(article.title)}</h1>');
  if (article.originalTitle.trim().isNotEmpty && article.originalTitle.trim() != article.title.trim()) {
    buf.writeln('<p class="original">${_escapeHtml(article.originalTitle)}</p>');
  }
  if (article.kicker.trim().isNotEmpty) buf.writeln('<p>${_escapeHtml(article.kicker)}</p>');
  if (article.url.trim().isNotEmpty) {
    final url = _escapeHtml(article.url);
    buf.writeln('<p><a href="$url">$url</a></p>');
  }
  for (final piece in pieces) {
    final url = piece.imageUrl;
    if (piece.rows != null) {
      buf.writeln(_htmlTable(piece.rows!));
    } else if (url != null) {
      buf.writeln('<p><img src="${_escapeHtml(url)}" alt=""></p>');
    } else if (piece.code) {
      buf.writeln('<pre>${_escapeHtml(piece.text)}</pre>');
    } else if (piece.heading > 0) {
      final level = piece.heading.clamp(1, 3) + 1;
      buf.writeln('<h$level>${_escapeHtml(piece.text)}</h$level>');
    } else if (piece.bullet) {
      buf.writeln('<p>• ${_escapeHtml(piece.text)}</p>');
    } else {
      buf.writeln('<p${piece.quote ? ' class="original"' : ''}>${_escapeHtml(piece.text)}</p>');
    }
  }
  buf.writeln('</body></html>');
  return buf.toString();
}

Uint8List _docx(ArticleExport article, List<ExportPiece> pieces, Map<String, Uint8List> images) {
  final body = StringBuffer();
  void paragraph(String text, {bool quote = false, bool heading = false}) {
    final size = heading ? '32' : '22';
    final color = quote ? ' w:color="666666"' : '';
    body.writeln(
      '<w:p><w:pPr><w:spacing w:after="160"/></w:pPr><w:r><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:eastAsia="微软雅黑"/>$color<w:sz w:val="$size"/></w:rPr><w:t xml:space="preserve">${_escapeXml(text)}</w:t></w:r></w:p>',
    );
  }

  paragraph(article.title, heading: true);
  if (article.originalTitle.trim().isNotEmpty && article.originalTitle.trim() != article.title.trim()) {
    paragraph(article.originalTitle, quote: true);
  }
  if (article.kicker.trim().isNotEmpty) paragraph(article.kicker, quote: true);
  if (article.url.trim().isNotEmpty) paragraph(article.url);
  final rels = StringBuffer()
    ..writeln(
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">',
    );
  var imageId = 0;
  final overrides = StringBuffer();
  for (final piece in pieces) {
    if (piece.rows != null) {
      body.writeln(_docxTable(piece.rows!));
      continue;
    }
    final url = piece.imageUrl;
    final bytes = url == null ? null : images[url];
    if (url != null && bytes != null) {
      imageId++;
      final name = 'image$imageId.jpg';
      rels.writeln(
        '<Relationship Id="rId$imageId" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/$name"/>',
      );
      overrides.writeln(
        '<Override PartName="/word/media/$name" ContentType="image/jpeg"/>',
      );
      body.writeln(
        '<w:p><w:r><w:pict><v:shape style="width:468pt;height:280pt"><v:imagedata r:id="rId$imageId" o:title=""/></v:shape></w:pict></w:r></w:p>',
      );
      continue;
    }
    if (url != null) {
      paragraph(url);
      continue;
    }
    final prefix = piece.bullet ? '• ' : '';
    paragraph('$prefix${piece.text}', quote: piece.quote, heading: piece.heading > 0);
  }
  rels.writeln('</Relationships>');
  final document = '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:v="urn:schemas-microsoft-com:vml" xmlns:o="urn:schemas-microsoft-com:office:office"><w:body>
${body.toString()}
</w:body></w:document>
''';
  final contentTypes = '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Default Extension="jpg" ContentType="image/jpeg"/>${overrides.toString()}<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>
''';
  final rootRels = '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>
''';
  final archive = Archive()
    ..addFile(ArchiveFile.string('[Content_Types].xml', contentTypes))
    ..addFile(ArchiveFile.string('_rels/.rels', rootRels))
    ..addFile(ArchiveFile.string('word/document.xml', document))
    ..addFile(ArchiveFile.string('word/_rels/document.xml.rels', rels.toString()));
  imageId = 0;
  for (final piece in pieces) {
    final bytes = piece.imageUrl == null ? null : images[piece.imageUrl!];
    if (bytes == null) continue;
    imageId++;
    archive.addFile(ArchiveFile('word/media/image$imageId.jpg', bytes.length, bytes));
  }
  final encoded = ZipEncoder().encode(archive);
  return Uint8List.fromList(encoded);
}

Future<Uint8List> _pdf(
  ArticleExport article,
  List<ExportPiece> pieces,
  Map<String, Uint8List> images, {
  Future<Uint8List?> Function()? loadFont,
}) async {
  final fontBytes = await (loadFont ?? _readCjkFont)();
  final font = fontBytes == null ? null : pw.Font.ttf(ByteData.sublistView(fontBytes));
  final base = font == null ? pw.TextStyle(fontSize: 11) : pw.TextStyle(font: font, fontSize: 11);
  final doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      build: (context) {
        final widgets = <pw.Widget>[
          pw.Text(article.title, style: base.copyWith(fontSize: 18)),
          pw.SizedBox(height: 8),
        ];
        if (article.originalTitle.trim().isNotEmpty && article.originalTitle.trim() != article.title.trim()) {
          widgets.add(pw.Text(article.originalTitle, style: base.copyWith(color: PdfColors.grey700)));
        }
        if (article.kicker.trim().isNotEmpty) {
          widgets.add(pw.Text(article.kicker, style: base.copyWith(fontSize: 9, color: PdfColors.grey700)));
        }
        if (article.url.trim().isNotEmpty) widgets.add(pw.Text(article.url, style: base.copyWith(fontSize: 9)));
        widgets.add(pw.SizedBox(height: 12));
        for (final piece in pieces) {
          if (piece.rows != null) {
            widgets.add(
              pw.Table(
                border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
                children: [
                  for (final row in piece.rows!)
                    pw.TableRow(
                      children: [
                        for (final cell in row)
                          pw.Padding(
                            padding: const pw.EdgeInsets.all(4),
                            child: pw.Text(cell, style: base.copyWith(fontSize: 9)),
                          ),
                      ],
                    ),
                ],
              ),
            );
            widgets.add(pw.SizedBox(height: 10));
            continue;
          }
          final url = piece.imageUrl;
          final bytes = url == null ? null : images[url];
          if (bytes != null) {
            widgets.add(pw.Image(pw.MemoryImage(bytes), fit: pw.BoxFit.contain));
            widgets.add(pw.SizedBox(height: 10));
            continue;
          }
          if (url != null) {
            widgets.add(pw.Text(url, style: base.copyWith(fontSize: 9)));
            continue;
          }
          widgets.add(
            pw.Padding(
              padding: pw.EdgeInsets.only(left: piece.quote || piece.bullet ? 12 : 0, bottom: 8),
              child: pw.Text(
                piece.bullet ? '• ${piece.text}' : piece.text,
                style: base.copyWith(
                  fontSize: piece.heading > 0 ? 14 : 11,
                  color: piece.quote ? PdfColors.grey700 : PdfColors.black,
                ),
              ),
            ),
          );
        }
        return widgets;
      },
    ),
  );
  return doc.save();
}

Future<Uint8List?> _downloadImage(String url) async {
  final client = FetchClient(timeout: const Duration(seconds: 20));
  try {
    final bytes = await client.getBytes(url, headers: const {
      'Accept': 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
    });
    return Uint8List.fromList(bytes);
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

Uint8List? _asJpeg(Uint8List bytes) {
  if (bytes.length >= 2 && bytes[0] == 0xff && bytes[1] == 0xd8) return bytes;
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  return Uint8List.fromList(img.encodeJpg(decoded, quality: 82));
}

Uint8List? _cachedFont;

Future<Uint8List?> _readCjkFont() async {
  if (_cachedFont != null) return _cachedFont;
  const paths = [
    r'C:\Windows\Fonts\simhei.ttf',
    r'C:\Windows\Fonts\msyh.ttf',
    r'C:\Windows\Fonts\simsun.ttc',
    '/System/Library/Fonts/Supplemental/Songti.ttc',
    '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc',
  ];
  for (final path in paths) {
    final file = File(path);
    if (!await file.exists()) continue;
    try {
      final bytes = await file.readAsBytes();
      if (bytes.length < 1024) continue;
      _cachedFont = bytes;
      return bytes;
    } catch (_) {}
  }
  return null;
}

Future<String?> _savePath(ExportFile file) async {
  if (Platform.isAndroid || Platform.isIOS) {
    final dir = await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
    return '${dir.path}${Platform.pathSeparator}${file.name}';
  }
  final location = await getSaveLocation(
    suggestedName: file.name,
    acceptedTypeGroups: [
      XTypeGroup(label: file.label, extensions: [file.extension]),
    ],
  );
  return location?.path;
}

String _fileStem(String title) {
  var stem = title.replaceAll(RegExp(r'[\\/:*?"<>|\n\r]+'), ' ').trim();
  stem = stem.replaceAll(RegExp(r'\s+'), ' ');
  if (stem.length > 72) stem = stem.substring(0, 72).trim();
  return stem.isEmpty ? 'news' : stem;
}

String _markdownTable(List<List<String>> rows) {
  String line(List<String> cells) => '| ${cells.join(' | ')} |';
  final buf = StringBuffer()
    ..writeln(line(rows.first))
    ..writeln('| ${List.filled(rows.first.length, '---').join(' | ')} |');
  for (final row in rows.skip(1)) {
    buf.writeln(line(row));
  }
  return buf.toString().trimRight();
}

String _htmlTable(List<List<String>> rows) {
  final buf = StringBuffer('<table>');
  for (var r = 0; r < rows.length; r++) {
    final tag = r == 0 ? 'th' : 'td';
    buf.write('<tr>');
    for (final cell in rows[r]) {
      buf.write('<$tag>${_escapeHtml(cell)}</$tag>');
    }
    buf.write('</tr>');
  }
  buf.write('</table>');
  return buf.toString();
}

String _docxTable(List<List<String>> rows) {
  final cols = rows.fold<int>(0, (n, row) => row.length > n ? row.length : n);
  if (cols == 0) return '';
  const tableWidth = 9360;
  final colWidth = tableWidth ~/ cols;
  final buf = StringBuffer('<w:tbl><w:tblPr><w:tblW w:w="5000" w:type="pct"/>');
  buf.write('<w:tblBorders>');
  for (final edge in ['top', 'left', 'bottom', 'right', 'insideH', 'insideV']) {
    buf.write('<w:$edge w:val="single" w:sz="4" w:space="0" w:color="B7B1A8"/>');
  }
  buf.write('</w:tblBorders></w:tblPr><w:tblGrid>');
  for (var c = 0; c < cols; c++) {
    buf.write('<w:gridCol w:w="$colWidth"/>');
  }
  buf.write('</w:tblGrid>');
  for (var r = 0; r < rows.length; r++) {
    buf.write('<w:tr>');
    for (var c = 0; c < cols; c++) {
      final cell = c < rows[r].length ? rows[r][c] : '';
      final bold = r == 0 ? '<w:b/>' : '';
      final fill = r == 0 ? '<w:shd w:val="clear" w:color="auto" w:fill="F3F1EC"/>' : '';
      buf.write(
        '<w:tc><w:tcPr><w:tcW w:w="$colWidth" w:type="dxa"/>$fill</w:tcPr><w:p><w:r><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:eastAsia="微软雅黑"/>$bold<w:sz w:val="20"/></w:rPr><w:t xml:space="preserve">${_escapeXml(cell)}</w:t></w:r></w:p></w:tc>',
      );
    }
    buf.write('</w:tr>');
  }
  buf.write('</w:tbl>');
  return buf.toString();
}

String _escapeHtml(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _escapeXml(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');
