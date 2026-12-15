import 'dart:io';
import 'dart:math' as math;

import 'package:ai_news_reader/core/translate_providers.dart';
import 'package:ai_news_reader/l10n/app_localizations.dart';
import 'package:ai_news_reader/ui/article/article_pane.dart';
import 'package:ai_news_reader/ui/settings/settings_page.dart';
import 'package:ai_news_reader/ui/settings/translate_setup.dart';
import 'package:ai_news_reader/ui/theme/tokens.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:news_core/news_core.dart';

void main() {
  test('catalog parses bundled yaml shape', () {
    const yaml = '''
snapshot:
  defaultUrl: ""
sources:
  - id: qbitai
    name: 量子位
    nameEn: QbitAI
    category: china
    access: direct
    type: rss
    url: https://www.qbitai.com/feed
    home: https://www.qbitai.com
    intervalMinutes: 15
''';
    final catalog = SourceCatalog.parse(yaml);
    expect(catalog.byId('qbitai')?.name, '量子位');
  });

  test('bundled source names are readable Chinese or Latin brands', () {
    final yaml = File('../config/sources.yaml').readAsStringSync();
    final catalog = SourceCatalog.parse(yaml);
    expect(catalog.byId('qbitai')?.name, '量子位');
    expect(catalog.byId('jiqizhixin')?.name, '机器之心');
    expect(catalog.byId('zhihu')?.name, '知乎热榜');
    expect(catalog.byId('weibo')?.name, '微博热搜');
    final han = RegExp(r'[\u4e00-\u9fff]');
    for (final source in catalog.sources) {
      expect(source.name.contains('\uFFFD'), isFalse, reason: source.id);
      if (han.hasMatch(source.name)) {
        expect(source.name.contains('?'), isFalse, reason: source.id);
      }
    }
  });

  testWidgets('settings keeps developer fields behind advanced', (tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: SettingsPage(palette: AppPalette.light)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('语言'), findsOneWidget);
    expect(find.text('腾讯交互翻译'), findsOneWidget);
    expect(find.text('添加翻译接口'), findsOneWidget);
    expect(find.text('高级'), findsOneWidget);
    expect(find.text('宣纸'), findsOneWidget);
    expect(find.text('暖纸'), findsOneWidget);
    expect(find.text('夜墨'), findsOneWidget);
    expect(find.text('暮蓝'), findsOneWidget);
    expect(find.text('松绿'), findsOneWidget);
    expect(find.text('腾讯交互翻译'), findsOneWidget);
    expect(find.text('谷歌翻译'), findsOneWidget);
    expect(find.text('快照仓库（owner/repo）'), findsNothing);
    await tester.tap(find.text('高级'));
    await tester.pumpAndSettle();
    expect(find.text('快照仓库（owner/repo）'), findsOneWidget);
    expect(find.text('API Key（可选）'), findsNothing);
  });

  testWidgets('add-service menu stays inside a short window', (tester) async {
    tester.view.physicalSize = const Size(800, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: SettingsPage(palette: AppPalette.light)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final page = find.byWidgetPredicate((widget) => widget is ListView && !widget.shrinkWrap);
    final button = find.text('添加翻译接口');
    for (var i = 0; i < 8 && tester.getTopLeft(button).dy > 360; i++) {
      await tester.drag(page, const Offset(0, -160));
      await tester.pumpAndSettle();
    }
    await tester.tap(button);
    await tester.pumpAndSettle();

    final menu = find.ancestor(of: find.text('百度翻译'), matching: find.byType(SingleChildScrollView));
    expect(menu, findsOneWidget);
    final rect = tester.getRect(menu);
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(800));
    expect(rect.bottom, lessThanOrEqualTo(480));
    expect(find.text('OpenAI 兼容'), findsOneWidget);
  });

  testWidgets('openai editor can fetch models and test the connection', (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showProviderEditor(
                context,
                AppPalette.light,
                const TranslateProvider(
                  id: 'p',
                  kind: 'openai',
                  name: 'minimax flash',
                  baseUrl: 'http://127.0.0.1:3425/v1',
                  keys: ['secret'],
                  models: ['minimax-code/MiniMax-M3.1-Flash'],
                ),
                true,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('拉取模型'), findsOneWidget);
    expect(find.text('测试连通性'), findsOneWidget);
    expect(find.text('搜索或填写模型 ID'), findsOneWidget);
    expect(find.text('minimax-code/MiniMax-M3.1-Flash'), findsOneWidget);
    final catalog = tester.getRect(
      find.ancestor(of: find.text('拉取后在这里搜索并勾选，勾中的会出现在左侧。'), matching: find.byType(DecoratedBox)).first,
    );
    expect(catalog.left, greaterThan(tester.getTopLeft(find.text('拉取模型')).dx));
    expect(catalog.bottom, lessThanOrEqualTo(tester.getTopLeft(find.text('完成')).dy));
    expect(catalog.height, greaterThan(200));
  });

  testWidgets('selected models reorder by dragging the handle', (tester) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    TranslateProvider? saved;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                saved = await showProviderEditor(
                  context,
                  AppPalette.light,
                  const TranslateProvider(
                    id: 'p',
                    kind: 'openai',
                    name: 'minimax flash',
                    baseUrl: 'http://127.0.0.1:3425/v1',
                    keys: ['secret'],
                    models: ['first-model', 'second-model'],
                  ),
                  true,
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
    expect(find.byIcon(Icons.keyboard_arrow_up), findsNothing);
    expect(find.byIcon(Icons.keyboard_arrow_down), findsNothing);
    await tester.ensureVisible(find.text('second-model'));
    await tester.pumpAndSettle();
    final handles = find.byIcon(Icons.drag_handle);
    expect(handles, findsNWidgets(2));
    final center = tester.getCenter(handles.at(1));
    expect(center.dy, lessThan(tester.getTopLeft(find.text('完成')).dy - 8));
    final gesture = await tester.startGesture(center, kind: PointerDeviceKind.mouse);
    await tester.pump();
    await gesture.moveBy(const Offset(0, -120));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(saved?.models, ['second-model', 'first-model']);
  });

  testWidgets('reader table fits the column and keeps every cell', (tester) async {
    const rows = [
      ['Environment', 'Task', 'Train', 'Held out'],
      [
        'Causal Structure Lab',
        'Recover a causal graph given a limited number of experiments',
        '7,564',
        '113',
      ],
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 360,
              child: ReaderTable(
                rows: rows,
                style: const TextStyle(fontSize: 14, height: 1.4),
                palette: AppPalette.dark,
              ),
            ),
          ),
        ),
      ),
    );
    final table = tester.renderObject<RenderBox>(find.byType(Table));
    expect(table.size.width, lessThanOrEqualTo(360));
    expect(find.text('Held out'), findsOneWidget);
    expect(find.text('7,564'), findsOneWidget);
    final task = tester.renderObject<RenderBox>(find.textContaining('limited number of experiments'));
    expect(task.size.width, lessThan(360));
    expect(task.size.height, greaterThan(20));
  });

  test('reading themes keep body text in a comfortable contrast band', () {
    final argb = AppPalette.dark.bgElevated.toARGB32();
    expect((argb >> 16) & 0xFF, greaterThan(argb & 0xFF));
    expect(AppPalette.byId('missing').id, 'dark');
    expect(AppPalette.all.map((palette) => palette.id).toSet().length, AppPalette.all.length);
    for (final palette in AppPalette.all) {
      final body = _contrast(palette.fg, palette.bgElevated);
      expect(body, greaterThan(8), reason: palette.id);
      expect(body, lessThan(16), reason: palette.id);
      expect(_contrast(palette.fgMuted, palette.bg), greaterThan(4.5), reason: palette.id);
      expect(_contrast(palette.primaryFg, palette.primary), greaterThan(4.5), reason: palette.id);
    }
  });
}

double _contrast(Color foreground, Color background) {
  final light = _luminance(foreground);
  final dark = _luminance(background);
  final hi = light > dark ? light : dark;
  final lo = light > dark ? dark : light;
  return (hi + 0.05) / (lo + 0.05);
}

double _luminance(Color color) {
  double channel(double value) {
    return value <= 0.04045 ? value / 12.92 : math.pow((value + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * channel(color.r) + 0.7152 * channel(color.g) + 0.0722 * channel(color.b);
}
