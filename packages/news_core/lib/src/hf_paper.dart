final _hfPaper = RegExp(r'huggingface\.co/papers/(\d{4}\.\d{4,5})', caseSensitive: false);
final _paperImage = RegExp(r'\.(png|jpe?g|webp|gif)(\?|$)', caseSensitive: false);

String? hfPaperId(String url) => _hfPaper.firstMatch(url)?.group(1);

/// Abstract, authors, and real figures. The discussion page is mostly avatars.
String hfPaperMarkdown(Object? json) {
  if (json is! Map) return '';
  final paper = json['paper'] is Map ? json['paper'] as Map : json;
  final summary = '${paper['summary'] ?? ''}'.trim();
  final authors = <String>[
    for (final raw in paper['authors'] as List? ?? const [])
      if (raw is Map && raw['hidden'] != true && '${raw['name'] ?? ''}'.trim().isNotEmpty) '${raw['name']}'.trim(),
  ];
  final images = <String>[];
  final media = paper['mediaUrls'];
  final urls = media is List ? media : (media == null ? const [] : [media]);
  for (final raw in urls) {
    final link = '$raw'.trim();
    if (_paperImage.hasMatch(link)) images.add('![image]($link)');
  }
  final buf = StringBuffer();
  if (authors.isNotEmpty) buf.writeln(authors.join('、'));
  if (summary.isNotEmpty) {
    if (buf.isNotEmpty) buf.writeln();
    buf.writeln(summary);
  }
  for (final image in images) {
    buf.writeln();
    buf.writeln(image);
  }
  return buf.toString().trim();
}
