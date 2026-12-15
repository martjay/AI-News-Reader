import 'dart:convert';
import 'dart:io';

/// Version baked into this build. Pubspec `version:` stays the source of truth.
const embeddedAppVersion = '1.1.3';

const updateRepo = 'martjay/AI-News-Reader';

const dismissedUpdateKey = 'update_dismissed_version';

/// Prefix mirrors that fetch the GitHub URL after them. Tried only after the
/// system proxy cannot reach GitHub.
const githubReleaseMirrors = [
  'https://gh-proxy.com',
  'https://ghfast.top',
  'https://ghproxy.net',
];

class AppVersion {
  const AppVersion(this.major, this.minor, this.patch);

  final int major;
  final int minor;
  final int patch;

  static AppVersion? parse(String raw) {
    final match = RegExp(r'(\d+)\.(\d+)\.(\d+)').firstMatch(raw.trim());
    if (match == null) return null;
    return AppVersion(int.parse(match.group(1)!), int.parse(match.group(2)!), int.parse(match.group(3)!));
  }

  int compareTo(AppVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    return patch.compareTo(other.patch);
  }

  bool isNewerThan(AppVersion other) => compareTo(other) > 0;

  @override
  String toString() => '$major.$minor.$patch';
}

class ReleaseOffer {
  const ReleaseOffer({
    required this.version,
    required this.notes,
    required this.assetName,
    required this.downloadUrl,
  });

  final AppVersion version;
  final String notes;
  final String? assetName;
  final String? downloadUrl;

  bool get hasInstaller => downloadUrl != null && downloadUrl!.isNotEmpty;
}

class UpdateRequestException implements Exception {
  UpdateRequestException(this.message, {this.status, this.cause});

  final String message;
  final int? status;
  final Object? cause;

  bool get transport => status == null;

  @override
  String toString() => message;
}

abstract class UpdateTransport {
  Future<String> getText(Uri uri, {required bool useProxy});

  Future<void> download(
    Uri uri,
    File dest, {
    required bool useProxy,
    void Function(int received, int? total)? onProgress,
  });
}

class IoUpdateTransport implements UpdateTransport {
  IoUpdateTransport({this.systemProxy});

  /// `PROXY host:port` when Windows has a system proxy. Otherwise null.
  final String? systemProxy;

  HttpClient _client(bool useProxy) {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 12);
    client.findProxy = (_) {
      if (useProxy && systemProxy != null && systemProxy!.startsWith('PROXY ')) {
        return systemProxy!;
      }
      return 'DIRECT';
    };
    return client;
  }

  Future<(HttpClient, HttpClientResponse)> _open(Uri uri, {required bool useProxy, required bool json}) async {
    final client = _client(useProxy);
    try {
      final request = await client.getUrl(uri).timeout(const Duration(seconds: 15));
      request.followRedirects = true;
      request.maxRedirects = 5;
      request.headers.set(HttpHeaders.userAgentHeader, 'News-Updater');
      request.headers.set(HttpHeaders.acceptHeader, json ? 'application/vnd.github+json' : '*/*');
      final response = await request.close().timeout(const Duration(seconds: 25));
      return (client, response);
    } catch (error) {
      client.close(force: true);
      throw UpdateRequestException('transport', cause: error);
    }
  }

  @override
  Future<String> getText(Uri uri, {required bool useProxy}) async {
    final (client, response) = await _open(uri, useProxy: useProxy, json: true);
    try {
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        throw UpdateRequestException('HTTP ${response.statusCode}', status: response.statusCode);
      }
      final bytes = await response.fold<List<int>>(<int>[], (previous, chunk) {
        previous.addAll(chunk);
        return previous;
      }).timeout(const Duration(seconds: 25));
      if (bytes.length > 2 * 1024 * 1024) {
        throw UpdateRequestException('response too large', status: response.statusCode);
      }
      return utf8.decode(bytes);
    } finally {
      client.close();
    }
  }

  @override
  Future<void> download(
    Uri uri,
    File dest, {
    required bool useProxy,
    void Function(int received, int? total)? onProgress,
  }) async {
    final (client, response) = await _open(uri, useProxy: useProxy, json: false);
    IOSink? sink;
    try {
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        throw UpdateRequestException('HTTP ${response.statusCode}', status: response.statusCode);
      }
      final total = response.contentLength > 0 ? response.contentLength : null;
      sink = dest.openWrite();
      var received = 0;
      await for (final chunk in response.timeout(const Duration(minutes: 5))) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      await sink.flush();
      await sink.close();
      sink = null;
    } catch (error) {
      if (error is UpdateRequestException) rethrow;
      throw UpdateRequestException('transport', cause: error);
    } finally {
      if (sink != null) {
        await sink.close();
      }
      client.close();
    }
  }
}

class AppUpdater {
  AppUpdater({
    required this.transport,
    this.useProxy = false,
    this.mirrors = githubReleaseMirrors,
    Uri? releaseUri,
  }) : releaseUri = releaseUri ?? Uri.parse('https://api.github.com/repos/$updateRepo/releases/latest');

