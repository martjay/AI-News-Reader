import 'dart:async';
import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import 'fetch_client.dart';
import 'hf_paper.dart';
import 'kr36.dart';
import 'readable_sites.dart';
import 'x_status.dart';

class ReadableArticle {
  const ReadableArticle({
    required this.text,
    this.status = 'ok',
  });

  final String text;
  final String status;

  bool get ok => status == 'ok' && text.trim().length >= 80;

  static const empty = ReadableArticle(text: '', status: 'empty');
}

final _imageMarkdown = RegExp(r'^!\[[^\]]*\]\((https?:[^)\s]+)\)$');

String? readerImageUrl(String line) {
  final m = _imageMarkdown.firstMatch(line.trim());
  return m?.group(1);
}

bool isReaderImageLine(String line) => readerImageUrl(line) != null;

String plaintextFromHtml(String raw, {String url = ''}) {
  if (raw.trim().isEmpty) return '';
  final decoded = raw
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"');
  return extractReadableHtml(decoded, url: url);
}

String? _embeddedArticleHtml(String html) {
  const key = '"body_html":"';
  final at = html.indexOf(key);
  if (at < 0) return null;
  final open = at + key.length - 1;
  var escaped = false;
  for (var i = open + 1; i < html.length; i++) {
    final char = html[i];
    if (escaped) {
      escaped = false;
      continue;
    }
    if (char == '\\') {
      escaped = true;
      continue;
    }
    if (char != '"') continue;
    try {
      final value = jsonDecode(html.substring(open, i + 1));
      if (value is String && value.length >= 80) return value;
    } catch (_) {
      return null;
    }
    return null;
  }
  return null;
}

bool _hasBodySection(String text) {
  var seen = 0;
  for (final line in text.split('\n')) {
    final t = line.trim();
    if (t.isEmpty) continue;
    seen += 1;
    if (seen > 40) return false;
    if (_bodyMarker.hasMatch(t)) return true;
  }
  return false;
}

String? _originalArticleUrl(String html, String pageUrl) {
  final pageHost = Uri.tryParse(pageUrl)?.host ?? '';
  final doc = html_parser.parse(html);
  for (final anchor in doc.querySelectorAll('a')) {
    final label = anchor.text.replaceAll(RegExp(r'\s+'), '');
    if (label != '打开原文' && label != '阅读原文' && label != '查看原文' && label != '原文') continue;
    final href = _httpUrl(anchor.attributes['href'] ?? '', pageUrl: pageUrl);
    if (href == null) continue;
    final host = Uri.tryParse(href)?.host ?? '';
    if (host.isEmpty || host == pageHost || host.endsWith('aihot.news')) continue;
    return href;
  }
  return null;
}

String extractReadableHtml(String html, {String url = ''}) {
  final embedded = _embeddedArticleHtml(html);
  final source = embedded ?? html;
  final site = siteForUrl(url);
  final extraNoise = site?.noise ?? const <RegExp>[];
  final document = html_parser.parse(source);
  _promoteNoscriptImages(document, url);
  _materializeEmbeds(document, url);
  for (final tag in ['script', 'style', 'noscript', 'iframe', 'svg', 'form', 'button', 'nav', 'footer', 'aside', 'header']) {
    document.querySelectorAll(tag).forEach((node) => node.remove());
  }
  final removeSel = [
    '[class*="footer"], [id*="footer"], [class*="copyright"], [class*="breadcrumb"], [class*="share"], [class*="icp"], [class*="sitemap"], [class*="comment"], '
        '#Bottom, #Rightbar, #Sidebar, #Top, [id*="rightbar"], [id*="sidebar"], [class*="sidebar"], [class*="site-nav"], '
        '[class*="recommend"], [class*="related"], [class*="subscribe"], [class*="newsletter"], [class*="hot-news"], '
        '[class*="hot_news"], [class*="advert"], [class*="ad-"], .ads, .ad, [class*="paywall"], [class*="cookie"]',
    if (site != null) ...site.remove,
  ].join(', ');
  for (final node in document.querySelectorAll(removeSel)) {
    if (_keepsArticlePreview(node)) continue;
    node.remove();
  }

  const generic = [
    '.topic_content',
    '.markdown_body',
    '.markdown-body',
    'article',
    '[itemprop="articleBody"]',
    '.article-content',
    '.post-content',
    '.entry-content',
    '.post-body',
    '.article__content',
    '.news-content',
    '.article-detail',
    '.detail-content',
  ];
  final targets = [
    ...?site?.selectors,
    ...generic,
  ];

  String best = '';
  var usedSiteSelector = false;
  if (site != null) {
    for (final selector in site.selectors) {
      for (final node in document.querySelectorAll(selector)) {
        final text = _blocksFromElement(node, extraNoise: extraNoise, url: url);
        if (_readableScore(text, extraNoise: extraNoise) > _readableScore(best, extraNoise: extraNoise)) {
          best = text;
          usedSiteSelector = best.length >= 80;
        }
      }
    }
  }
  final locked = site?.lock == true && best.trim().length >= 40;
  if (!locked && (!usedSiteSelector || best.length < 160)) {
    for (final selector in targets) {
      for (final node in document.querySelectorAll(selector)) {
        final text = _blocksFromElement(node, extraNoise: extraNoise, url: url);
        if (_readableScore(text, extraNoise: extraNoise) > _readableScore(best, extraNoise: extraNoise)) best = text;
      }
    }
  }

  if (!locked && best.length < 160) {
    for (final node in document.querySelectorAll('main')) {
      final text = _blocksFromElement(node, extraNoise: extraNoise, url: url);
      if (_readableScore(text, extraNoise: extraNoise) > _readableScore(best, extraNoise: extraNoise)) best = text;
    }
  }
  if (!locked && best.length < 120) {
    final fromP = _blocksFromElement(document.body, extraNoise: extraNoise, url: url);
    if (_readableScore(fromP, extraNoise: extraNoise) > _readableScore(best, extraNoise: extraNoise)) {
      best = fromP;
    }
  }

  final social = url.contains('/newsflashes') ? null : _socialImage(document, url);
  if (social != null && !best.contains(social)) {
    best = '![image]($social)\n\n$best';
  }
  return best.trim();
}

String? _socialImage(Document document, String pageUrl) {
  const selectors = [
    'meta[property="og:image"]',
    'meta[property="og:image:url"]',
    'meta[name="twitter:image"]',
  ];
  for (final selector in selectors) {
    final content = document.querySelector(selector)?.attributes['content'];
    final src = _resolveImageUrl(content, pageUrl);
    if (src.isEmpty || _isPlaceholderImage(src) || src.toLowerCase().endsWith('.svg')) continue;
    return src;
  }
  return null;
}

