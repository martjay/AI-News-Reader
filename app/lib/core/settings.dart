import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ui/theme/tokens.dart';
import 'feed_filter.dart';
import 'serial.dart';
import 'translate_providers.dart';

class AppSettings {
  const AppSettings({
    this.language = 'zh',
    this.theme = 'dark',
    this.fontScale = 1.0,
    this.enabledSources = const [],
    this.sourceOrder = const [],
    this.snapshotRepo = '',
    this.snapshotUrl = '',
    this.autoTranslate = true,
    this.showOriginal = false,
    this.providers = TranslateProvider.defaults,
    this.feedFilter = 'all',
    this.listPaneWidth = 400,
    this.lastVisitMs = 0,
    this.newSinceMs = 0,
    this.useSystemProxy = true,
    this.proxyUrl = '',
    this.ttsVoice = 'zh-CN-XiaoxiaoNeural',
    this.ttsVolume = 1.0,
    this.videoVolume = 1.0,
    this.closeToTray = true,
    this.seenSourceIds = const [],
    this.selectedId = '',
  });

  final String language;
  final String theme;
  final double fontScale;
  final List<String> enabledSources;
  final List<String> sourceOrder;
  final String snapshotRepo;
  final String snapshotUrl;
  final bool autoTranslate;
  final bool showOriginal;
  final List<TranslateProvider> providers;
  final String feedFilter;
  final double listPaneWidth;
  final int lastVisitMs;
  final int newSinceMs;
  final bool useSystemProxy;
  final String proxyUrl;
  final String ttsVoice;

  /// Playback loudness from 0 to 1. Kept across launches.
  final double ttsVolume;

  /// Video player loudness from 0 to 1. Kept across launches.
  final double videoVolume;
  final bool closeToTray;
  final List<String> seenSourceIds;
  final String selectedId;

  bool get isZh => language != 'en';
  bool get isDark => AppPalette.byId(theme).isDark;

  AppSettings copyWith({
    String? language,
    String? theme,
    double? fontScale,
    List<String>? enabledSources,
    List<String>? sourceOrder,
    String? snapshotRepo,
    String? snapshotUrl,
    bool? autoTranslate,
    bool? showOriginal,
    List<TranslateProvider>? providers,
    String? feedFilter,
    double? listPaneWidth,
    int? lastVisitMs,
    int? newSinceMs,
    bool? useSystemProxy,
    String? proxyUrl,
    String? ttsVoice,
    double? ttsVolume,
    double? videoVolume,
    bool? closeToTray,
    List<String>? seenSourceIds,
    String? selectedId,
  }) {
    return AppSettings(
      language: language ?? this.language,
      theme: theme ?? this.theme,
      fontScale: fontScale ?? this.fontScale,
      enabledSources: enabledSources ?? this.enabledSources,
      sourceOrder: sourceOrder ?? this.sourceOrder,
      snapshotRepo: snapshotRepo ?? this.snapshotRepo,
      snapshotUrl: snapshotUrl ?? this.snapshotUrl,
      autoTranslate: autoTranslate ?? this.autoTranslate,
      showOriginal: showOriginal ?? this.showOriginal,
      providers: providers ?? this.providers,
      feedFilter: feedFilter ?? this.feedFilter,
      listPaneWidth: listPaneWidth ?? this.listPaneWidth,
      lastVisitMs: lastVisitMs ?? this.lastVisitMs,
      newSinceMs: newSinceMs ?? this.newSinceMs,
      useSystemProxy: useSystemProxy ?? this.useSystemProxy,
      proxyUrl: proxyUrl ?? this.proxyUrl,
      ttsVoice: ttsVoice ?? this.ttsVoice,
      ttsVolume: ttsVolume ?? this.ttsVolume,
      videoVolume: videoVolume ?? this.videoVolume,
      closeToTray: closeToTray ?? this.closeToTray,
      seenSourceIds: seenSourceIds ?? this.seenSourceIds,
      selectedId: selectedId ?? this.selectedId,
    );
  }

