import 'package:flutter/material.dart';

import '../../core/input_check.dart';
import '../../core/settings.dart';
import '../../core/translate_providers.dart';
import '../../core/translate_quota.dart';
import '../../l10n/app_localizations.dart';
import '../../services/open_link.dart';
import '../../services/openai_probe.dart';
import '../../services/translate_service.dart';
import '../theme/tokens.dart';

class TranslateSetup extends StatelessWidget {
  const TranslateSetup({super.key, required this.palette, required this.settings, required this.onChanged});

  final AppPalette palette;
  final AppSettings settings;
  final ValueChanged<List<TranslateProvider>> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final chinese = settings.isZh;
    final providers = settings.providers;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.translateOrderHint, style: TextStyle(color: palette.fgMuted, fontSize: AppTokens.caption, height: 1.5)),
        const SizedBox(height: AppTokens.s8),
        ReorderableListView(
          shrinkWrap: true,
          primary: false,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          onReorder: (oldIndex, newIndex) {
            var target = newIndex;
            if (target > oldIndex) target -= 1;
            final next = [...providers];
            final moved = next.removeAt(oldIndex);
            next.insert(target, moved);
            onChanged(next);
          },
          children: [
            for (var i = 0; i < providers.length; i++)
              _ProviderRow(
                key: ValueKey(providers[i].id),
                palette: palette,
                provider: providers[i],
                index: i,
                chinese: chinese,
                onToggle: (on) => onChanged([
                  for (final item in providers) if (item.id == providers[i].id) item.copyWith(enabled: on) else item,
                ]),
                onEdit: providers[i].builtin
                    ? null
                    : () async {
                        final edited = await showProviderEditor(context, palette, providers[i], chinese);
                        if (edited == null) return;
                        onChanged([for (final item in providers) if (item.id == edited.id) edited else item]);
                      },
                onDelete: providers[i].builtin
                    ? null
                    : () => onChanged([for (final item in providers) if (item.id != providers[i].id) item]),
              ),
          ],
        ),
        const SizedBox(height: AppTokens.s8),
        Align(
          alignment: Alignment.centerLeft,
          child: Builder(
            builder: (buttonContext) => OutlinedButton.icon(
            onPressed: () async {
              final kind = await _pickProviderKind(buttonContext, palette, chinese);
              if (kind == null || !context.mounted) return;
              final created = await showProviderEditor(
                context,
                palette,
                TranslateProvider(
                  id: 'p-${DateTime.now().microsecondsSinceEpoch}',
                  kind: kind,
                  baseUrl: switch (kind) {
                    'openai' => 'https://api.deepseek.com/v1',
                    'deepl' => 'https://api-free.deepl.com',
                    _ => '',
                  },
                  freeChars: defaultMonthlyFreeChars(
                    kind,
                    baseUrl: kind == 'deepl' ? 'https://api-free.deepl.com' : '',
                  ),
                  keys: const [''],
                  models: kind == 'openai' ? const [''] : const [],
                ),
                chinese,
              );
              if (created == null) return;
              onChanged([...providers, created]);
            },
              icon: const Icon(Icons.add, size: 16),
              label: Text(l10n.translateAdd),
            ),
          ),
        ),
      ],
    );
  }
}

Future<String?> _pickProviderKind(BuildContext context, AppPalette palette, bool chinese) {
  final button = context.findRenderObject()! as RenderBox;
  final overlay = Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
  final origin = button.localToGlobal(Offset.zero, ancestor: overlay);
  return showMenu<String>(
    context: context,
    position: RelativeRect.fromRect(origin & button.size, Offset.zero & overlay.size),
    color: palette.bgElevated,
    surfaceTintColor: const Color(0x00000000),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTokens.radius)),
    constraints: const BoxConstraints(minWidth: 220, maxWidth: 280),
    items: [
      for (final kind in TranslateProvider.addable)
        PopupMenuItem<String>(
          value: kind,
          height: 44,
          child: Text(TranslateProvider(id: kind, kind: kind).label(chinese), style: TextStyle(color: palette.fg)),
        ),
    ],
  );
}

class _ProviderRow extends StatelessWidget {
  const _ProviderRow({
    super.key,
    required this.palette,
    required this.provider,
    required this.index,
    required this.chinese,
    required this.onToggle,
    required this.onEdit,
    required this.onDelete,
  });

