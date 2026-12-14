import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_update.dart';
import '../../core/update_controller.dart';
import '../../l10n/app_localizations.dart';
import '../theme/tokens.dart';

enum _UpdateDialogStep { ready, downloading, opened, failed }

class AppUpdateDialog extends StatefulWidget {
  const AppUpdateDialog({
    super.key,
    required this.currentVersion,
    required this.offer,
    required this.download,
    required this.onLater,
  });

  final String currentVersion;
  final ReleaseOffer offer;
  final Future<void> Function(void Function(int received, int? total) onProgress) download;
  final Future<void> Function() onLater;

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<AppUpdateDialog> {
  _UpdateDialogStep _step = _UpdateDialogStep.ready;
  double? _progress;
  String _failure = '';

  Future<void> _download() async {
    setState(() {
      _step = _UpdateDialogStep.downloading;
      _progress = 0;
      _failure = '';
    });
    try {
      await widget.download((received, total) {
        if (!mounted) return;
        setState(() => _progress = total == null || total == 0 ? null : received / total);
      });
      if (!mounted) return;
      setState(() => _step = _UpdateDialogStep.opened);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _step = _UpdateDialogStep.failed;
        _failure = widget.offer.hasInstaller ? 'download' : 'missing';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final version = widget.offer.version.toString();
    final body = switch (_step) {
      _UpdateDialogStep.downloading => l10n.updateDownloading,
      _UpdateDialogStep.opened => l10n.updateOpened,
      _UpdateDialogStep.failed => _failure == 'missing' ? l10n.updateNoInstaller : l10n.updateDownloadFailed,
      _UpdateDialogStep.ready => widget.offer.hasInstaller ? l10n.updatePromptBody : l10n.updateNoInstaller,
    };
    return AlertDialog(
      title: Text(l10n.updateAvailable(version)),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.currentVersion(widget.currentVersion)),
            const SizedBox(height: AppTokens.s12),
            Text(body),
            if (widget.offer.notes.isNotEmpty && _step == _UpdateDialogStep.ready) ...[
              const SizedBox(height: AppTokens.s12),
              Text(widget.offer.notes, maxLines: 6, overflow: TextOverflow.ellipsis),
            ],
            if (_step == _UpdateDialogStep.downloading) ...[
              const SizedBox(height: AppTokens.s16),
              LinearProgressIndicator(value: _progress),
              if (_progress != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppTokens.s8),
                  child: Text('${(_progress! * 100).round()}%'),
                ),
            ],
          ],
        ),
      ),
      actions: [
        if (_step == _UpdateDialogStep.ready && widget.offer.hasInstaller)
          TextButton(
            onPressed: () async {
              await widget.onLater();
              if (context.mounted) Navigator.of(context).pop();
            },
            child: Text(l10n.updateLater),
          ),
        if (_step == _UpdateDialogStep.ready && widget.offer.hasInstaller)
          FilledButton(onPressed: _download, child: Text(l10n.updateDownload)),
        if (_step != _UpdateDialogStep.ready && _step != _UpdateDialogStep.downloading)
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.done)),
      ],
    );
  }
}

class UpdatePromptHost extends ConsumerStatefulWidget {
  const UpdatePromptHost({super.key});

  @override
  ConsumerState<UpdatePromptHost> createState() => _UpdatePromptHostState();
}

class _UpdatePromptHostState extends ConsumerState<UpdatePromptHost> {
  var _started = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _prompt());
  }

  Future<void> _prompt() async {
    if (_started || !Platform.isWindows) return;
    _started = true;
    final offer = await ref.read(updateProvider.notifier).check();
    if (!mounted || offer == null || !offer.hasInstaller) return;
    if (await ref.read(updateProvider.notifier).dismissed(offer.version)) return;
    if (!mounted) return;
    final current = ref.read(updateProvider).current;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AppUpdateDialog(
        currentVersion: current,
        offer: offer,
        onLater: () => ref.read(updateProvider.notifier).dismiss(offer.version),
        download: (onProgress) => ref.read(updateProvider.notifier).downloadAndOpen(onProgress),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