  Map<String, dynamic> toJson() => {
        'language': language,
        'theme': theme,
        'fontScale': fontScale,
        'enabledSources': enabledSources,
        'sourceOrder': sourceOrder,
        'snapshotRepo': snapshotRepo,
        'snapshotUrl': snapshotUrl,
        'autoTranslate': autoTranslate,
        'showOriginal': showOriginal,
        'providers': [for (final provider in providers) provider.toJson()],
        'feedFilter': feedFilter,
        'listPaneWidth': listPaneWidth,
        'lastVisitMs': lastVisitMs,
        'newSinceMs': newSinceMs,
        'useSystemProxy': useSystemProxy,
        'proxyUrl': proxyUrl,
        'ttsVoice': ttsVoice,
        'ttsVolume': ttsVolume,
        'videoVolume': videoVolume,
        'closeToTray': closeToTray,
        'seenSourceIds': seenSourceIds,
        'selectedId': selectedId,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    return AppSettings(
      language: json['language'] as String? ?? 'zh',
      theme: AppPalette.byId(json['theme'] as String? ?? 'dark').id,
      fontScale: (json['fontScale'] as num?)?.toDouble() ?? 1.0,
      enabledSources: (json['enabledSources'] as List?)?.cast<String>() ?? const [],
      sourceOrder: (json['sourceOrder'] as List?)?.cast<String>() ?? const [],
      snapshotRepo: json['snapshotRepo'] as String? ?? '',
      snapshotUrl: json['snapshotUrl'] as String? ?? '',
      autoTranslate: json['autoTranslate'] as bool? ?? true,
      showOriginal: json['showOriginal'] as bool? ?? false,
      providers: decodeProviders(json['providers']),
      feedFilter: json['feedFilter'] as String? ?? 'all',
      listPaneWidth: (json['listPaneWidth'] as num?)?.toDouble() ?? 400,
      lastVisitMs: (json['lastVisitMs'] as num?)?.toInt() ?? 0,
      newSinceMs: (json['newSinceMs'] as num?)?.toInt() ?? 0,
      useSystemProxy: json['useSystemProxy'] as bool? ?? true,
      proxyUrl: json['proxyUrl'] as String? ?? '',
      ttsVoice: json['ttsVoice'] as String? ?? json['ttsVoiceZh'] as String? ?? 'zh-CN-XiaoxiaoNeural',
      ttsVolume: _storedVolume(json['ttsVolume']),
      videoVolume: _storedVolume(json['videoVolume']),
      closeToTray: json['closeToTray'] as bool? ?? true,
      seenSourceIds: (json['seenSourceIds'] as List?)?.cast<String>() ?? const [],
      selectedId: json['selectedId'] as String? ?? '',
    );
  }
}

double _storedVolume(Object? raw) {
  final value = raw is num ? raw.toDouble() : 1.0;
  if (value.isNaN) return 1;
  if (value < 0) return 0;
  if (value > 1) return 1;
  return value;
}

class SettingsNotifier extends Notifier<AppSettings> {
  static const _key = 'inkbrief.settings';
  static const _secretKey = 'inkbrief.translationSecrets';
  static const _legacySecretKey = 'inkbrief.translationApiKey';
  static const _storage = FlutterSecureStorage();
  final _writes = Serial();

  @override
  AppSettings build() => const AppSettings();

