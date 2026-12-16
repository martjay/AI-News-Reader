import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'fetch_client.dart';

/// Cookie value for Volcengine's `_wafchallengeid`, or null when [html] is not a challenge page.
String? kr36WafCookie(String html) {
  final match = RegExp("atob\\('([A-Za-z0-9+/=]+)'\\)").firstMatch(html);
  if (match == null) return null;
  final json = utf8.decode(base64Decode(match.group(1)!), allowMalformed: true);
  final map = jsonDecode(json);
  if (map is! Map) return null;
  final version = map['v'];
  if (version is! Map) return null;
  final prefix = base64Decode('${version['a']}');
  final expect = base64Decode('${version['c']}').map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  String? answer;
  for (var i = 0; i < 1000000; i++) {
    final digest = sha256.convert([...prefix, ...ascii.encode('$i')]);
    if (digest.toString() == expect) {
      answer = base64Encode(ascii.encode('$i'));
      break;
    }
  }
  if (answer == null) return null;
  final trimmed = json.trimRight();
  if (!trimmed.endsWith('}')) return null;
  final solved = '${trimmed.substring(0, trimmed.length - 1)},"d":"$answer"}';
  return base64Encode(utf8.encode(solved));
}

bool kr36ChallengePage(String html) {
  return html.contains('安全检测') || html.contains('__waf_verification_challenge');
}

/// The article page is a browser challenge until the proof cookie is sent back at once.
Future<String> fetch36KrPage(FetchClient client, String url) async {
  final first = await client.getResponse(url, headers: const {'Referer': 'https://www.36kr.com/'});
  final html = utf8.decode(first.bodyBytes, allowMalformed: true);
  final cookie = kr36WafCookie(html);
  if (cookie == null || !kr36ChallengePage(html)) return html;
  final prior = cookiePairs(first.headers['set-cookie'] ?? '');
  final second = await client.getResponse(url, headers: {
    'Referer': 'https://www.36kr.com/',
    'Cookie': [
      if (prior.isNotEmpty) prior,
      '_wafchallengeid=$cookie',
    ].join('; '),
  });
  return utf8.decode(second.bodyBytes, allowMalformed: true);
}

/// "14分钟前" style stamps on the flash list. Null when the text is not a time.
DateTime? kr36RelativeTime(String raw, DateTime now) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  if (text == '刚刚') return now;
  final match = RegExp(r'^(\d+)\s*(秒|分钟|小时|天)前$').firstMatch(text);
  if (match == null) return null;
  final amount = int.parse(match.group(1)!);
  return switch (match.group(2)) {
    '秒' => now.subtract(Duration(seconds: amount)),
    '分钟' => now.subtract(Duration(minutes: amount)),
    '小时' => now.subtract(Duration(hours: amount)),
    '天' => now.subtract(Duration(days: amount)),
    _ => null,
  };
}

String cookiePairs(String header) {
  if (header.trim().isEmpty) return '';
  return [
    for (final chunk in header.split(RegExp(r',(?=[^ ;]+=)')))
      if (chunk.split(';').first.contains('=')) chunk.split(';').first.trim(),
  ].join('; ');
}
