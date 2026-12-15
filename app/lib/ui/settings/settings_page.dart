import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/input_check.dart';
import '../../core/news_controller.dart';
import '../../core/settings.dart';
import '../../core/update_controller.dart';
import '../../l10n/app_localizations.dart';
import '../theme/tokens.dart';
import 'translate_setup.dart';
import 'update_dialog.dart';

const _authorQq = '398511660';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key, required this.palette});

  final AppPalette palette;

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  late final TextEditingController _repo;
  late final TextEditingController _url;
  late final TextEditingController _proxy;

  @override
  void initState() {
    super.initState();
    final s = ref.read(settingsProvider);
    _repo = TextEditingController(text: s.snapshotRepo);
    _url = TextEditingController(text: s.snapshotUrl);
    _proxy = TextEditingController(text: s.proxyUrl);
  }

  @override
  void dispose() {
    _repo.dispose();
    _url.dispose();
    _proxy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final p = widget.palette;

    return ListView(
      padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s16, AppTokens.s16, AppTokens.s32),
      children: [
        Text(l10n.settingsSectionAppearance, style: AppType.section(p.fg)),
        const SizedBox(height: AppTokens.s12),
        _row(p, l10n.actionLanguage, SegmentedButton<String>(
          segments: [
            ButtonSegment(value: 'zh', label: Text(l10n.langZh)),
            ButtonSegment(value: 'en', label: Text(l10n.langEn)),
          ],
          selected: {settings.language},
          onSelectionChanged: (v) => ref.read(settingsProvider.notifier).mutate((current) => current.copyWith(language: v.first)),
        )),
        const SizedBox(height: AppTokens.s12),
        _row(
          p,
          l10n.actionTheme,
          Wrap(
            spacing: AppTokens.s8,
            runSpacing: AppTokens.s8,
            children: [
              for (final choice in AppPalette.all)
                _ThemeChoice(
                  page: p,
                  choice: choice,
                  label: _themeLabel(l10n, choice.id),
                  selected: settings.theme == choice.id,
                  onTap: () => ref.read(settingsProvider.notifier).mutate((current) => current.copyWith(theme: choice.id)),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppTokens.s12),
        Text(l10n.fontSize, style: TextStyle(color: p.fgMuted, fontSize: AppTokens.caption)),
        Slider(
          value: settings.fontScale,
          min: 0.9,
          max: 1.3,
          divisions: 4,
          activeColor: p.primary,
          onChanged: (v) => ref.read(settingsProvider.notifier).mutate((current) => current.copyWith(fontScale: v), persist: false),
          onChangeEnd: (v) => ref.read(settingsProvider.notifier).mutate((current) => current.copyWith(fontScale: v)),
        ),
        const SizedBox(height: AppTokens.s24),
        Text(l10n.settingsSectionTranslate, style: AppType.section(p.fg)),
        const SizedBox(height: AppTokens.s8),
        Text(l10n.translationHint, style: TextStyle(color: p.fgMuted, fontSize: AppTokens.caption, height: 1.5)),
        const SizedBox(height: AppTokens.s12),
        TranslateSetup(
          palette: p,
          settings: settings,
          onChanged: (providers) {
            ref.read(settingsProvider.notifier).mutate((current) => current.copyWith(providers: providers));
          },
        ),
        _inlineSwitch(
          p,
          l10n.autoTranslate,
          settings.autoTranslate,
          (on) {
            ref.read(settingsProvider.notifier).mutate((current) => current.copyWith(autoTranslate: on));
            if (on) ref.read(newsProvider.notifier).translatePending();
          },
        ),
        _inlineSwitch(
          p,
          l10n.showOriginal,
          settings.showOriginal,
          (on) => ref.read(settingsProvider.notifier).mutate((current) => current.copyWith(showOriginal: on)),
        ),
        if (Platform.isWindows || Platform.isLinux || Platform.isMacOS)
          _inlineSwitch(
            p,
            l10n.closeToTray,
            settings.closeToTray,
            (on) => ref.read(settingsProvider.notifier).mutate((current) => current.copyWith(closeToTray: on)),
          ),
        const SizedBox(height: AppTokens.s12),
        Theme(
          data: Theme.of(context).copyWith(
            dividerColor: Colors.transparent,
            iconTheme: IconThemeData(size: 16, color: p.fgMuted),
            listTileTheme: const ListTileThemeData(
              dense: true,
              horizontalTitleGap: 2,
              minLeadingWidth: 16,
              visualDensity: VisualDensity.compact,
            ),
          ),
          child: ExpansionTile(
            controlAffinity: ListTileControlAffinity.leading,
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: AppTokens.s8),
            iconColor: p.fgMuted,
            collapsedIconColor: p.fgMuted,
            title: Text(l10n.settingsAdvanced, style: AppType.section(p.fg)),
            children: [
              Text(l10n.proxyHint, style: TextStyle(color: p.fgMuted, fontSize: AppTokens.caption, height: 1.5)),
              _inlineSwitch(
                p,
                l10n.useSystemProxy,
                settings.useSystemProxy,
                (on) async {
                  final proxy = _proxy.text.trim();
                  if (!_accept(context, acceptableProxy(proxy))) return;
                  await ref.read(settingsProvider.notifier).mutate(
                        (current) => current.copyWith(useSystemProxy: on, proxyUrl: proxy),
                      );
                  await applyProxyFromSettings(ref.read(settingsProvider));
                  if (context.mounted) _notifySaved(context);
                },
              ),
              Text(l10n.proxyUrl, style: TextStyle(color: p.fgMuted, fontSize: AppTokens.caption)),
              const SizedBox(height: AppTokens.s8),
              TextField(
                controller: _proxy,
                style: TextStyle(color: p.inputFg, fontSize: AppTokens.body),
                decoration: const InputDecoration(hintText: '127.0.0.1:7890'),
                onSubmitted: (_) => _saveProxy(context),
              ),
              const SizedBox(height: AppTokens.s8),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  onPressed: () async {
                    final saved = await _saveProxy(context);
                    if (saved) ref.read(newsProvider.notifier).refresh();
                  },
                  child: Text(l10n.done),
                ),
              ),
              const SizedBox(height: AppTokens.s16),
              Text(l10n.snapshotHint, style: TextStyle(color: p.fgMuted, fontSize: AppTokens.caption, height: 1.5)),
              const SizedBox(height: AppTokens.s12),
              Text(l10n.snapshotRepo, style: TextStyle(color: p.fgMuted, fontSize: AppTokens.caption)),
              const SizedBox(height: AppTokens.s8),
              TextField(
                controller: _repo,
                style: TextStyle(color: p.inputFg, fontSize: AppTokens.body),
                decoration: const InputDecoration(hintText: 'owner/repo'),
                onSubmitted: (v) => _saveSnapshot(context, repo: v.trim(), url: _url.text.trim()),
              ),
              const SizedBox(height: AppTokens.s12),
              Text(l10n.snapshotUrl, style: TextStyle(color: p.fgMuted, fontSize: AppTokens.caption)),
              const SizedBox(height: AppTokens.s8),
              TextField(
                controller: _url,
                style: TextStyle(color: p.inputFg, fontSize: AppTokens.body),
                decoration: const InputDecoration(hintText: 'https://.../snapshot.json'),
                onSubmitted: (v) => _saveSnapshot(context, repo: _repo.text.trim(), url: v.trim()),
              ),
              const SizedBox(height: AppTokens.s8),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  onPressed: () => _saveSnapshot(context, repo: _repo.text.trim(), url: _url.text.trim(), refresh: true),
                  child: Text(l10n.done),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppTokens.s24),
        Text(l10n.aboutTitle, style: AppType.section(p.fg)),
        const SizedBox(height: AppTokens.s8),
        Text(l10n.aboutBody, style: TextStyle(color: p.fgMuted, fontSize: AppTokens.body, height: 1.6)),
        const SizedBox(height: AppTokens.s12),
        _VersionLine(palette: p),
        if (Platform.isWindows) ...[
          const SizedBox(height: AppTokens.s8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: () => _checkUpdate(context),
              child: Text(l10n.checkForUpdate),
            ),
          ),
        ],
        const SizedBox(height: AppTokens.s12),
        _CopyAuthorRow(
          palette: p,
          label: l10n.authorQq,
          value: _authorQq,
          onTap: () => _copyAuthorQq(context),
        ),
      ],
    );
  }

  Future<void> _checkUpdate(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final notifier = ref.read(updateProvider.notifier);
    final offer = await notifier.check();
    if (!context.mounted) return;
    final view = ref.read(updateProvider);
    if (view.phase == UpdatePhase.upToDate) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.upToDate)));
      return;
    }
    if (offer == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.updateCheckFailed)));
      return;
    }
    if (!offer.hasInstaller) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.updateNoInstaller)));
      return;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AppUpdateDialog(
        currentVersion: view.current,
        offer: offer,
        onLater: () => notifier.dismiss(offer.version),
        download: (onProgress) => notifier.downloadAndOpen(onProgress),
      ),
    );
  }

  Future<void> _copyAuthorQq(BuildContext context) async {
    await Clipboard.setData(const ClipboardData(text: _authorQq));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context).qqCopied), duration: const Duration(seconds: 2)),
    );
  }

  bool _accept(BuildContext context, bool valid) {
    if (valid) return true;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context).settingsInvalid), duration: const Duration(seconds: 2)),
    );
    return false;
  }

  Future<bool> _saveProxy(BuildContext context) async {
    final proxy = _proxy.text.trim();
    if (!_accept(context, acceptableProxy(proxy))) return false;
    await ref.read(settingsProvider.notifier).mutate((current) => current.copyWith(proxyUrl: proxy));
    await applyProxyFromSettings(ref.read(settingsProvider));
    if (context.mounted) _notifySaved(context);
    return true;
  }

  Future<void> _saveSnapshot(BuildContext context, {required String repo, required String url, bool refresh = false}) async {
    if (!_accept(context, acceptableRepo(repo) && acceptableHttpUrl(url))) return;
    await ref.read(settingsProvider.notifier).mutate(
          (current) => current.copyWith(snapshotRepo: repo, snapshotUrl: url),
        );
    if (refresh) ref.read(newsProvider.notifier).refresh();
    if (context.mounted) _notifySaved(context);
  }

  void _notifySaved(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context).settingsSaved), duration: const Duration(seconds: 2)),
    );
  }

  Widget _inlineSwitch(AppPalette p, String label, bool value, ValueChanged<bool> onChanged) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 36,
            height: 22,
            child: FittedBox(
              fit: BoxFit.contain,
              alignment: Alignment.centerLeft,
              child: Switch(
                value: value,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                activeThumbColor: p.primaryFg,
                activeTrackColor: p.primary,
                onChanged: onChanged,
              ),
            ),
          ),
          const SizedBox(width: AppTokens.s8),
          Flexible(child: Text(label, style: TextStyle(color: p.fg, fontSize: AppTokens.body))),
        ],
      ),
    );
  }

  String _themeLabel(AppLocalizations l10n, String id) {
    return switch (id) {
      'light' => l10n.themeLight,
      'sepia' => l10n.themeSepia,
      'mist' => l10n.themeMist,
      'dusk' => l10n.themeDusk,
      'pine' => l10n.themePine,
      _ => l10n.themeDark,
    };
  }

  Widget _row(AppPalette p, String label, Widget child) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(color: p.fgMuted, fontSize: AppTokens.caption)),
        const SizedBox(height: AppTokens.s8),
        child,
      ],
    );
  }
}