  Future<void> hydrate() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      Map<String, dynamic> decoded = const {};
      var next = const AppSettings();
      if (raw != null && raw.isNotEmpty) {
        decoded = jsonDecode(raw) as Map<String, dynamic>;
        next = AppSettings.fromJson(decoded);
      }
      final hadProviders = decoded['providers'] is List;
      var secrets = <String, ProviderSecret>{};
      var legacy = '';
      try {
        secrets = secretMapFromJson(await _storage.read(key: _secretKey));
        legacy = await _storage.read(key: _legacySecretKey) ?? '';
      } catch (e, st) {
        debugPrint('secure storage read failed: $e\n$st');
      }
      if (legacy.isEmpty) legacy = decoded['translationApiKey'] as String? ?? '';
      next = next.copyWith(providers: applySecretMap(next.providers, secrets));
      if (!hadProviders && legacy.trim().isNotEmpty && next.providers.every((provider) => provider.id != 'legacy-openai')) {
        next = next.copyWith(
          providers: [
            legacyOpenAiProvider(
              key: legacy,
              baseUrl: decoded['translationBaseUrl'] as String? ?? '',
              model: decoded['translationModel'] as String? ?? '',
            ),
            ...next.providers,
          ],
        );
      }
      state = next;
      await _persistCurrent();
    } catch (e, st) {
      debugPrint('settings hydrate failed: $e\n$st');
      state = const AppSettings();
    }
  }

  /// Applies [change] to the latest settings. Overlapping callers cannot drop each other's fields.
  Future<void> mutate(AppSettings Function(AppSettings current) change, {bool persist = true}) {
    state = change(state);
    if (!persist) return Future<void>.value();
    return _writes.run(_persistCurrent);
  }

  Future<void> update(AppSettings next, {bool persist = true}) {
    return mutate((_) => next, persist: persist);
  }

  Future<void> _persistCurrent() async {
    final next = state;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(next.toJson()));
    try {
      final secrets = {
        for (final provider in next.providers)
          if (provider.filledKeys.isNotEmpty || provider.token.trim().isNotEmpty)
            provider.id: ProviderSecret(
              keys: provider.filledKeys,
              token: provider.token.trim(),
              layout: provider.kind == 'baidu' ? baiduApiKeyLayout : '',
            ).toJson(),
      };
      if (secrets.isEmpty) {
        await _storage.delete(key: _secretKey);
      } else {
        await _storage.write(key: _secretKey, value: jsonEncode(secrets));
      }
      if (next.providers.any((provider) => provider.id == 'legacy-openai' && provider.filledKeys.isNotEmpty)) {
        await _storage.delete(key: _legacySecretKey);
      }
    } catch (e, st) {
      debugPrint('secure storage write failed: ${e.runtimeType}\n$st');
    }
  }

  Future<void> beginSession() {
    final now = DateTime.now().millisecondsSinceEpoch;
    return mutate((current) {
      final last = current.lastVisitMs;
      final newSince = last == 0 ? now - const Duration(hours: 24).inMilliseconds : last;
      return current.copyWith(newSinceMs: newSince, lastVisitMs: now);
    });
  }

  Future<void> touchVisit() {
    return mutate((current) => current.copyWith(lastVisitMs: DateTime.now().millisecondsSinceEpoch));
  }

  Future<void> setSourceEnabled(
    String id,
    bool on, {
    Iterable<String> catalogEnabledIds = const [],
  }) {
    return mutate((current) {
      final next = applySourceEnabled(
        enabledSources: current.enabledSources,
        seenSourceIds: current.seenSourceIds,
        catalogEnabledIds: catalogEnabledIds,
        id: id,
        on: on,
      );
      final seen = [...current.seenSourceIds];
      if (!seen.contains(id)) seen.add(id);
      return current.copyWith(enabledSources: next, seenSourceIds: seen);
    });
  }

  Future<void> disableSources(
    Iterable<String> ids, {
    Iterable<String> catalogEnabledIds = const [],
  }) {
    final turnOff = ids.toSet();
    if (turnOff.isEmpty) return Future<void>.value();
    return mutate((current) {
      final next = disableSourceIds(
        enabledSources: current.enabledSources,
        seenSourceIds: current.seenSourceIds,
        catalogEnabledIds: catalogEnabledIds,
        turnOff: turnOff,
      );
      return current.copyWith(enabledSources: next.enabled, seenSourceIds: next.seen);
    });
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);