  final AppPalette palette;
  final TranslateProvider provider;
  final int index;
  final bool chinese;
  final ValueChanged<bool> onToggle;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  String _detail(AppLocalizations l10n) {
    if (provider.builtin) return l10n.translateFree;
    if (!provider.ready) return l10n.translateInactive;
    if (provider.kind == 'baidu') {
      if (provider.filledKeys.isEmpty) return l10n.translateReady;
      return '${l10n.translateReady} · ${provider.filledKeys.length} ${l10n.translateApiKey}';
    }
    final keys = '${provider.filledKeys.length} ${l10n.translateKeys}';
    if (!provider.usesModels || provider.filledModels.isEmpty) return '${l10n.translateReady} · $keys';
    return '${l10n.translateReady} · $keys · ${provider.filledModels.join(', ')}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final detail = _detail(l10n);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.s8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: palette.bgElevated,
          borderRadius: BorderRadius.circular(AppTokens.radius),
          border: Border.all(color: provider.enabled ? palette.border : palette.bgMuted),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
          child: Row(
            children: [
              ReorderableDragStartListener(
                index: index,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Icon(Icons.drag_handle, size: 18, color: palette.fgMuted),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(provider.label(chinese), style: TextStyle(color: palette.fg, fontSize: AppTokens.body, fontWeight: FontWeight.w600)),
                    Text(detail, style: TextStyle(color: palette.fgMuted, fontSize: AppTokens.caption)),
                    if (!provider.builtin) _QuotaLine(palette: palette, provider: provider),
                  ],
                ),
              ),
              if (provider.applyUrl case final url?)
                TextButton(
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 8)),
                  onPressed: () => openOriginal(url),
                  child: Text(l10n.translateApply),
                ),
              if (provider.builtin)
                TextButton(
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 8)),
                  onPressed: () => _probeProvider(context, palette, provider),
                  child: Text(l10n.translateTestTranslation),
                ),
              if (onEdit != null)
                IconButton(
                  tooltip: l10n.translateEdit,
                  onPressed: onEdit,
                  icon: Icon(Icons.edit_outlined, size: 16, color: palette.fgMuted),
                ),
              if (onDelete != null)
                IconButton(
                  tooltip: l10n.translateDelete,
                  onPressed: onDelete,
                  icon: Icon(Icons.close, size: 16, color: palette.fgMuted),
                ),
              Switch(
                value: provider.enabled,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                activeThumbColor: palette.primaryFg,
                activeTrackColor: palette.primary,
                onChanged: onToggle,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<TranslateProvider?> showProviderEditor(
  BuildContext context,
  AppPalette palette,
  TranslateProvider initial,
  bool chinese,
) {
  return showDialog<TranslateProvider>(
    context: context,
    builder: (dialogContext) => _ProviderEditor(palette: palette, initial: initial, chinese: chinese),
  );
}

class _ProviderEditor extends StatefulWidget {
  const _ProviderEditor({required this.palette, required this.initial, required this.chinese});

  final AppPalette palette;
  final TranslateProvider initial;
  final bool chinese;

  @override
  State<_ProviderEditor> createState() => _ProviderEditorState();
}

class _ProviderEditorState extends State<_ProviderEditor> {
  late final TextEditingController _name;
  late final TextEditingController _base;
  late final TextEditingController _appId;
  late final TextEditingController _token;
  late final List<TextEditingController> _keys;
  late final List<TextEditingController> _models;
  late final TextEditingController _query;
  late final TextEditingController _free;
  var _obscure = true;
  var _busy = false;
  var _fetched = false;
  var _statusOk = false;
  String _status = '';
  List<String> _catalog = const [];

  @override
  void initState() {
    super.initState();
    final provider = widget.initial;
    _name = TextEditingController(text: provider.name);
    _base = TextEditingController(text: provider.baseUrl);
    _appId = TextEditingController(text: provider.appId);
    _token = TextEditingController(text: provider.token);
    _keys = [for (final key in provider.keys.isEmpty ? const [''] : provider.keys) TextEditingController(text: key)];
    _models = [for (final model in provider.models) if (model.trim().isNotEmpty) TextEditingController(text: model.trim())];
    _query = TextEditingController();
    _free = TextEditingController(text: provider.freeChars > 0 ? '${provider.freeChars}' : '');
    _query.addListener(() {
      if (mounted) setState(() {});
    });
    _base.addListener(() {
      if (mounted && widget.initial.kind == 'openai') setState(() {});
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _base.dispose();
    _appId.dispose();
    _token.dispose();
    for (final controller in _keys) {
      controller.dispose();
    }
    for (final controller in _models) {
      controller.dispose();
    }
    _query.dispose();
    _free.dispose();
    super.dispose();
  }

  List<String> get _filledKeys => [for (final controller in _keys) if (controller.text.trim().isNotEmpty) controller.text.trim()];

  bool _modelSelected(String id) => _models.any((controller) => controller.text.trim() == id);

  void _note(String message, {required bool ok}) {
    setState(() {
      _busy = false;
      _statusOk = ok;
      _status = message;
    });
  }

  Future<void> _fetchModels(AppLocalizations l10n) async {
    final base = _base.text.trim();
    if (!acceptableHttpUrl(base) || base.isEmpty) {
      _note(l10n.translateNeedBase, ok: false);
      return;
    }
    final keys = _filledKeys;
    if (keys.isEmpty) {
      _note(l10n.translateNeedKey, ok: false);
      return;
    }
    setState(() => _busy = true);
    Object? last;
    for (final key in keys) {
      try {
        final ids = await fetchOpenAiModels(baseUrl: base, key: key);
        if (!mounted) return;
        setState(() {
          _busy = false;
          _fetched = true;
          _catalog = ids;
          _statusOk = true;
          _status = l10n.translateModelsFetched(ids.length);
        });
        return;
      } catch (error) {
        last = error;
      }
    }
    if (!mounted) return;
    _note('$last'.replaceFirst('Exception: ', ''), ok: false);
  }

  Future<void> _testConnection(AppLocalizations l10n) async {
    final base = _base.text.trim();
    if (!acceptableHttpUrl(base) || base.isEmpty) {
      _note(l10n.translateNeedBase, ok: false);
      return;
    }
    final keys = _filledKeys;
    if (keys.isEmpty) {
      _note(l10n.translateNeedKey, ok: false);
      return;
    }
    final model = _models.map((controller) => controller.text.trim()).where((id) => id.isNotEmpty).firstOrNull;
    if (model == null) {
      _note(l10n.translateNeedModel, ok: false);
      return;
    }
    setState(() => _busy = true);
    Object? last;
    for (final key in keys) {
      try {
        final reply = await testOpenAiConnection(baseUrl: base, key: key, model: model);
        if (!mounted) return;
        final clipped = reply.length > 40 ? '${reply.substring(0, 40)}…' : reply;
        _note('${l10n.translateTestOk}：$clipped', ok: true);
        return;
      } catch (error) {
        last = error;
      }
    }
    if (!mounted) return;
    _note('$last'.replaceFirst('Exception: ', ''), ok: false);
  }

  void _removeKey(int index) {
    if (_keys.length == 1) {
      _keys.first.clear();
      setState(() {});
      return;
    }
    final removed = _keys.removeAt(index);
    setState(() {});
    removed.dispose();
  }

  Future<void> _testBaidu(AppLocalizations l10n) async {
    final appId = _appId.text.trim();
    if (appId.isEmpty) {
      _note(l10n.translateNeedAppId, ok: false);
      return;
    }
    final apiKeys = _filledKeys;
    final secret = _token.text.trim();
    if (apiKeys.isEmpty && secret.isEmpty) {
      _note(l10n.translateNeedKey, ok: false);
      return;
    }
    setState(() => _busy = true);
    final service = TranslateService();
    final lines = <String>[];
    var ok = false;
    try {
      for (var i = 0; i < apiKeys.length; i++) {
        final label = '${l10n.translateApiKey} ${i + 1}';
        try {
          final text = await service.translateSample(
            TranslateProvider(id: 'probe', kind: 'baidu', appId: appId, keys: [apiKeys[i]]),
          );
          ok = true;
          lines.add('$label：$text');
        } catch (error) {
          lines.add('$label：${briefTranslateFailure(error)}');
        }
      }
      if (secret.isNotEmpty) {
        try {
          final text = await service.translateSample(
            TranslateProvider(id: 'probe', kind: 'baidu', appId: appId, token: secret),
          );
          ok = true;
          lines.add('${l10n.translateKeys}：$text');
        } catch (error) {
          lines.add('${l10n.translateKeys}：${briefTranslateFailure(error)}');
        }
      }
    } finally {
      service.close();
    }
    if (!mounted) return;
    _note(lines.join('\n'), ok: ok);
  }

  void _addModel(String raw) {
    final id = raw.trim();
    if (id.isEmpty || _modelSelected(id)) return;
    setState(() => _models.add(TextEditingController(text: id)));
  }

  void _removeModel(int index) {
    final removed = _models.removeAt(index);
    setState(() {});
    removed.dispose();
  }

  void _reorderModels(int oldIndex, int newIndex) {
    setState(() {
      var target = newIndex;
      if (target > oldIndex) target -= 1;
      final moved = _models.removeAt(oldIndex);
      _models.insert(target, moved);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = widget.palette;
    final provider = widget.initial;
    final wide = provider.usesModels;
    if (wide) {
      final view = MediaQuery.sizeOf(context);
      final phone = Theme.of(context).platform == TargetPlatform.android && view.shortestSide < 600;
      final safe = MediaQuery.paddingOf(context);
      final keyboard = MediaQuery.viewInsetsOf(context).bottom;
      final width = phone ? view.width - 32 : (view.width - 80).clamp(520.0, 960.0).toDouble();
      final height = phone
          ? view.height - safe.vertical - keyboard - 32
          : (view.height - 72).clamp(420.0, 760.0).toDouble();
      return Dialog(
        backgroundColor: palette.bgElevated,
        insetPadding: phone
            ? EdgeInsets.fromLTRB(16, 16 + safe.top, 16, 16 + safe.bottom)
            : const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        child: SizedBox(
          width: width,
          height: height,
          child: Padding(
            padding: EdgeInsets.fromLTRB(phone ? 16 : 24, 20, phone ? 16 : 24, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(provider.label(widget.chinese), style: TextStyle(color: palette.fg, fontSize: 18)),
                const SizedBox(height: AppTokens.s16),
                Expanded(child: _openAiColumns(l10n, palette, phone: phone)),
                const SizedBox(height: AppTokens.s8),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: _actions(context, l10n, provider)),
              ],
            ),
          ),
        ),
      );
    }
    return AlertDialog(
      scrollable: true,
      backgroundColor: palette.bgElevated,
      title: Text(provider.label(widget.chinese), style: TextStyle(color: palette.fg, fontSize: 18)),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: _credentialFields(l10n, palette, provider),
          ),
        ),
      ),
      actions: _actions(context, l10n, provider),
    );
  }

  List<Widget> _actions(BuildContext context, AppLocalizations l10n, TranslateProvider provider) {
    return [
      TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.actionBack)),
      FilledButton(
        onPressed: () {
          if (provider.usesBaseUrl && _base.text.trim().isNotEmpty && !acceptableHttpUrl(_base.text.trim())) return;
          Navigator.pop(
            context,
            provider.copyWith(
              name: _name.text.trim(),
              baseUrl: _base.text.trim(),
              appId: _appId.text.trim(),
              keys: [for (final controller in _keys) controller.text.trim()].where((key) => key.isNotEmpty).toList(),
              token: _token.text.trim(),
              models: [for (final controller in _models) controller.text.trim()].where((model) => model.isNotEmpty).toList(),
              freeChars: () {
                final parsed = int.tryParse(_free.text.trim().replaceAll(',', '')) ?? 0;
                return parsed < 0 ? 0 : parsed;
              }(),
            ),
          );
        },
        child: Text(l10n.done),
      ),
    ];
  }

  List<Widget> _credentialFields(AppLocalizations l10n, AppPalette palette, TranslateProvider provider) {
    final applyUrl = translateApplyUrl(kind: provider.kind, baseUrl: provider.kind == 'openai' ? _base.text : provider.baseUrl);
    return [
      if (applyUrl != null)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => openOriginal(applyUrl),
            icon: const Icon(Icons.open_in_new, size: 16),
            label: Text(l10n.translateApply),
          ),
        ),
      if (provider.kind == 'openai') ...[
        Text(l10n.translateName, style: TextStyle(color: palette.fgMuted, fontSize: AppTokens.caption)),
        const SizedBox(height: AppTokens.s8),
        TextField(controller: _name, style: TextStyle(color: palette.inputFg)),
        const SizedBox(height: AppTokens.s12),
      ],
      if (provider.usesBaseUrl) ...[
        Text(l10n.translationBaseUrl, style: TextStyle(color: palette.fgMuted, fontSize: AppTokens.caption)),
        const SizedBox(height: AppTokens.s8),
        TextField(controller: _base, style: TextStyle(color: palette.inputFg)),
        const SizedBox(height: AppTokens.s12),
      ],
      if (provider.usesAppId) ...[
        Text(_appIdLabel(l10n, provider.kind), style: TextStyle(color: palette.fgMuted, fontSize: AppTokens.caption)),
        const SizedBox(height: AppTokens.s8),
        TextField(controller: _appId, style: TextStyle(color: palette.inputFg)),
        const SizedBox(height: AppTokens.s12),
      ],
      if (provider.kind == 'baidu') ...[
        Text(l10n.translateKeys, style: TextStyle(color: palette.fgMuted, fontSize: AppTokens.caption)),
        const SizedBox(height: AppTokens.s8),
        TextField(controller: _token, obscureText: _obscure, style: TextStyle(color: palette.inputFg)),
        const SizedBox(height: AppTokens.s8),
        Text(l10n.translateSecretHint, style: TextStyle(color: palette.fgMuted, fontSize: AppTokens.caption, height: 1.4)),
        const SizedBox(height: AppTokens.s12),
      ],
      if (provider.kind == 'youdao') ...[
        ..._keyList(l10n, palette, label: l10n.translateYoudaoKey, addLabel: l10n.translateAddKey),
        Text(l10n.translateYoudaoHint, style: TextStyle(color: palette.fgMuted, fontSize: AppTokens.caption, height: 1.4)),
        const SizedBox(height: AppTokens.s12),
        ..._monthlyCap(l10n, palette),
      ],
      if (provider.kind != 'baidu' && provider.kind != 'youdao') ...[
        ..._keyList(l10n, palette, label: l10n.translateKeys, addLabel: l10n.translateAddKey),
        ..._monthlyCap(l10n, palette),
      ],
      if (provider.kind == 'baidu') ...[
        ..._keyList(l10n, palette, label: l10n.translateApiKey, addLabel: l10n.translateAddApiKey),
        Text(l10n.translateApiKeyHint, style: TextStyle(color: palette.fgMuted, fontSize: AppTokens.caption, height: 1.4)),
        const SizedBox(height: AppTokens.s12),
        ..._monthlyCap(l10n, palette),
        Wrap(
          spacing: AppTokens.s8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton(onPressed: _busy ? null : () => _testBaidu(l10n), child: Text(l10n.translateTestTranslation)),
            if (_busy) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          ],
        ),
        if (_status.isNotEmpty) ...[
          const SizedBox(height: AppTokens.s8),
          Text(_status, style: TextStyle(color: _statusOk ? palette.fg : palette.danger, fontSize: AppTokens.caption, height: 1.4)),
        ],
      ],
    ];
  }

  List<Widget> _keyList(AppLocalizations l10n, AppPalette palette, {required String label, required String addLabel}) {
    return [
      Text(label, style: TextStyle(color: palette.fgMuted, fontSize: AppTokens.caption)),
      const SizedBox(height: AppTokens.s8),
      for (var i = 0; i < _keys.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: AppTokens.s8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _keys[i],
                  obscureText: _obscure,
                  style: TextStyle(color: palette.inputFg),
                  decoration: InputDecoration(
                    suffixIcon: IconButton(
                      onPressed: () => setState(() => _obscure = !_obscure),
                      icon: Icon(_obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 18, color: palette.fgMuted),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: l10n.translateDelete,
                onPressed: () => _removeKey(i),
                icon: Icon(Icons.close, size: 16, color: palette.fgMuted),
              ),
            ],
          ),
        ),
      TextButton(onPressed: () => setState(() => _keys.add(TextEditingController())), child: Text(addLabel)),
      const SizedBox(height: AppTokens.s8),
    ];
  }

  Widget _openAiColumns(AppLocalizations l10n, AppPalette palette, {required bool phone}) {
    if (phone) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 3, child: _selectedColumn(l10n, palette, phone: true)),
          const SizedBox(height: AppTokens.s12),
          Expanded(flex: 2, child: _catalogPane(l10n, palette, phone: true)),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final left = (constraints.maxWidth * 0.4).clamp(240.0, 360.0);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: left, child: _selectedColumn(l10n, palette, phone: false)),
            const SizedBox(width: AppTokens.s16),
            Expanded(child: _catalogPane(l10n, palette, phone: false)),
          ],
        );
      },
    );
  }

  Widget _selectedColumn(AppLocalizations l10n, AppPalette palette, {required bool phone}) {
    return ReorderableListView.builder(
      primary: false,
      padding: const EdgeInsets.only(right: 20),
      buildDefaultDragHandles: false,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ..._credentialFields(l10n, palette, widget.initial),
          const SizedBox(height: AppTokens.s8),
          if (phone)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OutlinedButton(onPressed: _busy ? null : () => _fetchModels(l10n), child: Text(l10n.translateFetchModels)),
                const SizedBox(height: AppTokens.s8),
                OutlinedButton(onPressed: _busy ? null : () => _testConnection(l10n), child: Text(l10n.translateTestConnection)),
                if (_busy) ...[
                  const SizedBox(height: AppTokens.s8),
                  const Center(child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))),
                ],
              ],
            )
          else
            Wrap(
              spacing: AppTokens.s8,
              runSpacing: AppTokens.s8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton(onPressed: _busy ? null : () => _fetchModels(l10n), child: Text(l10n.translateFetchModels)),
                OutlinedButton(onPressed: _busy ? null : () => _testConnection(l10n), child: Text(l10n.translateTestConnection)),
                if (_busy) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
              ],
            ),
          if (_status.isNotEmpty) ...[
            const SizedBox(height: AppTokens.s8),
            Text(_status, style: TextStyle(color: _statusOk ? palette.fg : palette.danger, fontSize: AppTokens.caption, height: 1.4)),
          ],
          const SizedBox(height: AppTokens.s16),
          Text(l10n.translateModelSelected, style: TextStyle(color: palette.fgMuted, fontSize: AppTokens.caption)),
          const SizedBox(height: AppTokens.s8),
          if (_models.isEmpty) Text(l10n.translateNeedModel, style: TextStyle(color: palette.fgMuted, fontSize: AppTokens.caption)),
        ],
      ),
      itemCount: _models.length,
      onReorder: _reorderModels,
      itemBuilder: (context, i) {
        return Padding(
          key: ObjectKey(_models[i]),
          padding: const EdgeInsets.only(bottom: AppTokens.s8),
          child: Row(
            children: [
              ReorderableDragStartListener(
                index: i,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Icon(Icons.drag_handle, size: 18, color: palette.fgMuted),
                ),
              ),
              Expanded(child: TextField(controller: _models[i], style: TextStyle(color: palette.inputFg))),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => _removeModel(i),
                icon: Icon(Icons.close, size: 16, color: palette.fgMuted),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _catalogPane(AppLocalizations l10n, AppPalette palette, {required bool phone}) {
    final matches = matchingModelIds(_catalog, _query.text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.translateCatalog, style: TextStyle(color: palette.fgMuted, fontSize: AppTokens.caption)),
        const SizedBox(height: AppTokens.s8),
        if (phone)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _query,
                style: TextStyle(color: palette.inputFg),
                decoration: InputDecoration(hintText: l10n.translateModelSearch),
                onSubmitted: _addModel,
              ),
              const SizedBox(height: AppTokens.s8),
              OutlinedButton(onPressed: () => _addModel(_query.text), child: Text(l10n.translateAddModel)),
            ],
          )
        else
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _query,
                  style: TextStyle(color: palette.inputFg),
                  decoration: InputDecoration(hintText: l10n.translateModelSearch),
                  onSubmitted: _addModel,
                ),
              ),
              const SizedBox(width: AppTokens.s8),
              TextButton(onPressed: () => _addModel(_query.text), child: Text(l10n.translateAddModel)),
            ],
          ),
        const SizedBox(height: AppTokens.s8),
        Expanded(
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: palette.border),
              borderRadius: BorderRadius.circular(AppTokens.radius),
            ),
            child: !_fetched
                ? Padding(
                    padding: const EdgeInsets.all(AppTokens.s16),
                    child: Text(l10n.translateCatalogHint, style: TextStyle(color: palette.fgMuted, fontSize: AppTokens.caption, height: 1.5)),
                  )
                : matches.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(AppTokens.s16),
                        child: Text(l10n.translateNoMatch, style: TextStyle(color: palette.fgMuted, fontSize: AppTokens.caption)),
                      )
                    : ListView.builder(
                        itemCount: matches.length,
                        itemBuilder: (context, index) {
                          final id = matches[index];
                          final selected = _modelSelected(id);
                          return InkWell(
                            onTap: () {
                              if (!selected) {
                                _addModel(id);
                                return;
                              }
                              final at = _models.indexWhere((controller) => controller.text.trim() == id);
                              if (at >= 0) _removeModel(at);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: AppTokens.s12, vertical: 10),
                              child: Row(
                                children: [
                                  Icon(
                                    selected ? Icons.check_box_outlined : Icons.check_box_outline_blank,
                                    size: 16,
                                    color: selected ? palette.primary : palette.fgMuted,
                                  ),
                                  const SizedBox(width: AppTokens.s8),
                                  Expanded(child: Text(id, style: TextStyle(color: palette.fg, fontSize: AppTokens.body))),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ),
      ],
    );
  }

  List<Widget> _monthlyCap(AppLocalizations l10n, AppPalette palette) {
    return [
      Text(l10n.translateMonthlyFree, style: TextStyle(color: palette.fgMuted, fontSize: AppTokens.caption)),
      const SizedBox(height: AppTokens.s8),
      TextField(
        controller: _free,
        keyboardType: TextInputType.number,
        style: TextStyle(color: palette.inputFg),
      ),
      const SizedBox(height: AppTokens.s8),
      Text(l10n.translateMonthlyFreeHint, style: TextStyle(color: palette.fgMuted, fontSize: AppTokens.caption, height: 1.4)),
      const SizedBox(height: AppTokens.s12),
    ];
  }

  String _appIdLabel(AppLocalizations l10n, String kind) {
    return switch (kind) {
      'tencent' => 'SecretId',
      'aliyun' => 'AccessKey ID',
      _ => l10n.translateAppId,
    };
  }
}