class _ThemeChoice extends StatelessWidget {
  const _ThemeChoice({
    required this.page,
    required this.choice,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final AppPalette page;
  final AppPalette choice;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? page.bgMuted : page.bgElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: selected ? page.primary : page.border, width: selected ? 1.5 : 1),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 18,
                height: 18,
                alignment: Alignment.bottomRight,
                decoration: BoxDecoration(
                  color: choice.bg,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: choice.border),
                ),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: choice.primary,
                    borderRadius: const BorderRadius.only(topLeft: Radius.circular(4), bottomRight: Radius.circular(4)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  color: page.fg,
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VersionLine extends ConsumerStatefulWidget {
  const _VersionLine({required this.palette});

  final AppPalette palette;

  @override
  ConsumerState<_VersionLine> createState() => _VersionLineState();
}

class _VersionLineState extends ConsumerState<_VersionLine> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(updateProvider.notifier).loadVersion());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final version = ref.watch(updateProvider).current;
    return Text(l10n.currentVersion(version), style: TextStyle(color: widget.palette.fg, fontSize: AppTokens.body));
  }
}

class _CopyAuthorRow extends StatefulWidget {
  const _CopyAuthorRow({
    required this.palette,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final AppPalette palette;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  State<_CopyAuthorRow> createState() => _CopyAuthorRowState();
}

class _CopyAuthorRowState extends State<_CopyAuthorRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final muted = _hover ? p.fg : p.fgMuted;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppTokens.s8),
          child: Row(
            children: [
              Text(widget.label, style: TextStyle(color: muted, fontSize: AppTokens.body)),
              const SizedBox(width: AppTokens.s8),
              Flexible(
                child: Text(
                  widget.value,
                  style: TextStyle(color: p.fg, fontSize: AppTokens.body, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: AppTokens.s8),
              Icon(LucideIcons.copy, size: 14, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}
