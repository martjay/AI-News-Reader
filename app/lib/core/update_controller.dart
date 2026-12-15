import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:news_core/news_core.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'app_update.dart';

enum UpdatePhase { idle, checking, available, upToDate, downloading, opening, failed }

class UpdateView {
  const UpdateView({
    this.phase = UpdatePhase.idle,
    this.current = embeddedAppVersion,
    this.offer,
    this.progress,
    this.message = '',
  });

  final UpdatePhase phase;
  final String current;
  final ReleaseOffer? offer;
  final double? progress;
  final String message;

  UpdateView copyWith({
    UpdatePhase? phase,
    String? current,
    ReleaseOffer? offer,
    double? progress,
    String? message,
    bool clearOffer = false,
    bool clearProgress = false,
  }) {
    return UpdateView(
      phase: phase ?? this.phase,
      current: current ?? this.current,
      offer: clearOffer ? null : offer ?? this.offer,
      progress: clearProgress ? null : progress ?? this.progress,
      message: message ?? this.message,
    );
  }
}

final updateProvider = NotifierProvider<UpdateController, UpdateView>(UpdateController.new);

class UpdateController extends Notifier<UpdateView> {
  @override
  UpdateView build() => const UpdateView();

  Future<String> loadVersion() async {
    final version = await readInstalledVersion();
    state = state.copyWith(current: version);
    return version;
  }

  Future<ReleaseOffer?> check() async {
    state = state.copyWith(phase: UpdatePhase.checking, message: '', clearProgress: true);
    final current = AppVersion.parse(await loadVersion()) ?? AppVersion.parse(embeddedAppVersion)!;
    final proxy = await detectSystemProxy();
    final updater = AppUpdater(
      transport: IoUpdateTransport(systemProxy: proxy == null ? null : 'PROXY $proxy'),
      useProxy: proxy != null,
    );
    try {
      final offer = await updater.check();
      final newer = offer.version.isNewerThan(current);
      state = state.copyWith(
        phase: newer ? UpdatePhase.available : UpdatePhase.upToDate,
        offer: offer,
        clearProgress: true,
        message: '',
      );
      return newer ? offer : null;
    } on UpdateRequestException {
      state = state.copyWith(phase: UpdatePhase.failed, clearProgress: true);
      return null;
    }
  }

  Future<bool> dismissed(AppVersion version) async {
    final prefs = await SharedPreferences.getInstance();
    return !shouldPromptUpdate(dismissed: prefs.getString(dismissedUpdateKey), available: version);
  }

  Future<void> dismiss(AppVersion version) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(dismissedUpdateKey, version.toString());
  }

  Future<void> downloadAndOpen(void Function(int received, int? total) onProgress) async {
    final offer = state.offer;
    if (offer == null || !offer.hasInstaller) {
      state = state.copyWith(phase: UpdatePhase.failed, message: 'no-installer');
      throw UpdateRequestException('no installer');
    }
    final proxy = await detectSystemProxy();
    final updater = AppUpdater(
      transport: IoUpdateTransport(systemProxy: proxy == null ? null : 'PROXY $proxy'),
      useProxy: proxy != null,
    );
    final dest = File(p.join(Directory.systemTemp.path, 'News-Setup-${offer.version}.exe'));
    state = state.copyWith(phase: UpdatePhase.downloading, progress: 0, message: '');
    try {
      await updater.downloadInstaller(
        offer,
        dest,
        onProgress: (received, total) {
          onProgress(received, total);
          final progress = total == null || total == 0 ? null : received / total;
          state = state.copyWith(phase: UpdatePhase.downloading, progress: progress);
        },
      );
      await openElevatedInstaller(dest.path);
      // The setup window is a separate process. Leave so it can replace this copy.
      exit(0);
    } on UpdateRequestException catch (error) {
      final cause = error.cause;
      final badPackage = cause is UpdateRequestException && cause.message == 'not an exe';
      state = state.copyWith(
        phase: UpdatePhase.failed,
        message: badPackage ? 'bad-package' : 'download-failed',
        clearProgress: true,
      );
      rethrow;
    }
  }
}

Future<String> readInstalledVersion() async {
  try {
    final info = await PackageInfo.fromPlatform();
    if (AppVersion.parse(info.version) != null) return info.version;
  } catch (_) {}
  return embeddedAppVersion;
}

Future<void> openElevatedInstaller(String exePath) async {
  if (!Platform.isWindows) {
    throw UpdateRequestException('installer launch is windows only');
  }
  if (!fileLooksLikeWindowsExe(File(exePath))) {
    throw UpdateRequestException('not an exe');
  }
  await Process.start(exePath, installerLaunchArguments(exePath), mode: ProcessStartMode.detached);
}
