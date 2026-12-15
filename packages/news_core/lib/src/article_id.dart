import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'dedupe.dart';
import 'models.dart';
import 'text_clean.dart';

String articleIdFor({required String sourceId, required String url}) {
  final key = canonicalizeUrl(wellFormed(url));
  final material = key.isEmpty ? wellFormed(url).trim().toLowerCase() : key;
  return sha256.convert(utf8.encode(wellFormed('$sourceId|$material'))).toString();
}

NewsItem makeItem({
  required String sourceId,
  required String title,
  required String url,
  String summary = '',
  DateTime? pubDate,
  List<String> extraSourceIds = const [],
}) {
  return NewsItem(
    id: articleIdFor(sourceId: sourceId, url: url),
    sourceId: sourceId,
    title: wellFormed(title),
    url: wellFormed(url),
    summary: wellFormed(summary),
    pubDate: pubDate,
    extraSourceIds: extraSourceIds,
  );
}