bool _preferReadable(String next, String current, {List<RegExp> extraNoise = const []}) {
  final nextScore = _readableScore(next, extraNoise: extraNoise);
  if (current.isEmpty) return nextScore > 0 || next.trim().isNotEmpty;
  final currentScore = _readableScore(current, extraNoise: extraNoise);
  final nextImages = '!['.allMatches(next).length;
  final currentImages = '!['.allMatches(current).length;
  if (nextImages > currentImages && nextScore >= currentScore * 0.45) return true;
  if (currentImages > nextImages && currentScore >= nextScore * 0.45) return false;
  return nextScore > currentScore;
}

int _readableScore(String text, {List<RegExp> extraNoise = const []}) {
  if (text.isEmpty || looksUnreadable(text)) return 0;
  final lines = text.split(RegExp(r'\n+')).where((e) => e.trim().isNotEmpty).toList();
  var noise = 0;
  var content = 0;
  for (final line in lines) {
    if (_noiseLine(line, extraNoise: extraNoise)) {
      noise += line.length;
    } else {
      content += line.length;
    }
  }
  return content + lines.length * 40 - noise * 3;
}

const _lazySrcAttrs = [
  'data-original',
  'data-src',
  'data-lazy-src',
  'data-actualsrc',
  'data-url',
  'data-echo',
  'data-lazyload',
  'data-image',
];

final _placeholderUrl = RegExp(
  r'(^|[^\w])(1x1|pixel|spacer|gravatar|emoji|favicon|placeholder|blank|loading|logo|icon|avatar|sprite)([^\w]|$)',
  caseSensitive: false,
);

final _thumbUrl = RegExp(r'[?&,/][wh]_\d{1,2}(?!\d)');

class _ImageCandidate {
  const _ImageCandidate(this.url, this.width);

  final String url;
  final int width;
}

void _materializeEmbeds(Document document, String pageUrl) {
  final youtube = RegExp(r'(?:youtube\.com/embed/|youtube\.com/watch\?v=|youtu\.be/)([A-Za-z0-9_-]{6,})');
  for (final iframe in document.querySelectorAll('iframe').toList()) {
    final src = iframe.attributes['src'] ?? iframe.attributes['data-src'] ?? '';
    final id = youtube.firstMatch(src)?.group(1);
    if (id == null) continue;
    final image = Element.tag('img')..attributes['src'] = 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
    final link = Element.tag('a')
      ..attributes['href'] = 'https://www.youtube.com/watch?v=$id'
      ..append(Text('YouTube'));
    iframe.replaceWith(Element.tag('p')
      ..append(image)
      ..append(Element.tag('br'))
      ..append(link));
  }
}

bool _keepsArticlePreview(Element node) {
  final cls = node.className.toLowerCase();
  if (!cls.contains('paywall') && !cls.contains('preview')) return false;
  for (final paragraph in node.querySelectorAll('p')) {
    if (paragraph.text.trim().length >= 80) return true;
  }
  return false;
}

bool _writeVideoPoster(Element node, String pageUrl, StringBuffer buf, void Function() nl) {
  final tag = node.localName ?? '';
  final poster = node.attributes['poster-image-url'] ?? node.attributes['poster'] ?? node.attributes['data-poster'];
  final videoSrc = node.attributes['video-url'] ?? (tag == 'video' ? node.attributes['src'] : null);
  final isVideo = tag == 'video' || poster != null || node.attributes.containsKey('video-url');
  if (!isVideo) return false;
  var wrote = false;
  final src = _resolveImageUrl(poster, pageUrl);
  if (src.isNotEmpty && !_decorativeImage(src) && !_isPlaceholderImage(src)) {
    nl();
    buf.write('![image]($src)');
    nl();
    wrote = true;
  }
  final href = _httpUrl(videoSrc ?? '', pageUrl: pageUrl);
  if (href != null && !_looksLikeImageFile(href)) {
    nl();
    buf.write('[video]($href)');
    nl();
    wrote = true;
  }
  return wrote;
}

bool _looksLikeImageFile(String url) {
  final path = (Uri.tryParse(url)?.path ?? url).toLowerCase();
  return path.endsWith('.jpg') ||
      path.endsWith('.jpeg') ||
      path.endsWith('.png') ||
      path.endsWith('.webp') ||
      path.endsWith('.gif') ||
      path.endsWith('.avif');
}

void _promoteNoscriptImages(Document document, String pageUrl) {
  for (final noscript in document.querySelectorAll('noscript').toList()) {
    final prev = noscript.previousElementSibling;
    if (prev != null && prev.localName == 'img' && _imageSrc(prev, pageUrl).isNotEmpty) continue;
    final parent = noscript.parent;
    if (parent == null) continue;
    final index = parent.nodes.indexOf(noscript);
    if (index < 0) continue;
    final inner = html_parser.parseFragment(noscript.text);
    var shift = 0;
    for (final img in inner.querySelectorAll('img')) {
      parent.nodes.insert(index + shift, img.clone(true));
      shift++;
    }
  }
}

bool _decorativeImage(String src) {
  final lower = src.toLowerCase();
  if (lower.endsWith('.svg') || lower.contains('.svg?')) return true;
  if (lower.contains('cdn-avatars.huggingface.co')) return true;
  if (lower.contains('huggingface_logo')) return true;
  return false;
}

String _imageSrc(Element img, String pageUrl) {
  final w = int.tryParse(img.attributes['width'] ?? '');
  final h = int.tryParse(img.attributes['height'] ?? '');
  if (w != null && h != null && w <= 8 && h <= 8) return '';
  final found = <_ImageCandidate>[];
  void consider(String? raw, {int width = 0}) {
    final src = _resolveImageUrl(raw, pageUrl);
    if (src.isEmpty || _isPlaceholderImage(src) || _decorativeImage(src)) return;
    if (found.any((candidate) => candidate.url == src)) return;
    found.add(_ImageCandidate(src, width));
  }

  for (final attr in _lazySrcAttrs) {
    consider(img.attributes[attr]);
  }
  consider(img.attributes['src']);
  final srcset = _largestSrcset(img.attributes['srcset'] ?? img.attributes['data-srcset'] ?? '');
  if (srcset != null) consider(srcset.$1, width: srcset.$2);
  final parent = img.parent;
  if (parent != null && parent.localName == 'picture') {
    for (final source in parent.children) {
      if (source.localName != 'source') continue;
      final fromSet = _largestSrcset(source.attributes['srcset'] ?? source.attributes['data-srcset'] ?? '');
      if (fromSet != null) consider(fromSet.$1, width: fromSet.$2);
      consider(source.attributes['src']);
    }
  }
  if (found.isEmpty) return '';
  final wide = found.where((candidate) => candidate.width >= 800).toList();
  if (wide.isEmpty) return found.first.url;
  wide.sort((a, b) => b.width.compareTo(a.width));
  return wide.first.url;
}

