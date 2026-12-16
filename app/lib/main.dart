import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';
import 'package:video_player_win/video_player_win.dart';
import 'package:window_manager/window_manager.dart';

import 'app/app.dart';
import 'core/desktop_tray.dart';
import 'core/news_controller.dart';
import 'core/settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = FlutterError.presentError;
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('uncaught: ${error.runtimeType}\n$stack');
    return true;
  };
  ErrorWidget.builder = (details) {
    return const ColoredBox(
      color: Color(0xFF1A1714),
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            '这一页没有显示出来。\nThis page could not be shown.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xFFE6DFD4), fontSize: 14, height: 1.5),
          ),
        ),
      ),
    );
  };
  if (Platform.isWindows) {
    WindowsVideoPlayer.registerWith();
  }
  if (Platform.isAndroid) {
    await applyWorkaroundToOpenSqlite3OnOldAndroidVersions();
  }

  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    await windowManager.ensureInitialized();
    const options = WindowOptions(
      size: Size(1200, 800),
      minimumSize: Size(420, 560),
      center: true,
      title: '新闻',
      backgroundColor: Color(0xFF1A1714),
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.setTitle('新闻');
      await windowManager.center();
      await windowManager.show();
      await windowManager.focus();
    });
  }

  final container = ProviderContainer();
  await container.read(settingsProvider.notifier).hydrate();
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const _Bootstrap(child: InkBriefApp()),
    ),
  );
}

class _Bootstrap extends ConsumerStatefulWidget {
  const _Bootstrap({required this.child});
  final Widget child;

  @override
  ConsumerState<_Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends ConsumerState<_Bootstrap> with WidgetsBindingObserver {
  DesktopTray? _tray;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(newsProvider.notifier).bootstrap();
      final tray = DesktopTray(() => ref.read(settingsProvider));
      _tray = tray;
      unawaited(tray.start());
    });
  }

  @override
  void dispose() {
    _tray?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(settingsProvider.select((s) => s.language), (previous, next) {
      if (previous != next) unawaited(_tray?.applyMenu());
    });
    return widget.child;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      ref.read(settingsProvider.notifier).touchVisit();
    }
  }
}