Future<void> _probeProvider(BuildContext context, AppPalette palette, TranslateProvider provider) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => _ProbeDialog(palette: palette, provider: provider),
  );
}

class _ProbeDialog extends StatefulWidget {
  const _ProbeDialog({required this.palette, required this.provider});

  final AppPalette palette;
  final TranslateProvider provider;

  @override
  State<_ProbeDialog> createState() => _ProbeDialogState();
}

class _ProbeDialogState extends State<_ProbeDialog> {
  var _busy = true;
  var _ok = false;
  String _text = '';

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    final service = TranslateService();
    try {
      final text = await service.translateSample(widget.provider);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _ok = true;
        _text = text;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _ok = false;
        _text = briefTranslateFailure(error);
      });
    } finally {
      service.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = widget.palette;
    return AlertDialog(
      backgroundColor: palette.bgElevated,
      title: Text(l10n.translateTestTranslation, style: TextStyle(color: palette.fg, fontSize: 18)),
      content: _busy
          ? const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2))
          : Text(_text, style: TextStyle(color: _ok ? palette.fg : palette.danger, height: 1.4)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.done)),
      ],
    );
  }
}

class _QuotaLine extends StatelessWidget {
  const _QuotaLine({required this.palette, required this.provider});

  final AppPalette palette;
  final TranslateProvider provider;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: TranslateLedger.revision,
      builder: (context, _, _) {
        return FutureBuilder<TranslateLedger>(
          future: TranslateLedger.watch(),
          builder: (context, snapshot) {
            final use = snapshot.data?.current(provider.id);
            final halted = use?.halted ?? false;
            if (!halted && provider.freeChars <= 0) return const SizedBox.shrink();
            final used = formatCharCount(use?.chars ?? 0);
            final cap = provider.freeChars > 0 ? ' / ${formatCharCount(provider.freeChars)}' : '';
            final reason = (use?.reason ?? '').trim();
            return Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                children: [
                  Text(
                    halted && reason.isNotEmpty ? reason : '$used$cap',
                    style: TextStyle(color: halted ? palette.danger : palette.fgMuted, fontSize: AppTokens.caption, height: 1.3),
                  ),
                  if (halted)
                    TextButton(
                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 8)),
                      onPressed: () => TranslateLedger.clearHalt(provider.id),
                      child: Text(l10n.translateQuotaResume),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