String _resolveImageUrl(String? raw, String pageUrl) {
  final value = (raw ?? '').trim();
  if (value.isEmpty || value.startsWith('data:')) return '';
  try {
    final resolved = (pageUrl.isEmpty ? Uri.parse(value) : Uri.parse(pageUrl).resolve(value)).toString();
    if (!resolved.startsWith('http')) return '';
    return resolved;
  } catch (_) {
    return '';
  }
}

bool _isPlaceholderImage(String src) => _placeholderUrl.hasMatch(src) || _thumbUrl.hasMatch(src);

(String, int)? _largestSrcset(String srcset) {
  String best = '';
  var bestW = -1;
  for (final part in srcset.split(',')) {
    final bits = part.trim().split(RegExp(r'\s+'));
    if (bits.isEmpty || bits.first.isEmpty) continue;
    var width = 0;
    if (bits.length > 1 && bits[1].endsWith('w')) {
      width = int.tryParse(bits[1].substring(0, bits[1].length - 1)) ?? 0;
    }
    if (width >= bestW) {
      bestW = width;
      best = bits.first;
    }
  }
  if (best.isEmpty) return null;
  return (best, bestW < 0 ? 0 : bestW);
}

String? _httpUrl(String raw, {String pageUrl = ''}) {
  final href = raw.trim();
  if (href.isEmpty || href.startsWith('#') || href.toLowerCase().startsWith('javascript:')) return null;
  try {
    final resolved = pageUrl.isEmpty ? Uri.parse(href) : Uri.parse(pageUrl).resolve(href);
    if (resolved.scheme != 'http' && resolved.scheme != 'https') return null;
    if (resolved.host.isEmpty) return null;
    return resolved.toString();
  } catch (_) {
    return null;
  }
}

