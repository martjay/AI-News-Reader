import 'dart:async';

import 'fetch_client.dart';

final _statusUrl = RegExp(
  r'https?://(?:(?:www|mobile)\.)?(?:x|twitter)\.com/[A-Za-z0-9_]{1,30}/status/(\d+)',
);

final _videoWithPoster = RegExp(r'^\[video\]\((https?:[^)\s]+)\)\((https?:[^)\s]+)\)$');
final _videoOnly = RegExp(r'^\[video\]\((https?:[^)\s]+)\)$');

class ReaderVideoRef {
  const ReaderVideoRef({required this.videoUrl, this.posterUrl});

  final String videoUrl;
  final String? posterUrl;
}

class XStatusClip {
  const XStatusClip({required this.videoUrl, this.posterUrl});

  final String videoUrl;
  final String? posterUrl;
}

ReaderVideoRef? readerVideoRef(String line) {
  final raw = line.trim();
  final withPoster = _videoWithPoster.firstMatch(raw);
  if (withPoster != null) {
    return ReaderVideoRef(posterUrl: withPoster.group(1), videoUrl: withPoster.group(2)!);
  }
  final only = _videoOnly.firstMatch(raw);
  if (only == null) return null;
  return ReaderVideoRef(videoUrl: only.group(1)!);
}

String readerVideoLine(ReaderVideoRef ref) {
  final poster = ref.posterUrl;
  if (poster == null || poster.isEmpty) return '[video](${ref.videoUrl})';
  return '[video]($poster)(${ref.videoUrl})';
}

List<String> xStatusIds(String text) {
  final ids = <String>[];
  for (final match in _statusUrl.allMatches(text)) {
    final id = match.group(1)!;
    if (ids.contains(id)) continue;
    ids.add(id);
    if (ids.length == 2) break;
  }
  return ids;
}

List<XStatusClip> xStatusClips(Object? json) {
  if (json is! Map) return const [];
  final tweet = json['tweet'] is Map ? json['tweet'] as Map : json;
  final clips = <XStatusClip>[];
  final media = tweet['media'];
  if (media is Map && media['videos'] is List) {
    for (final item in media['videos'] as List) {
      if (item is! Map) continue;
      final url = _pickMp4(item);
      if (url == null) continue;
      clips.add(XStatusClip(videoUrl: url, posterUrl: _poster(item['thumbnail_url'])));
    }
  }
  if (clips.isNotEmpty) return clips;
  final extended = tweet['media_extended'] ?? tweet['mediaURLs'];
  if (extended is! List) return clips;
  for (final item in extended) {
    if (item is! Map) continue;
    final type = '${item['type'] ?? ''}'.toLowerCase();
    final url = item['url'];
    if (url is! String || !url.startsWith('http')) continue;
    if (type.isNotEmpty && type != 'video' && type != 'gif') continue;
    if (!url.toLowerCase().contains('.mp4')) continue;
    clips.add(XStatusClip(videoUrl: url, posterUrl: _poster(item['thumbnail_url'])));
  }
  return clips;
}

String? _poster(Object? value) {
  if (value is! String || !value.startsWith('http')) return null;
  return value;
}

String? _pickMp4(Map item) {
  final variants = item['variants'] ?? item['formats'];
  final mp4 = <({String url, int bitrate})>[];
  if (variants is List) {
    for (final variant in variants) {
      if (variant is! Map) continue;
      final url = variant['url'];
      if (url is! String || !url.startsWith('http')) continue;
      final type = '${variant['content_type'] ?? variant['container'] ?? ''}'.toLowerCase();
      final path = (Uri.tryParse(url)?.path ?? url).toLowerCase();
      if (path.endsWith('.m3u8') || type.contains('mpegurl')) continue;
      if (!type.contains('mp4') && !path.endsWith('.mp4')) continue;
      final raw = variant['bitrate'];
      final bitrate = raw is int ? raw : int.tryParse('$raw') ?? 0;
      mp4.add((url: url, bitrate: bitrate));
    }
  }
  if (mp4.isEmpty) {
    final url = item['url'];
    if (url is String && url.toLowerCase().contains('.mp4')) return url;
    return null;
  }
  final fitted = mp4.where((item) => item.bitrate >= 700000 && item.bitrate <= 2500000).toList();
  if (fitted.isNotEmpty) {
    fitted.sort((a, b) => a.bitrate.compareTo(b.bitrate));
    return fitted.last.url;
  }
  final ranked = mp4.where((item) => item.bitrate > 0).toList()
    ..sort((a, b) => a.bitrate.compareTo(b.bitrate));
  if (ranked.isEmpty) return mp4.first.url;
  final under = ranked.where((item) => item.bitrate <= 2500000).toList();
  return (under.isEmpty ? ranked.first : under.last).url;
}

String withXStatusVideos(String text, List<XStatusClip> clips) {
  if (clips.isEmpty || text.contains('[video](')) return text;
  final imageLine = RegExp(r'^!\[[^\]]*\]\((https?:[^)\s]+)\)$', multiLine: true);
  final images = imageLine.allMatches(text).toList();
  if (images.length == 1 && clips.length == 1) {
    final poster = images.first.group(1)!;
    return text.replaceFirst(imageLine, '[video]($poster)(${clips.first.videoUrl})');
  }
  final lines = [
    for (final clip in clips)
      readerVideoLine(ReaderVideoRef(videoUrl: clip.videoUrl, posterUrl: clip.posterUrl)),
  ];
  return '$text\n\n${lines.join('\n\n')}';
}

Future<String> attachXStatusVideos(FetchClient client, String text) async {
  final body = text.trim();
  if (body.isEmpty || body.contains('[video](')) return text;
  final ids = xStatusIds(body);
  if (ids.isEmpty) return text;
  final groups = await Future.wait([for (final id in ids) _clipsFor(client, id)]);
  return withXStatusVideos(text, [for (final group in groups) ...group]);
}

Future<List<XStatusClip>> _clipsFor(FetchClient client, String id) {
  final hosts = [
    'https://api.fxtwitter.com/status/$id',
    'https://api.vxtwitter.com/Twitter/status/$id',
  ];
  final found = Completer<List<XStatusClip>>();
  var left = hosts.length;
  for (final url in hosts) {
    () async {
      try {
        return xStatusClips(await client.getJson(url));
      } catch (_) {
        return const <XStatusClip>[];
      }
    }().then((clips) {
      if (found.isCompleted) return;
      if (clips.isNotEmpty) {
        found.complete(clips);
        return;
      }
      left -= 1;
      if (left == 0) found.complete(const []);
    });
  }
  return found.future;
}