  final UpdateTransport transport;
  final bool useProxy;
  final List<String> mirrors;
  final Uri releaseUri;

  Future<ReleaseOffer> check() async {
    final attempts = <(Uri, bool, bool)>[
      if (useProxy) (releaseUri, true, true),
      (releaseUri, false, true),
      for (final mirror in mirrors) (Uri.parse(mirrorWrap(mirror, releaseUri.toString())), false, false),
    ];
    Object? lastError;
    for (final (uri, proxy, official) in attempts) {
      try {
        final body = await transport.getText(uri, useProxy: proxy);
        final offer = parseGithubRelease(body);
        if (offer == null) {
          lastError = UpdateRequestException('not a release');
          continue;
        }
        return offer;
      } on UpdateRequestException catch (error) {
        lastError = error;
        if (official && (error.status == 404 || error.status == 401)) {
          throw UpdateRequestException(error.message, status: error.status, cause: error.cause);
        }
      }
    }
    throw UpdateRequestException('no release', cause: lastError);
  }

  Future<File> downloadInstaller(
    ReleaseOffer offer,
    File dest, {
    void Function(int received, int? total)? onProgress,
  }) async {
    final url = offer.downloadUrl;
    if (url == null || url.isEmpty) {
      throw UpdateRequestException('no installer');
    }
    final attempts = <(Uri, bool)>[
      if (useProxy) (Uri.parse(url), true),
      (Uri.parse(url), false),
      for (final mirror in mirrors) (Uri.parse(mirrorWrap(mirror, url)), false),
    ];
    Object? lastError;
    for (final (uri, proxy) in attempts) {
      try {
        if (dest.existsSync()) dest.deleteSync();
        await transport.download(uri, dest, useProxy: proxy, onProgress: onProgress);
        if (!fileLooksLikeWindowsExe(dest)) {
          lastError = UpdateRequestException('not an exe');
          if (dest.existsSync()) dest.deleteSync();
          continue;
        }
        return dest;
      } on UpdateRequestException catch (error) {
        lastError = error;
        if (dest.existsSync()) dest.deleteSync();
      }
    }
    throw UpdateRequestException('download failed', cause: lastError);
  }
}

ReleaseOffer? parseGithubRelease(String body) {
  final decoded = jsonDecode(body);
  if (decoded is! Map) return null;
  if (decoded['draft'] == true || decoded['prerelease'] == true) return null;
  final version = AppVersion.parse('${decoded['tag_name'] ?? decoded['name'] ?? ''}');
  if (version == null) return null;
  final asset = pickWindowsInstaller(decoded['assets']);
  final notes = '${decoded['body'] ?? ''}'.trim();
  return ReleaseOffer(
    version: version,
    notes: notes.length > 800 ? notes.substring(0, 800) : notes,
    assetName: asset == null ? null : '${asset['name']}',
    downloadUrl: asset == null ? null : '${asset['browser_download_url']}',
  );
}

Map<String, Object?>? pickWindowsInstaller(Object? assets) {
  if (assets is! List) return null;
  final matches = <Map<String, Object?>>[];
  for (final asset in assets) {
    if (asset is! Map) continue;
    final name = '${asset['name']}';
    if (!isWindowsInstallerName(name)) continue;
    matches.add(asset.map((key, value) => MapEntry('$key', value)));
  }
  if (matches.isEmpty) return null;
  matches.sort((a, b) {
    final aRank = '${a['name']}'.toLowerCase().startsWith('news-setup') ? 0 : 1;
    final bRank = '${b['name']}'.toLowerCase().startsWith('news-setup') ? 0 : 1;
    return aRank.compareTo(bRank);
  });
  return matches.first;
}

bool isWindowsInstallerName(String name) {
  final lower = name.toLowerCase();
  return lower.endsWith('.exe') && lower.contains('setup');
}

String mirrorWrap(String mirror, String absoluteUrl) {
  final base = mirror.endsWith('/') ? mirror.substring(0, mirror.length - 1) : mirror;
  return '$base/$absoluteUrl';
}

bool looksLikeWindowsExe(List<int> header) {
  return header.length >= 2 && header[0] == 0x4D && header[1] == 0x5A;
}

bool fileLooksLikeWindowsExe(File file) {
  if (!file.existsSync() || file.lengthSync() < 2) return false;
  final header = file.openSync();
  try {
    final bytes = header.readSync(2);
    return looksLikeWindowsExe(bytes);
  } finally {
    header.closeSync();
  }
}

/// The setup exe shows its own window and asks for administrator approval.
/// Arguments stay empty so nothing is installed silently.
List<String> installerLaunchArguments(String exePath) {
  if (!exePath.toLowerCase().endsWith('.exe')) {
    throw UpdateRequestException('not an exe');
  }
  return const [];
}

bool shouldPromptUpdate({required String? dismissed, required AppVersion available}) {
  final previous = AppVersion.parse(dismissed ?? '');
  if (previous == null) return true;
  return available.isNewerThan(previous);
}