String _blocksFromElement(Element? node, {List<RegExp> extraNoise = const [], String url = ''}) {
  if (node == null) return '';
  final buf = StringBuffer();
  var lastNl = true;
  void nl() {
    if (!lastNl) {
      buf.write('\n');
      lastNl = true;
    }
  }

  void replaceFrom(int mark, String next) {
    final head = buf.toString().substring(0, mark);
    buf
      ..clear()
      ..write(head)
      ..write(next);
  }

  void walk(Node current) {
    if (current is Text) {
      final t = current.text;
      if (t.trim().isEmpty) {
        if (t.contains('\n')) nl();
        return;
      }
      buf.write(t);
      lastNl = t.endsWith('\n');
      return;
    }
    if (current is! Element) return;
    final tag = current.localName ?? '';
    if (const {'script', 'style', 'noscript', 'iframe', 'svg', 'form', 'button', 'nav', 'footer', 'aside', 'header'}.contains(tag)) {
      return;
    }
    if (_writeVideoPoster(current, url, buf, nl)) {
      lastNl = true;
    }
    if (tag == 'img') {
      final src = _imageSrc(current, url);
      if (src.isEmpty) return;
      nl();
      buf.write('![image]($src)');
      lastNl = false;
      nl();
      return;
    }
    if (tag == 'pre' && current.classes.contains('pre-item-des')) {
      nl();
      for (final child in current.nodes) {
        walk(child);
      }
      nl();
      return;
    }
    if (tag == 'pre') {
      final code = current.text.replaceAll('\r\n', '\n').trim();
      if (code.isEmpty) return;
      nl();
      buf.write('```\n$code\n```');
      nl();
      return;
    }
    final heading = RegExp(r'^h([1-6])$').firstMatch(tag);
    if (heading != null) {
      nl();
      buf.write('${'#' * int.parse(heading.group(1)!)} ');
      for (final child in current.nodes) {
        walk(child);
      }
      nl();
      return;
    }
    if (tag == 'li') {
      nl();
      final mark = buf.length;
      for (final child in current.nodes) {
        walk(child);
      }
      final inner = buf.toString().substring(mark).replaceAll(RegExp(r'\s+'), ' ').trim();
      replaceFrom(mark, inner.isEmpty ? '' : '- $inner');
      lastNl = inner.isEmpty;
      nl();
      return;
    }
    if (tag == 'blockquote') {
      nl();
      final mark = buf.length;
      for (final child in current.nodes) {
        walk(child);
      }
      final quoted = buf
          .toString()
          .substring(mark)
          .split('\n')
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .map((line) => line.startsWith('> ') ? line : '> $line')
          .join('\n');
      replaceFrom(mark, quoted);
      lastNl = quoted.isEmpty;
      nl();
      return;
    }
    if (tag == 'a') {
      final mark = buf.length;
      for (final child in current.nodes) {
        walk(child);
      }
      final written = buf.toString().substring(mark);
      if (written.contains('![image](')) {
        lastNl = false;
        buf.write(' ');
        return;
      }
      final label = written.replaceAll(RegExp(r'\s+'), ' ').trim();
      final href = _httpUrl(current.attributes['href'] ?? '', pageUrl: url);
      if (label.isEmpty) {
        replaceFrom(mark, '');
        return;
      }
      replaceFrom(mark, href == null ? label : '[$label]($href)');
      lastNl = false;
      return;
    }
    if (tag == 'table') {
      final rows = _htmlTableRows(current);
      if (rows.isEmpty) return;
      nl();
      buf.write(_markdownTable(rows));
      lastNl = false;
      nl();
      return;
    }
    if (tag == 'strong' || tag == 'b' || tag == 'em' || tag == 'i' || tag == 'code') {
      final mark = buf.length;
      if (tag == 'code') {
        buf.write(current.text);
      } else {
        for (final child in current.nodes) {
          walk(child);
        }
      }
      final inner = buf.toString().substring(mark).trim();
      if (inner.isEmpty) {
        replaceFrom(mark, '');
        return;
      }
      final marker = tag == 'strong' || tag == 'b' ? '**' : (tag == 'code' ? '`' : '*');
      replaceFrom(mark, '$marker$inner$marker');
      lastNl = false;
      return;
    }
    final isBlock = const {
      'p', 'div', 'section', 'article', 'tr', 'td', 'th', 'br', 'figcaption', 'figure',
    }.contains(tag);
    if (isBlock) nl();
    for (final child in current.nodes) {
      walk(child);
    }
    if (isBlock) {
      nl();
    } else if (buf.isNotEmpty && !lastNl) {
      buf.write(' ');
    }
  }

  walk(node);
  return _blocks(buf.toString(), extraNoise: extraNoise);
}

bool _structuralReaderLine(String t) {
  if (RegExp(r'^#{1,6}\s+\S').hasMatch(t)) return true;
  if (RegExp(r'^[-*+]\s+\S').hasMatch(t)) return true;
  if (RegExp(r'^>\s+\S').hasMatch(t)) return true;
  if (t.contains('](http://') || t.contains('](https://')) return true;
  return false;
}

String _blocks(String raw, {List<RegExp> extraNoise = const []}) {
  final kept = <String>[];
  final lines = raw.split(RegExp(r'\r?\n'));
  var inFence = false;
  final code = StringBuffer();
  void takeLine(String line) {
    final normalized = line.replaceAll(RegExp(r'\s+'), ' ').trim();
    for (final piece in _breakReadOriginal(_unwrapTitlePrefix(normalized))) {
      final e = piece.trim();
      if (e.isEmpty) continue;
      if (_noiseLine(e, extraNoise: extraNoise)) continue;
      kept.add(e);
    }
  }

  for (final rawLine in lines) {
    final fence = rawLine.trim();
    if (fence.startsWith('```')) {
      if (inFence) {
        final body = code.toString().trimRight();
        code.clear();
        inFence = false;
        if (body.isNotEmpty) kept.add('```\n$body\n```');
      } else {
        inFence = true;
      }
      continue;
    }
    if (inFence) {
      code.writeln(rawLine.replaceAll(RegExp(r'[ \t]+$'), ''));
      continue;
    }
    takeLine(rawLine);
  }
  if (inFence && code.toString().trim().isNotEmpty) {
    kept.add('```\n${code.toString().trimRight()}\n```');
  }
  return kept.join('\n\n');
}

Iterable<String> _breakReadOriginal(String line) {
  var t = line.trim();
  if (t.isEmpty) return const [];
  final hasSource = RegExp(
    r'阅读原文|查看原文|原文链接|Read original|via\s+\S+',
    caseSensitive: false,
  ).hasMatch(t);
  String? href;
  final alreadyLinked = RegExp(r'\]\(https?://').hasMatch(t);
  if (hasSource && !alreadyLinked) {
    final url = RegExp(r'(https?://\S+)\s*$', caseSensitive: false).firstMatch(t);
    if (url != null) {
      href = url.group(1);
      t = t.substring(0, url.start).trim();
      t = t.replaceFirst(RegExp(r'[·•|]\s*$'), '').trim();
    }
  }
  // unicode: true so the class matches those two symbols, not every emoji
  // that shares their UTF-16 high surrogate.
  t = t.replaceAll(RegExp('[🔗📎]', unicode: true), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  t = t.replaceAll(
    RegExp(r'\s+(?=(阅读原文|查看原文|原文链接|Read original))', caseSensitive: false),
    '\n\n',
  );
  final out = t
      .split(RegExp(r'\n+'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
  if (href != null) out.add('🔗 $href');
  return out;
}

String _unwrapTitlePrefix(String line) {
  final m = RegExp(r'^Title:\s+(.+)$', caseSensitive: false).firstMatch(line);
  return m == null ? line : m.group(1)!.trim();
}

bool _markdownNavLine(String t) {
  if (RegExp(r'^\[\]\([^)]+\)\s*$').hasMatch(t)) return true;
  if (RegExp(r'^\*+\s*\[[^\]]*]\([^)]+\)\s*$').hasMatch(t)) return true;
  final lone = RegExp(r'^\[([^\]]+)\]\(https?:[^)]+\)\s*$').firstMatch(t);
  if (lone == null) return false;
  final label = lone.group(1)!.replaceAll(RegExp(r'\s+'), '');
  return RegExp(
    r'^(首页|资讯|快讯|行情|日历|评论|分享|关注|登录|注册|关于|更多|详情|app|home|news|about|share|login|signup|readmore|more)$',
    caseSensitive: false,
  ).hasMatch(label);
}

String cleanReadableMarkdown(String md, {List<RegExp> extraNoise = const []}) {
  final stripped = md.replaceAllMapped(
    RegExp(r'!\[[^\]]*]\(([^)]+)\)'),
    (m) {
      final src = m.group(1)!.trim();
      if (src.startsWith('http')) return '![image]($src)';
      return '';
    },
  );
  final titleBits = <String>[];
  final bodyBits = <String>[];
  for (final raw in stripped.split(RegExp(r'\r?\n'))) {
    final t = raw.trim();
    if (t.isEmpty) continue;
    final title = RegExp(r'^Title:\s*(.+)$', caseSensitive: false).firstMatch(t);
    if (title != null) {
      final value = title.group(1)!.trim();
      if (value.isNotEmpty) titleBits.add(value);
      continue;
    }
    if (RegExp(
      r'^(URL Source|Published Time|Markdown Content|Warning)\s*:',
      caseSensitive: false,
    ).hasMatch(t)) {
      continue;
    }
    if (_markdownNavLine(t)) continue;
    bodyBits.add(t);
  }
  final body = _blocks(bodyBits.join('\n'), extraNoise: extraNoise);
  if (body.length >= 80) return body;
  final fromTitle = _blocks(titleBits.join('\n'), extraNoise: extraNoise);
  return fromTitle.length >= body.length ? fromTitle : body;
}

bool isReaderTableLine(String line) {
  final t = line.trim();
  if (!t.startsWith('|') || !t.endsWith('|')) return false;
  return '|'.allMatches(t).length >= 3;
}

List<List<String>>? readerTableRows(List<String> lines) {
  final rows = <List<String>>[];
  for (final line in lines) {
    if (!isReaderTableLine(line) || _isTableRule(line)) continue;
    final cells = _splitTableCells(line);
    if (cells == null) return null;
    rows.add(cells);
  }
  if (rows.isEmpty) return null;
  final width = rows.map((row) => row.length).reduce((a, b) => a > b ? a : b);
  if (width < 2) return null;
  for (final row in rows) {
    while (row.length < width) {
      row.add('');
    }
  }
  return rows;
}

List<List<String>> _htmlTableRows(Element table) {
  final rows = <List<String>>[];
  for (final row in table.querySelectorAll('tr')) {
    if (!_rowBelongsTo(row, table)) continue;
    final cells = row.children.where((cell) => cell.localName == 'td' || cell.localName == 'th');
    final values = cells
        .map((cell) => cell.text.replaceAll(RegExp(r'\s+'), ' ').trim().replaceAll('|', r'\|'))
        .toList();
    if (values.every((cell) => cell.isEmpty)) continue;
    rows.add(values);
  }
  if (rows.isEmpty) return rows;
  final width = rows.map((row) => row.length).reduce((a, b) => a > b ? a : b);
  if (width < 2) return const [];
  for (final row in rows) {
    while (row.length < width) {
      row.add('');
    }
  }
  return rows;
}

bool _rowBelongsTo(Element row, Element table) {
  Element? parent = row.parent;
  while (parent != null && parent != table) {
    if (parent.localName == 'table') return false;
    parent = parent.parent;
  }
  return parent == table;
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

bool _isTableRule(String line) {
  final cells = _splitTableCells(line);
  if (cells == null || cells.isEmpty) return false;
  return cells.every((cell) => RegExp(r'^:?-{3,}:?$').hasMatch(cell.trim()));
}

List<String>? _splitTableCells(String line) {
  final trimmed = line.trim();
  if (!trimmed.startsWith('|') || !trimmed.endsWith('|')) return null;
  final inner = trimmed.substring(1, trimmed.length - 1);
  final cells = <String>[];
  final buf = StringBuffer();
  for (var i = 0; i < inner.length; i++) {
    if (inner[i] == '\\' && i + 1 < inner.length && inner[i + 1] == '|') {
      buf.write('|');
      i++;
      continue;
    }
    if (inner[i] == '|') {
      cells.add(buf.toString().trim());
      buf.clear();
      continue;
    }
    buf.write(inner[i]);
  }
  cells.add(buf.toString().trim());
  return cells;
}

bool _noiseLine(String line, {List<RegExp> extraNoise = const []}) {
  final t = line.trim();
  if (isReaderImageLine(t) || isReaderTableLine(t)) return false;
  if (_markdownNavLine(t)) return true;
  if (_structuralReaderLine(t)) return false;
  if (t.length < 2) return true;
  for (final re in extraNoise) {
    if (re.hasMatch(t) && t.length < 72) return true;
  }
  if (RegExp(r'^(分享|关注|登录|注册|导读|AI评分|相关阅读|打开原站|评论|收藏|展开全文|点击加载)').hasMatch(t)) return true;
  if (RegExp(r'扫描二维码|下载.*APP|打开APP|未经授权不得转载|责任编辑[：:]|获授权转载|观点归原作者所有').hasMatch(t) &&
      t.length < 200) {
    return true;
  }
  if (RegExp(r'增值电信业务').hasMatch(t)) return true;
  if (RegExp(r'^首页\s*[>›]|Back to Articles|Collections mentioned|News from Google collection').hasMatch(t) &&
      t.length < 160) {
    return true;
  }
  if (RegExp(r'(^|\s)#[^\s#]{1,24}').allMatches(t).length >= 2 && t.length < 80) return true;
  if (RegExp(r'^\d{1,2}月\d{1,2}日').hasMatch(t) && t.length < 40) return true;
  if (RegExp(
    r'^(Subscribe|Sign up|Read more|Also Read|Related (Stories|Articles)|Follow us|Cookie)\b',
    caseSensitive: false,
  ).hasMatch(t)) {
    return true;
  }
  if (RegExp(r'The post .+ appeared first on', caseSensitive: false).hasMatch(t)) return true;
  if (RegExp(r'关于我们|网站声明|联系方式|用户反馈|网站地图|友情链接|帮助中心').hasMatch(t)) return true;
  if (RegExp(r'举报电话|举报邮箱|版权所有|著作权|备案号|ICP备|公网安备|互联网新闻信息服务').hasMatch(t)) return true;
  if (RegExp(r'京ICP|沪ICP|粤ICP|浙ICP|苏ICP|京公网安备|沪公网').hasMatch(t)) return true;
  if (RegExp(r'本文已被查看|常见问题|点击这里|新浪微博分享|微信扫一扫').hasMatch(t)) return true;
  if (RegExp(r'请不要在回答技术问题|复制粘贴 AI|AI 生成的内容').hasMatch(t)) return true;
  if (RegExp(r'^(URL Source|Published Time|Markdown Content|Warning)\s*:', caseSensitive: false).hasMatch(t)) {
    return true;
  }
  if (_markdownNavLine(t)) return true;
  if (RegExp(
    r'No Comments Yet|powered by|Select Language|Online Highest|Do have faith',
    caseSensitive: false,
  ).hasMatch(t)) {
    return true;
  }
  if (RegExp(r'^VERSION\s*:', caseSensitive: false).hasMatch(t)) return true;
  if (RegExp(r'\bUTC\s+\d{1,2}:\d{2}\b').hasMatch(t) && t.length < 160) return true;
  if (RegExp(r'(Just Now|\d+\s*(views|replies|comments))\b', caseSensitive: false).hasMatch(t) && t.length < 80) {
    return true;
  }
  if (RegExp(
    r'\b(About|Help|Advertise|Privacy|FAQ|Terms|API|Blog)\b.*\b(About|Help|Advertise|Privacy|FAQ|Terms|API|Blog)\b',
    caseSensitive: false,
  ).hasMatch(t)) {
    return true;
  }
    if (_stampLine.hasMatch(t)) return false;
    if (RegExp(r'^https?://\S+$').hasMatch(t)) return true;
  if (RegExp(r'^\d{4}[-年/]\d{1,2}[-月/]\d{1,2}').hasMatch(t) && t.length < 48) return true;
  if (RegExp(r'editor@|copyright|©|All rights reserved', caseSensitive: false).hasMatch(t) && t.length < 180) {
    return true;
  }
  if ('|'.allMatches(t).length >= 3) return true;
  if ('·'.allMatches(t).length >= 3 && t.length < 280) return true;
  return false;
}

List<String> splitReaderParagraphs(String text) {
  var normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  if (!normalized.contains('\n') && normalized.length > 240) {
    normalized = normalized.replaceAll(RegExp(r'。\s*'), '。\n');
  }
  return normalized
      .split(RegExp(r'\n+'))
      .expand(_breakReadOriginal)
      .expand(_splitImageLines)
      .expand(_splitVideoLines)
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
}

Iterable<String> _splitVideoLines(String line) {
  final re = RegExp(r'\[video\]\((https?:[^)\s]+)\)');
  if (!re.hasMatch(line)) return [line];
  final out = <String>[];
  var start = 0;
  for (final match in re.allMatches(line)) {
    final before = line.substring(start, match.start).trim();
    if (before.isNotEmpty) out.add(before);
    out.add(match.group(0)!);
    start = match.end;
  }
  final after = line.substring(start).trim();
  if (after.isNotEmpty) out.add(after);
  return out;
}

Iterable<String> _splitImageLines(String line) {
  final re = RegExp(r'!\[[^\]]*\]\(https?:[^)]+\)');
  if (!re.hasMatch(line)) return [line];
  final out = <String>[];
  var start = 0;
  for (final m in re.allMatches(line)) {
    final before = line.substring(start, m.start).trim();
    if (before.isNotEmpty) out.add(before);
    out.add('![image](${RegExp(r'\((https?:[^)]+)\)').firstMatch(m.group(0)!)?.group(1) ?? ''})');
    start = m.end;
  }
  final after = line.substring(start).trim();
  if (after.isNotEmpty) out.add(after);
  return out.where((e) => e != '![image]()');
}

bool looksUnreadable(String text) {
  final t = text.trim();
  if (t.isEmpty) return true;
  if (t.contains('_waf_') || t.contains('"waf"')) return true;
  if (t.startsWith('{') && t.contains('"')) return true;
  if (t.startsWith('[') && t.contains('{')) return true;
  if (t.length > 2000 && '{'.allMatches(t).length > 20 && '"'.allMatches(t).length > 40) {
    return true;
  }
  if (RegExp(r'\uFFFD\uFFFD').hasMatch(t)) return true;
  if (RegExp(
        r'Just a moment|Attention Required!|cf-browser-verification|Enable JavaScript and cookies|人机验证|访问触发保护|请完成验证',
        caseSensitive: false,
      ).hasMatch(t) &&
      t.length < 2000) {
    return true;
  }
  return false;
}

enum ReaderBlockKind { paragraph, heading, bullet, quote, code, image, video, table }

class ReaderSpan {
  const ReaderSpan(this.text, {this.bold = false, this.italic = false, this.code = false, this.href});

  final String text;
  final bool bold;
  final bool italic;
  final bool code;
  final String? href;
}

class ReaderBlock {
  const ReaderBlock({
    required this.plain,
    required this.spans,
    this.kind = ReaderBlockKind.paragraph,
    this.headingLevel = 0,
    this.imageUrl,
    this.videoUrl,
    this.rows,
  });

  final String plain;
  final List<ReaderSpan> spans;
  final ReaderBlockKind kind;
  final int headingLevel;
  final String? imageUrl;
  final String? videoUrl;
  final List<List<String>>? rows;
}

final _bodyMarker = RegExp(r'^#{0,6}\s*正文(?:\s*[·•|｜/]\s*\S.{0,16})?\s*$');
final _publishStamp = RegExp(r'\d{4}-\d{2}-\d{2}(?:[ T]\d{1,2}:\d{2})?');
final _stampLine = RegExp(r'^\d{4}-\d{2}-\d{2}(?:[ T]\d{1,2}:\d{2})?$');
final _chipLine = RegExp(r'^(?:\[[^\]]{1,30}\]\(https?:[^)\s]+\)\s*){2,}$');

String stripReaderChrome(String text) {
  final lines = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
  var seen = 0;
  var marker = -1;
  for (var i = 0; i < lines.length; i++) {
    final t = lines[i].trim();
    if (t.isEmpty) continue;
    seen += 1;
    if (seen > 40) break;
    if (_bodyMarker.hasMatch(t)) {
      marker = i;
      break;
    }
  }
  final kept = marker < 0 ? lines : _prefaceStamp(lines.sublist(0, marker)) + lines.sublist(marker + 1);
  return kept.sublist(0, _withoutTrailingChips(kept)).join('\n').trim();
}

List<String> _prefaceStamp(List<String> preface) {
  final match = _publishStamp.firstMatch(preface.join('\n'));
  if (match == null) return const [];
  return [match.group(0)!.replaceFirst('T', ' '), ''];
}

int _withoutTrailingChips(List<String> lines) {
  var end = lines.length;
  while (end > 0 && lines[end - 1].trim().isEmpty) {
    end -= 1;
  }
  while (end > 0 && _isChipLine(lines[end - 1].trim())) {
    end -= 1;
    while (end > 0 && lines[end - 1].trim().isEmpty) {
      end -= 1;
    }
  }
  return end;
}

bool _isChipLine(String t) => _chipLine.hasMatch(t);

List<ReaderBlock> readerBlocks(String text) {
  final lines = splitReaderParagraphs(stripReaderChrome(text));
  final out = <ReaderBlock>[];
  var inFence = false;
  final code = StringBuffer();
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final fence = line.trim();
    if (fence == '```' || fence.startsWith('```')) {
      if (inFence) {
        final body = code.toString().trim();
        code.clear();
        inFence = false;
        if (body.isNotEmpty) {
          out.add(ReaderBlock(
            plain: body,
            spans: [ReaderSpan(body, code: true)],
            kind: ReaderBlockKind.code,
          ));
        }
      } else {
        inFence = true;
      }
      continue;
    }
    if (inFence) {
      if (code.isNotEmpty) code.writeln();
      code.write(line);
      continue;
    }
    if (isReaderTableLine(line)) {
      final chunk = <String>[line];
      while (i + 1 < lines.length && isReaderTableLine(lines[i + 1])) {
        i++;
        chunk.add(lines[i]);
      }
      final table = _tableBlock(chunk);
      if (table != null) {
        out.add(table);
        continue;
      }
    }
    final block = readerBlock(line);
    if (block.kind == ReaderBlockKind.video &&
        block.imageUrl == null &&
        out.isNotEmpty &&
        out.last.kind == ReaderBlockKind.image &&
        (out.last.imageUrl ?? '').isNotEmpty) {
      final poster = out.removeLast();
      out.add(ReaderBlock(
        plain: '',
        spans: const [],
        kind: ReaderBlockKind.video,
        imageUrl: poster.imageUrl,
        videoUrl: block.videoUrl,
      ));
      continue;
    }
    if (block.kind == ReaderBlockKind.image ||
        block.kind == ReaderBlockKind.video ||
        block.plain.trim().isNotEmpty) {
      out.add(block);
    }
  }
  if (inFence && code.toString().trim().isNotEmpty) {
    final body = code.toString().trim();
    out.add(ReaderBlock(plain: body, spans: [ReaderSpan(body, code: true)], kind: ReaderBlockKind.code));
  }
  return out;
}

ReaderBlock? _tableBlock(List<String> lines) {
  final rows = readerTableRows(lines);
  if (rows == null) return null;
  final plain = rows.map((row) => row.where((cell) => cell.isNotEmpty).join(', ')).join('\n');
  return ReaderBlock(
    plain: plain,
    spans: [ReaderSpan(plain)],
    kind: ReaderBlockKind.table,
    rows: rows,
  );
}

ReaderBlock readerBlock(String line) {
  final video = readerVideoRef(line);
  if (video != null) {
    return ReaderBlock(
      plain: '',
      spans: const [],
      kind: ReaderBlockKind.video,
      imageUrl: video.posterUrl,
      videoUrl: video.videoUrl,
    );
  }
  final image = readerImageUrl(line);
  if (image != null) {
    return ReaderBlock(
      plain: line.trim(),
      spans: [ReaderSpan(line.trim())],
      kind: ReaderBlockKind.image,
      imageUrl: image,
    );
  }
  var raw = _repairReaderLine(line);
  if (raw == '---' || raw == '***' || raw == '___' || RegExp(r'^[-–—•·]+$').hasMatch(raw)) {
    return const ReaderBlock(plain: '', spans: []);
  }
  var kind = ReaderBlockKind.paragraph;
  var heading = 0;
  final headingMatch = RegExp(r'^(#{1,6})\s+(.+)$').firstMatch(raw);
  if (headingMatch != null) {
    kind = ReaderBlockKind.heading;
    final level = headingMatch.group(1)!.length;
    heading = level > 3 ? 3 : level;
    raw = headingMatch.group(2)!.trim();
  } else {
    final bullet = RegExp(r'^(?:[-*+]|\d+\.)\s+(.+)$').firstMatch(raw);
    if (bullet != null) {
      kind = ReaderBlockKind.bullet;
      raw = bullet.group(1)!.trim();
    } else if (raw.startsWith('> ')) {
      kind = ReaderBlockKind.quote;
      raw = raw.substring(2).trim();
    }
  }
  final spans = parseInlineMarkdown(raw);
  final plain = spans.map((span) => span.text).join().trim();
  return ReaderBlock(plain: plain, spans: spans, kind: kind, headingLevel: heading);
}

String _repairReaderLine(String line) {
  var raw = line.trim();
  raw = raw.replaceAll(RegExp(r'(?<![\w\\])\$1(?![\w])'), '');
  raw = raw.replaceAll(RegExp(r'：\s*[·•∙]\s*'), '：');
  raw = raw.replaceAll(RegExp(r'[ \t]{2,}'), ' ');
  return raw.trim();
}

List<ReaderSpan> parseInlineMarkdown(String input) {
  final spans = <ReaderSpan>[];
  final buf = StringBuffer();
  var bold = false;
  var italic = false;
  var code = false;
  var i = 0;

  void flush() {
    if (buf.isEmpty) return;
    spans.add(ReaderSpan(buf.toString(), bold: bold, italic: italic, code: code));
    buf.clear();
  }

  while (i < input.length) {
    if (!code && (input.startsWith('**', i) || input.startsWith('__', i))) {
      final marker = input.substring(i, i + 2);
      if (bold || input.indexOf(marker, i + 2) >= 0) {
        flush();
        bold = !bold;
        i += 2;
        continue;
      }
    }
    if (!bold && input[i] == '`') {
      if (code) {
        flush();
        code = false;
        i++;
        continue;
      }
      final close = input.indexOf('`', i + 1);
      if (close > i + 1) {
        flush();
        code = true;
        i++;
        continue;
      }
    }
    if (!code && (input[i] == '*' || input[i] == '_')) {
      final mark = input[i];
      if (italic || _hasItalicCloser(input, i, mark)) {
        flush();
        italic = !italic;
        i++;
        continue;
      }
    }
    if (!code && input[i] == '[') {
      final link = _linkAt(input, i);
      if (link != null) {
        flush();
        spans.add(ReaderSpan(link.$1, bold: bold, italic: italic, code: code, href: link.$2));
        i = link.$3;
        continue;
      }
    }
    buf.write(input[i]);
    i++;
  }
  flush();
  if (spans.isEmpty) return const [ReaderSpan('')];
  return spans;
}

bool _hasItalicCloser(String input, int opener, String mark) {
  if (opener + 1 >= input.length) return false;
  if (input[opener + 1] == mark || input[opener + 1] == ' ' || input[opener + 1] == '\n') return false;
  for (var j = opener + 2; j < input.length; j++) {
    if (input[j] != mark) continue;
    if (j + 1 < input.length && input[j + 1] == mark) {
      j++;
      continue;
    }
    if (input[j - 1] == ' ' || input[j - 1] == '\n') continue;
    return true;
  }
  return false;
}

(String, String?, int)? _linkAt(String input, int start) {
  final match = RegExp(r'\[([^\]]+)\]\(([^)]*)\)').matchAsPrefix(input, start);
  if (match == null) return null;
  final label = match.group(1)!.replaceAll(RegExp(r'[*_`]'), '').trim();
  if (label.isEmpty) return null;
  return (label, _httpUrl(match.group(2)!), match.end);
}

/// Puts a block's link labels back into markdown. Plain text drops the address.
String readerInlineMarkdown(ReaderBlock block) {
  if (!block.spans.any((span) => span.href != null)) return block.plain;
  return block.spans.map((span) {
    final href = span.href;
    final label = span.text;
    if (href == null || label.trim().isEmpty) return label;
    return '[${label.replaceAll('[', '').replaceAll(']', '')}]($href)';
  }).join();
}

/// Copies addresses from [source] onto matching labels in [text].
String restoreReaderLinks(String text, String source) {
  if (text.trim().isEmpty || source.trim().isEmpty) return text;
  final links = <(String, String)>[];
  for (final block in readerBlocks(source)) {
    for (final span in block.spans) {
      final href = span.href;
      final label = span.text.trim();
      if (href == null || label.isEmpty) continue;
      links.add((label, href));
    }
  }
  var out = text;
  for (final link in links) {
    final label = link.$1;
    final href = link.$2;
    if (out.contains(']($href)')) continue;
    final at = out.indexOf(label);
    if (at < 0) continue;
    out = out.replaceRange(at, at + label.length, '[$label]($href)');
  }
  return out;
}

String readerPlainText(String text) {
  return readerBlocks(text).map((block) => block.plain.trim()).where((line) => line.isNotEmpty).join('\n\n');
}

/// Drops a leading heading or paragraph that repeats [titles].
/// A title already shown above the article stays out of the body for every source.
String dropRepeatedTitle(String text, Iterable<String> titles) {
  final heads = titles.map((title) => title.trim()).where((title) => title.isNotEmpty).toList();
  final keys = heads.map(_titleKey).where((key) => key.length >= 4).toList();
  if (keys.isEmpty || text.trim().isEmpty) return text;
  final lines = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
  var index = 0;
  while (index < lines.length) {
    while (index < lines.length && lines[index].trim().isEmpty) {
      index += 1;
    }
    if (index >= lines.length) break;
    final line = lines[index].trim();
    if (_lineRepeatsTitle(line, keys)) {
      index += 1;
      continue;
    }
    final stripped = _stripRepeatedTitlePrefix(line, heads);
    if (stripped == null) break;
    final rest = lines.sublist(index + 1).join('\n').trim();
    if (stripped.isEmpty) return rest;
    return rest.isEmpty ? stripped : '$stripped\n$rest';
  }
  return lines.sublist(index).join('\n').trim();
}

String _titleKey(String value) {
  var text = value.trim().replaceFirst(RegExp(r'^#{1,6}\s+'), '');
  text = text.replaceAll(RegExp(r'[*_`]+'), '');
  text = text.replaceAll(RegExp(r'\s+'), '');
  text = text.replaceAll('｜', '|').replaceAll('丨', '|').replaceAll('–', '-').replaceAll('—', '-');
  text = text.toLowerCase().replaceAll(RegExp(r'[。．.!?！？:：,，、]+$'), '');
  return text;
}

bool _lineRepeatsTitle(String line, List<String> keys) {
  final key = _titleKey(line);
  if (key.length < 4) return false;
  for (final wanted in keys) {
    if (key == wanted) return true;
    if (_titleSiteSuffix(key, wanted) || _titleSiteSuffix(wanted, key)) return true;
  }
  return false;
}

bool _titleSiteSuffix(String longer, String shorter) {
  if (shorter.length < 4 || !longer.startsWith(shorter) || longer.length - shorter.length > 32) return false;
  final extra = longer.substring(shorter.length);
  return RegExp(r'^[|\-·•][^|\-·•。！？!?]{1,32}$').hasMatch(extra);
}

String? _stripRepeatedTitlePrefix(String line, List<String> titles) {
  final text = line.trim().replaceFirst(RegExp(r'^#{1,6}\s+'), '');
  for (final title in titles) {
    if (title.length < 8) continue;
    if (!text.toLowerCase().startsWith(title.toLowerCase())) continue;
    final tail = text.substring(title.length);
    if (!RegExp(r'^[\s]*[,，、:：.。．!！?？]').hasMatch(tail)) continue;
    return tail.replaceFirst(RegExp(r'^[\s,，、:：.。．!！?？]+'), '').trim();
  }
  return null;
}

String speechPlaintext(String text) {
  return readerBlocks(text).where((block) {
    if (block.kind == ReaderBlockKind.image || block.kind == ReaderBlockKind.video) return false;
    final t = block.plain.trim();
    if (t.isEmpty) return false;
    if (t.startsWith('🔗')) return false;
    if (RegExp(r'^https?://\S+$').hasMatch(t)) return false;
    if (_stampLine.hasMatch(t)) return false;
    if (RegExp(r'^(阅读原文|查看原文|原文链接)', caseSensitive: false).hasMatch(t)) return false;
    if (RegExp(r'^read original', caseSensitive: false).hasMatch(t)) return false;
    return true;
  }).map((block) => block.plain.trim()).join('\n\n');
}

Future<void> _finishWhen(List<Future<void>> jobs, bool Function() done) {
  if (jobs.isEmpty || done()) return Future.value();
  final gate = Completer<void>();
  var left = jobs.length;
  for (final job in jobs) {
    job.whenComplete(() {
      if (gate.isCompleted) return;
      left -= 1;
      if (done() || left == 0) gate.complete();
    });
  }
  return gate.future;
}

bool looksUnstructured(String text) {
  if (text.length < 240) return false;
  return RegExp(r'\n').allMatches(text).length < 2;
}

Future<ReadableArticle> fetchReadable(
  FetchClient client,
  String url, {
  String seedHtml = '',
  bool preferRemote = false,
}) async {
  final seed = plaintextFromHtml(seedHtml, url: url);
  if (!preferRemote && seed.length >= 360 && !looksUnreadable(seed)) {
    return ReadableArticle(text: seed);
  }

  final site = siteForUrl(url);
  final extraNoise = site?.noise ?? const <RegExp>[];

  Future<String> fromJina() async {
    final prefixed = url.startsWith('http') ? url : 'https://$url';
    final md = await client.getText('https://r.jina.ai/$prefixed');
    return cleanReadableMarkdown(md, extraNoise: extraNoise);
  }

  String remote = '';
  var transportFailed = false;

  void keep(String text) {
    if (_preferReadable(text, remote, extraNoise: extraNoise)) remote = text;
    if (remote.isNotEmpty && !looksUnreadable(remote)) transportFailed = false;
  }

  bool thin() => looksUnreadable(remote) || looksUnstructured(remote) || remote.length < 120;

  Future<void> readPage(String pageUrl, {bool followOriginal = true}) async {
    final host = Uri.tryParse(pageUrl)?.host.toLowerCase() ?? '';
    final html = host.endsWith('36kr.com') ? await fetch36KrPage(client, pageUrl) : await client.getText(pageUrl);
    keep(extractReadableHtml(html, url: pageUrl));
    if (!followOriginal || site?.id != 'aihot' || _hasBodySection(remote)) return;
    final next = _originalArticleUrl(html, pageUrl);
    if (next == null) return;
    keep(extractReadableHtml(await client.getText(next), url: next));
  }

  final paperId = hfPaperId(url);
  if (paperId != null) {
    try {
      keep(hfPaperMarkdown(await client.getJson('https://huggingface.co/api/papers/$paperId')));
    } catch (_) {
      transportFailed = true;
    }
  }
  final paperReady = paperId != null && remote.length >= 80 && !looksUnreadable(remote);
  final newsflash = (Uri.tryParse(url)?.path ?? '').contains('/newsflashes/');
  final seededOriginal = site?.id == 'aihot' ? _originalArticleUrl(seedHtml, url) : null;

  var jinaStarted = false;
  Future<void> readJina() {
    jinaStarted = true;
    return () async {
      try {
        keep(await fromJina());
      } catch (_) {
        transportFailed = true;
      }
    }();
  }

  bool settled() {
    if (thin()) return false;
    if (site?.id == 'aihot' && !_hasBodySection(remote)) return false;
    return true;
  }

  if (!paperReady) {
    final jobs = <Future<void>>[
      () async {
        try {
          await readPage(url, followOriginal: seededOriginal == null);
        } catch (_) {
          transportFailed = true;
        }
      }(),
      if (seededOriginal != null)
        () async {
          try {
            keep(extractReadableHtml(await client.getText(seededOriginal), url: seededOriginal));
          } catch (_) {
            transportFailed = true;
          }
        }(),
      if (site?.jinaFirst == true) readJina(),
    ];
    await _finishWhen(jobs, settled);
    if (!newsflash && !jinaStarted && (thin() || (site?.id == 'aihot' && !_hasBodySection(remote)))) {
      await readJina();
    }
  }

  remote = stripReaderChrome(cleanReadableMarkdown(remote, extraNoise: extraNoise));
  if (looksUnreadable(remote)) remote = '';

  if (transportFailed && remote.isEmpty) {
    if (seed.isNotEmpty && !looksUnreadable(seed)) {
      return ReadableArticle(text: seed, status: 'fail');
    }
    return const ReadableArticle(text: '', status: 'fail');
  }

  ReadableArticle result;
  if (remote.length >= 120 && !looksUnreadable(remote)) {
    result = ReadableArticle(text: remote);
  } else if (seed.length >= 80 && !looksUnreadable(seed)) {
    result = ReadableArticle(text: seed, status: 'excerpt');
  } else if (seed.isNotEmpty && !looksUnreadable(seed)) {
    result = ReadableArticle(text: seed, status: 'excerpt');
  } else {
    result = ReadableArticle.empty;
  }
  if (result.text.trim().isEmpty) return result;
  try {
    final withVideo = await attachXStatusVideos(client, result.text);
    if (withVideo == result.text) return result;
    return ReadableArticle(text: withVideo, status: result.status);
  } catch (_) {
    return result;
  }
}
