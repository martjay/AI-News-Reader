import 'dart:convert';
import 'dart:io';

import 'package:ai_news_reader/core/app_update.dart';
import 'package:ai_news_reader/l10n/app_localizations.dart';
import 'package:ai_news_reader/ui/settings/update_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('version ordering ignores the build number', () {
    final current = AppVersion.parse('1.1.0+2')!;
    expect(current.toString(), '1.1.0');
    expect(AppVersion.parse('v1.1.0')!.isNewerThan(current), isFalse);
    expect(AppVersion.parse('v1.0.9')!.isNewerThan(current), isFalse);
    expect(AppVersion.parse('v1.2.0')!.isNewerThan(current), isTrue);
    expect(AppVersion.parse('not-a-version'), isNull);
  });

  test('release json prefers the News setup exe and skips prereleases', () {
    final offer = parseGithubRelease(jsonEncode({
      'tag_name': 'v2.0.0',
      'prerelease': false,
      'draft': false,
      'body': 'Fix the reader.',
      'assets': [
        {'name': 'News-windows.zip', 'browser_download_url': 'https://github.com/martjay/AI-News-Reader/releases/download/v2.0.0/News-windows.zip'},
        {'name': 'Other-Setup.exe', 'browser_download_url': 'https://example.com/other.exe'},
        {'name': 'News-Setup-2.0.0.exe', 'browser_download_url': 'https://github.com/martjay/AI-News-Reader/releases/download/v2.0.0/News-Setup-2.0.0.exe'},
      ],
    }));
    expect(offer!.assetName, 'News-Setup-2.0.0.exe');
    expect(offer.downloadUrl, contains('News-Setup-2.0.0.exe'));
    expect(parseGithubRelease(jsonEncode({'tag_name': 'v2.0.1', 'prerelease': true, 'assets': []})), isNull);
  });

  test('mirror urls wrap the original github url', () {
    const asset = 'https://github.com/martjay/AI-News-Reader/releases/download/v1.1.0/News-Setup-1.1.0.exe';
    expect(mirrorWrap('https://ghfast.top', asset), 'https://ghfast.top/$asset');
    expect(mirrorWrap('https://gh-proxy.com/', asset), 'https://gh-proxy.com/$asset');
  });

  test('run-as command opens the installer ui and does not install silently', () {
    final command = powershellRunAs(r'C:\Users\tianj\AppData\Local\Temp\News-Setup-1.1.0.exe');
    expect(command, "Start-Process -FilePath 'C:\\Users\\tianj\\AppData\\Local\\Temp\\News-Setup-1.1.0.exe' -Verb RunAs");
    expect(command.toLowerCase(), isNot(contains('silent')));
    expect(command.toLowerCase(), isNot(contains('/sp-')));
  });

  test('a dismissed version stays quiet until a newer one exists', () {
    final dismissed = AppVersion.parse('1.2.0')!;
    expect(shouldPromptUpdate(dismissed: '1.2.0', available: dismissed), isFalse);
    expect(shouldPromptUpdate(dismissed: '1.2.0', available: AppVersion.parse('1.3.0')!), isTrue);
    expect(shouldPromptUpdate(dismissed: null, available: dismissed), isTrue);
  });

  test('pubspec, embedded version, and installer default match', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(r'^version:\s*(\d+\.\d+\.\d+)', multiLine: true).firstMatch(pubspec)!.group(1);
    expect(version, embeddedAppVersion);
    final iss = File('../installer/news.iss').readAsStringSync();
    expect(iss, contains('#define MyAppVersion "$embeddedAppVersion"'));
    expect(iss.toLowerCase(), isNot(contains('/silent')));
    expect(iss.toLowerCase(), isNot(contains('verysilent')));
    expect(iss, contains('PrivilegesRequired=admin'));
  });

  test('github failure falls through to a mirror and the setup file is kept', () async {
    final transport = _ScriptedTransport();
    final updater = AppUpdater(
      transport: transport,
      useProxy: true,
      mirrors: const ['https://mirror.test'],
    );
    final offer = await updater.check();
    expect(offer.version.toString(), '1.2.0');
    expect(transport.proxyUses.take(3).toList(), [true, false, false]);

    final dest = File('${Directory.systemTemp.path}${Platform.pathSeparator}news-setup-test-${DateTime.now().microsecondsSinceEpoch}.exe');
    addTearDown(() {
      if (dest.existsSync()) dest.deleteSync();
    });
    await updater.downloadInstaller(offer, dest);
    expect(fileLooksLikeWindowsExe(dest), isTrue);
    expect(transport.proxyUses.skip(3).toList(), [true, false, false]);
  });

  test('http download writes an exe and rejects a web page', () async {
    await HttpOverrides.runZoned(() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      if (request.uri.path.endsWith('.exe')) {
        request.response.add([0x4D, 0x5A, 1, 2, 3, 4]);
      } else if (request.uri.path == '/page') {
        request.response.headers.contentType = ContentType.html;
        request.response.write('<html>blocked</html>');
      } else {
        request.response.statusCode = 500;
      }
      await request.response.close();
    });
    final transport = IoUpdateTransport();
    final exe = File('${Directory.systemTemp.path}${Platform.pathSeparator}news-io-${DateTime.now().microsecondsSinceEpoch}.exe');
    final page = File('${Directory.systemTemp.path}${Platform.pathSeparator}news-io-${DateTime.now().microsecondsSinceEpoch}.txt');
    addTearDown(() {
      if (exe.existsSync()) exe.deleteSync();
      if (page.existsSync()) page.deleteSync();
    });
    final base = 'http://${server.address.host}:${server.port}';
    await transport.download(Uri.parse('$base/News-Setup.exe'), exe, useProxy: false);
    expect(fileLooksLikeWindowsExe(exe), isTrue);
    await transport.download(Uri.parse('$base/page'), page, useProxy: false);
    expect(fileLooksLikeWindowsExe(page), isFalse);

    final dead = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = dead.port;
    await dead.close(force: true);
    expect(
      transport.getText(Uri.parse('http://127.0.0.1:$port/releases/latest'), useProxy: true),
      throwsA(isA<UpdateRequestException>().having((error) => error.transport, 'transport', isTrue)),
    );
    }, createHttpClient: (context) => _RealHttp().createHttpClient(context));
  });

  testWidgets('update dialog downloads then tells the user to finish the installer', (tester) async {
    final offer = parseGithubRelease(jsonEncode({
      'tag_name': 'v9.9.9',
      'body': 'Newer build.',
      'assets': [
        {'name': 'News-Setup-9.9.9.exe', 'browser_download_url': 'https://example.com/News-Setup-9.9.9.exe'},
      ],
    }))!;
    var downloads = 0;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () {
                showDialog<void>(
                  context: context,
                  builder: (context) => AppUpdateDialog(
                    currentVersion: '1.1.0',
                    offer: offer,
                    onLater: () async {},
                    download: (onProgress) async {
                      downloads += 1;
                      onProgress(5, 10);
                      onProgress(10, 10);
                    },
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('发现新版本 9.9.9'), findsOneWidget);
    expect(find.text('当前版本 1.1.0'), findsOneWidget);
    expect(find.text('下载完成后会打开安装程序。你在安装窗口里自己确认安装即可。'), findsOneWidget);
    await tester.tap(find.text('下载并打开安装程序'));
    await tester.pumpAndSettle();
    expect(downloads, 1);
    expect(find.textContaining('安装程序已打开'), findsOneWidget);
    expect(find.textContaining('不会自动安装'), findsOneWidget);
  });
}

class _RealHttp extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => super.createHttpClient(context);
}

class _ScriptedTransport implements UpdateTransport {
  final proxyUses = <bool>[];

  bool _blocked(Uri uri) => uri.host == 'github.com' || uri.host == 'api.github.com';

  @override
  Future<String> getText(Uri uri, {required bool useProxy}) async {
    proxyUses.add(useProxy);
    if (_blocked(uri)) throw UpdateRequestException('transport');
    return jsonEncode({
      'tag_name': 'v1.2.0',
      'body': 'notes',
      'assets': [
        {
          'name': 'News-Setup-1.2.0.exe',
          'browser_download_url': 'https://github.com/martjay/AI-News-Reader/releases/download/v1.2.0/News-Setup-1.2.0.exe',
        },
      ],
    });
  }

  @override
  Future<void> download(
    Uri uri,
    File dest, {
    required bool useProxy,
    void Function(int received, int? total)? onProgress,
  }) async {
    proxyUses.add(useProxy);
    if (_blocked(uri)) throw UpdateRequestException('transport');
    dest.writeAsBytesSync([0x4D, 0x5A, 9, 9]);
    onProgress?.call(4, 4);
  }
}
