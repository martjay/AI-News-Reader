import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

class FetchClient {
  FetchClient({
    http.Client? client,
    this.timeout = const Duration(seconds: 12),
    Duration? connectionTimeout,
  }) : _client = client ?? _defaultClient(connectionTimeout);

  final http.Client _client;
  final Duration timeout;

  /// PAC-like directive: `PROXY host:port`, `DIRECT`, or null for environment.
  static String? findProxy;

  static const directHosts = {
    'transmart.qq.com',
    'fanyi-api.baidu.com',
    'openapi.youdao.com',
    'api.interpreter.caiyunai.com',
    'tmt.tencentcloudapi.com',
    'mt.cn-hangzhou.aliyuncs.com',
    '36kr.com',
    'www.36kr.com',
    'gateway.36kr.com',
    'img.36krcdn.com',
  };

  static bool isLoopbackHost(String host) {
    final value = host.toLowerCase();
    return value == 'localhost' || value == '127.0.0.1' || value == '::1' || value == '[::1]';
  }

  /// Loopback and domestic translation hosts stay direct. A local proxy often
  /// breaks the TLS handshake to those hosts, while overseas feeds still use
  /// [directive].
  static String proxyForRequest(Uri uri, String? directive) {
    final host = uri.host.toLowerCase();
    if (isLoopbackHost(host) || directHosts.contains(host)) return 'DIRECT';
    if (directive == null || directive.isEmpty) return HttpClient.findProxyFromEnvironment(uri);
    return directive;
  }

  static const userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36';

  Map<String, String> _headers(Map<String, String>? extra) => {
        'User-Agent': userAgent,
        'Accept': '*/*',
        ...?extra,
      };

  Future<http.Response> sendGet(String url, {Map<String, String>? headers}) {
    return _client.get(Uri.parse(url), headers: _headers(headers)).timeout(timeout);
  }

  Future<http.Response> getResponse(String url, {Map<String, String>? headers}) async {
    final response = await sendGet(url, headers: headers);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode} for $url');
    }
    return response;
  }

  Future<String> getText(String url, {Map<String, String>? headers, int? maxBytes}) async {
    final response = await getResponse(url, headers: headers);
    final bytes = response.bodyBytes;
    if (maxBytes != null && bytes.length > maxBytes) {
      throw Exception('Response too large (${bytes.length} > $maxBytes) for $url');
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  Future<List<int>> getBytes(String url, {Map<String, String>? headers}) async {
    final response = await getResponse(url, headers: headers);
    return response.bodyBytes;
  }

  Future<String> cookieFrom(String url, {Map<String, String>? headers}) async {
    final response = await _client.get(Uri.parse(url), headers: _headers(headers)).timeout(timeout);
    final header = response.headers['set-cookie'] ?? '';
    if (header.isEmpty) return '';
    return [
      for (final chunk in header.split(RegExp(r',(?=[^ ;]+=)')))
        if (chunk.split(';').first.contains('=')) chunk.split(';').first.trim(),
    ].join('; ');
  }

  Future<dynamic> getJson(String url, {Map<String, String>? headers}) async {
    final text = await getText(url, headers: headers);
    if (text.length < 24000) return jsonDecode(text);
    return Isolate.run(() => jsonDecode(text));
  }

  Future<http.Response> postForm(
    String url,
    Map<String, String> fields, {
    Map<String, String>? headers,
  }) async {
    final response = await _client
        .post(
          Uri.parse(url),
          headers: {
            'User-Agent': userAgent,
            'Content-Type': 'application/x-www-form-urlencoded',
            ...?headers,
          },
          body: fields.entries.map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}').join('&'),
        )
        .timeout(timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode} for $url');
    }
    return response;
  }

  Future<http.Response> sendPost(
    String url,
    Object body, {
    Map<String, String>? headers,
  }) {
    return _client
        .post(
          Uri.parse(url),
          headers: {
            'User-Agent': userAgent,
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            ...?headers,
          },
          body: jsonEncode(body),
        )
        .timeout(timeout);
  }

  Future<dynamic> postJson(
    String url,
    Object body, {
    Map<String, String>? headers,
  }) async {
    final response = await _client
        .post(
          Uri.parse(url),
          headers: {
            'User-Agent': userAgent,
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            ...?headers,
          },
          body: jsonEncode(body),
        )
        .timeout(timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode} for $url');
    }
    return jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
  }

  void close() => _client.close();

  static http.Client _defaultClient(Duration? connectionTimeout) {
    final io = HttpClient();
    if (connectionTimeout != null) io.connectionTimeout = connectionTimeout;
    io.findProxy = (uri) => FetchClient.proxyForRequest(uri, findProxy);
    return IOClient(io);
  }
}
