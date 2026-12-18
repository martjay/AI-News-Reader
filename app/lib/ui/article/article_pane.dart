import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:news_core/news_core.dart';

import '../../core/article_export.dart';
import '../../core/article_record.dart';
import '../../core/body_fetch.dart';
import '../../core/relative_time.dart';
import '../../core/settings.dart';
import '../../core/tts_controller.dart';
import '../../core/tts_voices.dart';
import '../../l10n/app_localizations.dart';
import '../../services/image_clipboard.dart';
import '../../services/open_link.dart';
import 'article_shot.dart';
import 'article_video.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../widgets/empty_state.dart';
import '../widgets/paper_grain.dart';
import '../widgets/tts_player_bar.dart';

class ArticlePane extends StatelessWidget {
  const ArticlePane({
    super.key,
    required this.record,
    required this.catalog,
    required this.palette,
    required this.settings,
    required this.onToggleSaved,
    required this.onClose,
    this.onFetchBody,
    this.onTranslate,
    this.loadingBody = false,
    this.translatingBody = false,
    this.translateFailed = false,
    this.translateError,
  });

  final ArticleRecord? record;
  final SourceCatalog? catalog;
  final AppPalette palette;
  final AppSettings settings;
  final VoidCallback? onToggleSaved;
  final VoidCallback? onClose;
  final VoidCallback? onFetchBody;
  final VoidCallback? onTranslate;
  final bool loadingBody;
  final bool translatingBody;
  final bool translateFailed;
  final String? translateError;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ColoredBox(
      color: palette.bgElevated,
      child: Stack(
        children: [
          PaperGrain(color: palette.fg, tint: palette.primary),
          AnimatedSwitcher(
            duration: AppMotion.pane,
            switchInCurve: AppMotion.out,
            switchOutCurve: AppMotion.out,
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.topLeft,
              children: [...previous, ?current],
            ),
            transitionBuilder: (child, animation) {
              if (AppMotion.reduce(context)) return child;
              return AppMotion.fadeSlide(animation: animation, child: child);
            },
            child: record == null || catalog == null
                ? EmptyState(
                    key: const ValueKey('empty'),
                    palette: palette,
                    message: l10n.emptyArticle,
                    icon: LucideIcons.panelRight,
                    action: onClose == null
                        ? null
                        : OutlinedButton(onPressed: onClose, child: Text(l10n.actionBack)),
                  )
                : _ReaderBody(
                    key: ValueKey(record!.item.id),
                    rec: record!,
                    catalog: catalog!,
                    palette: palette,
                    settings: settings,
                    loadingBody: loadingBody,
                    translatingBody: translatingBody,
                    translateFailed: translateFailed,
                    translateError: translateError,
                    onToggleSaved: onToggleSaved,
                    onClose: onClose,
                    onFetchBody: onFetchBody,
                    onTranslate: onTranslate,
                  ),
          ),
          if (record != null)
            Positioned(
              left: AppTokens.s12,
              right: AppTokens.s12,
              bottom: AppTokens.s12,
              child: TtsPlayerBar(palette: palette, articleId: record!.item.id),
            ),
        ],
      ),
    );
  }
}

class _ReaderBody extends ConsumerStatefulWidget {
  const _ReaderBody({
    super.key,
    required this.rec,
    required this.catalog,
    required this.palette,
    required this.settings,
    required this.loadingBody,
    required this.translatingBody,
    required this.translateFailed,
    this.translateError,
    required this.onToggleSaved,
    required this.onClose,
    required this.onFetchBody,
    required this.onTranslate,
  });

  final ArticleRecord rec;
  final SourceCatalog catalog;
  final AppPalette palette;
  final AppSettings settings;
  final bool loadingBody;
  final bool translatingBody;
  final bool translateFailed;
  final String? translateError;
  final VoidCallback? onToggleSaved;
  final VoidCallback? onClose;
  final VoidCallback? onFetchBody;
  final VoidCallback? onTranslate;

  @override
  ConsumerState<_ReaderBody> createState() => _ReaderBodyState();
}

class _ReaderBodyState extends ConsumerState<_ReaderBody> {
  final _titleKey = GlobalKey();
  final _paraKeys = <GlobalKey>[];
  bool _preferSummary = false;
  bool _followSpeech = true;
  bool _shotBusy = false;
  Timer? _followHold;
  String _shotTitle = '';
  String _shotOriginalTitle = '';
  String _shotUrl = '';
  List<ReaderBlock> _shotParagraphs = const [];
  List<ReaderBlock> _shotOriginal = const [];
  var _shotBilingual = false;

  @override
  void dispose() {
    _followHold?.cancel();
    super.dispose();
  }

  void _pauseSpeechFollow() {
    _followSpeech = false;
    _followHold?.cancel();
    _followHold = Timer(const Duration(milliseconds: 1600), () {
      _followSpeech = true;
    });
  }

  bool _onReaderScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    final dragged = notification is ScrollStartNotification && notification.dragDetails != null ||
        notification is ScrollUpdateNotification && notification.dragDetails != null;
    final wheeled = notification is UserScrollNotification && notification.direction != ScrollDirection.idle;
    if (dragged || wheeled) _pauseSpeechFollow();
    return false;
  }

  @override
  void didUpdateWidget(covariant _ReaderBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rec.item.id != widget.rec.item.id) {
      _preferSummary = false;
    } else if (oldWidget.loadingBody && !widget.loadingBody && widget.rec.bodyStatus.isNotEmpty) {
      _preferSummary = false;
    }
  }

  void _ensureParaKeys(int count) {
    if (_paraKeys.length == count) return;
    _paraKeys
      ..clear()
      ..addAll(List.generate(count, (_) => GlobalKey()));
  }

  void _scrollSpokenIntoView(SpeechHighlight tts, String title, List<ReaderBlock> paragraphs) {
    if (!_followSpeech) return;
    if (tts.articleId != widget.rec.item.id || !tts.active) return;
    BuildContext? target;
    if (tts.speaks(title)) {
      target = _titleKey.currentContext;
    } else {
      for (var i = 0; i < paragraphs.length && i < _paraKeys.length; i++) {
        if (tts.speaks(paragraphs[i].plain)) {
          target = _paraKeys[i].currentContext;
          break;
        }
      }
    }
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      alignment: 0.18,
      duration: AppMotion.reduce(context) ? Duration.zero : AppMotion.fast,
      curve: AppMotion.out,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final rec = widget.rec;
    final catalog = widget.catalog;
    final palette = widget.palette;
    final settings = widget.settings;
    final loadingBody = widget.loadingBody;
    final translatingBody = widget.translatingBody;
    final translateFailed = widget.translateFailed;
    final translateError = widget.translateError;
    final tts = ref.watch(ttsProvider.select(SpeechHighlight.of));
    final speechFailed = tts.articleId == rec.item.id &&
        (tts.error == TtsError.network || tts.error == TtsError.saveFailed);
    final onToggleSaved = widget.onToggleSaved;
    final onClose = widget.onClose;
    final onFetchBody = widget.onFetchBody;
    final onTranslate = widget.onTranslate;
    final item = rec.item;
    final source = catalog.byId(item.sourceId);
    final extras = item.extraSourceIds
        .map(catalog.byId)
        .whereType<SourceDef>()
        .map((s) => s.displayName(settings.isZh))
        .toList();
    final kicker = [
      source?.displayName(settings.isZh) ?? item.sourceId,
      ...extras,
      relativeTime(context, item.pubDate),
    ].where((e) => e.isNotEmpty).join('  ·  ');
    final hasFullText = hasUsableFullBody(rec.body, rec.bodyStatus);
    final fetched = rec.bodyStatus.isNotEmpty;
    final showingSummary = _preferSummary || !hasFullText;
    final titles = [item.title, rec.titleZh];
    final originalBody = hasFullText && !showingSummary ? dropRepeatedTitle(rec.body.trim(), titles) : '';
    final strippedZh = hasFullText && !showingSummary ? dropRepeatedTitle(rec.bodyZh.trim(), titles) : '';
    final translatedBody = strippedZh.isEmpty || originalBody.isEmpty
        ? strippedZh
        : restoreReaderLinks(strippedZh, originalBody);
    final showBilingual = settings.isZh &&
        translatedBody.isNotEmpty &&
        originalBody.isNotEmpty &&
        translatedBody != originalBody;
    final shown = !showingSummary ? dropRepeatedTitle(rec.displayBody(settings.isZh).trim(), titles) : '';
    final body = showBilingual
        ? translatedBody
        : (shown.isEmpty || originalBody.isEmpty ? shown : restoreReaderLinks(shown, originalBody));
    final summaryText = dropRepeatedTitle(
      rec.bodyStatus == 'excerpt' && rec.body.trim().isNotEmpty
          ? rec.displayBody(settings.isZh).trim()
          : plaintextFromHtml(rec.displaySummary(settings.isZh), url: item.url).trim(),
      titles,
    );
    final fallback = showingSummary
        ? summaryText
        : dropRepeatedTitle(plaintextFromHtml(rec.displaySummary(settings.isZh), url: item.url).trim(), titles);
    final paragraphs = readerBlocks(body.isNotEmpty ? body : fallback);
    final originalParas = showBilingual ? readerBlocks(originalBody) : const <ReaderBlock>[];
    final busy = loadingBody || translatingBody;
    final weak = !busy && isWeakBodyStatus(rec.bodyStatus);
    final spokenHere = tts.active && tts.articleId == rec.item.id;
    final spokenTitle = spokenHere &&
        (tts.speaks(rec.displayTitle(settings.isZh)) ||
            tts.speaks(item.title) ||
            (rec.titleZh.trim().isNotEmpty && tts.speaks(rec.titleZh)));
    _ensureParaKeys(paragraphs.length);
    _shotTitle = rec.displayTitle(settings.isZh);
    _shotOriginalTitle = settings.isZh && rec.titleZh.isNotEmpty && rec.titleZh != item.title ? item.title : '';
    _shotUrl = item.url;
    _shotParagraphs = paragraphs;
    _shotOriginal = originalParas;
    _shotBilingual = showBilingual;
    ref.listen(ttsProvider.select(SpeechHighlight.of), (prev, next) {
      if (next.articleId != rec.item.id) return;
      if (prev?.partFrom == next.partFrom && prev?.partTo == next.partTo && prev?.articleId == next.articleId) {
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scrollSpokenIntoView(next, rec.displayTitle(settings.isZh), paragraphs);
      });
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppTokens.s8, AppTokens.s8, AppTokens.s8, AppTokens.s8),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: palette.bgElevated,
              borderRadius: BorderRadius.circular(AppTokens.radius),
              border: Border.all(color: palette.border),
            ),
            child: Row(
              children: [
                GhostIconButton(
                  tooltip: l10n.actionOpenOriginal,
                  onPressed: () => openOriginal(item.url),
                  icon: LucideIcons.externalLink,
                  color: palette.fgMuted,
                  hoverColor: palette.accent,
                ),
                GhostIconButton(
                  tooltip: rec.saved ? l10n.actionUnsave : l10n.actionSave,
                  onPressed: onToggleSaved,
                  icon: LucideIcons.bookmark,
                  color: palette.fgMuted,
                  hoverColor: palette.accent,
                  active: rec.saved,
                  activeColor: palette.primary,
                ),
                GhostIconButton(
                  tooltip: l10n.actionShare,
                  onPressed: () => shareStory(
                    context,
                    title: rec.displayTitle(settings.isZh),
                    url: item.url,
                  ),
                  icon: LucideIcons.share2,
                  color: palette.fgMuted,
                  hoverColor: palette.accent,
                ),
                const Spacer(),
                if (onClose != null)
                  GhostIconButton(
                    onPressed: onClose,
                    icon: LucideIcons.x,
                    color: palette.fgMuted,
                    hoverColor: palette.accent,
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: SelectionArea(
            child: NotificationListener<ScrollNotification>(
              onNotification: _onReaderScroll,
              child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                AppTokens.s32,
                AppTokens.s24,
                AppTokens.s32,
                spokenHere ? 132 : AppTokens.s48,
              ),
              child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                    Text(kicker, style: AppType.kicker(palette.fgMuted)),
                    const SizedBox(height: AppTokens.s12),
                    spokenTitle
                        ? _SpokenPassage(
                            key: _titleKey,
                            palette: palette,
                            child: Text(
                              rec.displayTitle(settings.isZh),
                              style: AppType.display(palette.fg),
                            ),
                          )
                        : KeyedSubtree(
                            key: _titleKey,
                            child: Text(
                              rec.displayTitle(settings.isZh),
                              style: AppType.display(palette.fg),
                            ),
                          ),
                    if (settings.isZh && rec.titleZh.isNotEmpty && rec.titleZh != item.title) ...[
                      const SizedBox(height: AppTokens.s8),
                      Text(item.title, style: AppType.dek(palette.fgMuted)),
                    ],
                    const SizedBox(height: AppTokens.s20),
                    Container(width: 32, height: 1, color: palette.border),
                    const SizedBox(height: AppTokens.s16),
                    SelectionContainer.disabled(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: AppTokens.s8,
                            runSpacing: AppTokens.s8,
                            children: [
                            OutlinedButton.icon(
                              style: _readerActionStyle(palette),
                              onPressed: busy
                                  ? null
                                  : () {
                                      if (fetched && _preferSummary && rec.body.trim().isNotEmpty) {
                                        setState(() => _preferSummary = false);
                                        return;
                                      }
                                      onFetchBody?.call();
                                    },
                              icon: const Icon(LucideIcons.fileText, size: 16),
                              label: Text(
                                hasFullText && _preferSummary
                                    ? l10n.showFullText
                                    : (fetched ? l10n.refetchFullText : l10n.fetchFullText),
                              ),
                            ),
                            if (!showingSummary)
                              OutlinedButton.icon(
                                style: _readerActionStyle(palette),
                                onPressed: busy ? null : () => setState(() => _preferSummary = true),
                                icon: const Icon(LucideIcons.alignLeft, size: 16),
                                label: Text(l10n.showSummary),
                              ),
                            OutlinedButton.icon(
                              style: _readerActionStyle(palette),
                              onPressed: busy ? null : onTranslate,
                              icon: const Icon(LucideIcons.languages, size: 16),
                              label: Text(translatingBody ? l10n.translatingArticle : l10n.translateArticle),
                            ),
                            _CopyArticleButton(
                              palette: palette,
                              shotBusy: _shotBusy,
                              onCopyShot: _copyArticleShot,
                              hasTranslation: rec.titleZh.trim().isNotEmpty || translatedBody.isNotEmpty,
                              titleZh: rec.titleZh.trim().isNotEmpty ? rec.titleZh.trim() : rec.displayTitle(settings.isZh),
                              titleOriginal: item.title.trim(),
                              bodyZh: translatedBody.isNotEmpty ? readerPlainText(translatedBody) : readerPlainText(body.isNotEmpty ? body : fallback),
                              bodyOriginal: originalBody.isNotEmpty ? originalBody : fallback,
                              originalLabel: l10n.originalBody,
                            ),
                            _ExportArticleButton(
                              palette: palette,
                              title: rec.displayTitle(settings.isZh),
                              originalTitle: item.title.trim(),
                              url: item.url,
                              kicker: kicker,
                              body: originalBody.isNotEmpty ? originalBody : fallback,
                              bodyZh: translatedBody,
                            ),
                            ],
                          ),
                          const SizedBox(height: AppTokens.s8),
                          Wrap(
                            spacing: AppTokens.s8,
                            runSpacing: AppTokens.s8,
                            children: [
                            _ListenArticleButton(
                              palette: palette,
                              articleId: rec.item.id,
                              text: speechTextFor(rec),
                            ),
                            _DownloadSpeechButton(
                              palette: palette,
                              articleId: rec.item.id,
                              text: speechTextFor(rec),
                              title: rec.displayTitle(settings.isZh),
                            ),
                            _TtsVoiceButton(
                              palette: palette,
                              chineseUi: settings.isZh,
                            ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppTokens.s20),
                    if (loadingBody)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppTokens.s16),
                        child: Text(l10n.readingBody, style: AppType.meta(palette.fgMuted)),
                      ),
                    if (translatingBody)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppTokens.s16),
                        child: Text(l10n.translatingArticle, style: AppType.meta(palette.fgMuted)),
                      ),
                    if (!translatingBody && translateFailed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppTokens.s16),
                        child: Text(
                          translateError == null || translateError.isEmpty ? l10n.errorTranslate : translateError,
                          style: AppType.meta(palette.danger),
                        ),
                      ),
                    if (speechFailed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppTokens.s16),
                        child: Text(
                          tts.error == TtsError.saveFailed ? l10n.audioSaveFailed : l10n.listenFailed,
                          style: AppType.meta(palette.danger),
                        ),
                      ),
                    if (weak)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppTokens.s16),
                        child: Text(
                          switch (rec.bodyStatus) {
                            'fail' => l10n.bodyFetchFailed,
                            'excerpt' => l10n.bodyExcerptOnly,
                            _ => l10n.bodyUnavailable,
                          },
                          style: AppType.meta(palette.warning),
                        ),
                      ),
                    if (paragraphs.isEmpty && !loadingBody)
                      Text(l10n.noExcerpt, style: AppType.dek(palette.fgMuted))
                    else
                      ..._spokenBody(
                        palette: palette,
                        paragraphs: paragraphs,
                        originalParas: originalParas,
                        showBilingual: showBilingual,
                        spokenHere: spokenHere,
                        tts: tts,
                        articleUrl: item.url,
                      ),
                    const SizedBox(height: AppTokens.s8),
                    SelectionContainer.disabled(
                      child: TextButton(
                        onPressed: () => openOriginal(item.url),
                        child: Text(l10n.openInBrowser),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _copyArticleShot() async {
    if (_shotBusy || !mounted) return;
    final l10n = AppLocalizations.of(context);
    if (_shotTitle.trim().isEmpty && _shotParagraphs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.articleShotFailed)));
      return;
    }
    setState(() => _shotBusy = true);
    final boundaryKey = GlobalKey();
    final images = _shotImageCount();
    final pending = images;
    var settled = 0;
    final ready = Completer<void>();
    void imageSettled() {
      settled++;
      if (settled >= pending && !ready.isCompleted) ready.complete();
    }

    if (pending == 0 && !ready.isCompleted) ready.complete();
    final entry = OverlayEntry(
      builder: (context) {
        return Positioned(
          left: -2400,
          top: 0,
          width: articleShotWidth,
          child: UnconstrainedBox(
            alignment: Alignment.topLeft,
            constrainedAxis: Axis.horizontal,
            child: RepaintBoundary(
              key: boundaryKey,
              child: SizedBox(
                width: articleShotWidth,
                child: Material(
                  color: widget.palette.bgElevated,
                  child: DefaultTextStyle(
                    style: TextStyle(
                      color: widget.palette.fg,
                      decoration: TextDecoration.none,
                      fontFamily: AppType.uiFont,
                      fontFamilyFallback: AppType.fallback,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(36, 40, 36, 48),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_shotTitle, style: AppType.display(widget.palette.fg)),
                          if (_shotOriginalTitle.isNotEmpty) ...[
                            const SizedBox(height: AppTokens.s8),
                            Text(_shotOriginalTitle, style: AppType.dek(widget.palette.fgMuted)),
                          ],
                          const SizedBox(height: AppTokens.s20),
                          Container(width: 32, height: 1, color: widget.palette.border),
                          const SizedBox(height: AppTokens.s20),
                          ..._shotBlocks(imageSettled),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    Overlay.of(context, rootOverlay: true).insert(entry);
    var copied = false;
    try {
      await WidgetsBinding.instance.endOfFrame;
      await ready.future.timeout(const Duration(seconds: 12), onTimeout: () {});
      await WidgetsBinding.instance.endOfFrame;
      final boundary = boundaryKey.currentContext?.findRenderObject();
      if (boundary is! RenderRepaintBoundary) return;
      final png = await captureBoundaryPng(boundary);
      if (png == null) return;
      final fitted = limitShotPng(png);
      if (Platform.isWindows) {
        copied = copyImageToClipboard(fitted);
      } else if (mounted) {
        final box = context.findRenderObject() as RenderBox?;
        final origin = box == null ? Rect.zero : box.localToGlobal(Offset.zero) & box.size;
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile.fromData(fitted, mimeType: 'image/png', name: 'article.png')],
            sharePositionOrigin: origin,
          ),
        );
        copied = true;
      }
    } catch (_) {
      copied = false;
    } finally {
      entry.remove();
      if (mounted) setState(() => _shotBusy = false);
    }
    if (!mounted || (!Platform.isWindows && copied)) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(copied ? l10n.articleShotCopied : l10n.articleShotFailed)),
    );
  }

  int _shotImageCount() {
    final count = _shotBilingual ? math.max(_shotParagraphs.length, _shotOriginal.length) : _shotParagraphs.length;
    var images = 0;
    for (var i = 0; i < count; i++) {
      if (i < _shotParagraphs.length && _blockImage(_shotParagraphs[i]) != null) images++;
      final showOriginal = _shotBilingual &&
          i < _shotOriginal.length &&
          (i >= _shotParagraphs.length || _shotOriginal[i].plain != _shotParagraphs[i].plain);
      if (showOriginal && _blockImage(_shotOriginal[i]) != null) images++;
    }
    return images;
  }

  String? _blockImage(ReaderBlock block) {
    if (block.kind == ReaderBlockKind.video) return block.imageUrl;
    return block.imageUrl ?? (block.kind == ReaderBlockKind.image ? readerImageUrl(block.plain) : null);
  }

  List<Widget> _shotBlocks(VoidCallback onImageSettled) {
    final palette = widget.palette;
    final count = _shotBilingual
        ? math.max(_shotParagraphs.length, _shotOriginal.length)
        : _shotParagraphs.length;
    final out = <Widget>[];
    for (var i = 0; i < count; i++) {
      if (i < _shotParagraphs.length) {
        out.add(_paragraph(
          _shotParagraphs[i],
          AppType.readerBody(palette.fg),
          palette,
          _shotUrl,
          onImageSettled: onImageSettled,
        ));
      }
      if (_shotBilingual &&
          i < _shotOriginal.length &&
          (i >= _shotParagraphs.length || _shotOriginal[i].plain != _shotParagraphs[i].plain)) {
        if (i < _shotParagraphs.length) out.add(const SizedBox(height: AppTokens.s8));
        out.add(_paragraph(
          _shotOriginal[i],
          i < _shotParagraphs.length ? AppType.dek(palette.fgMuted) : AppType.readerBody(palette.fg),
          palette,
          _shotUrl,
          onImageSettled: onImageSettled,
        ));
      }
      out.add(const SizedBox(height: AppTokens.s20));
    }
    return out;
  }

  Widget _paragraph(
    ReaderBlock block,
    TextStyle style,
    AppPalette palette,
    String articleUrl, {
    VoidCallback? onImageSettled,
  }) {
    if (block.kind == ReaderBlockKind.video && (block.videoUrl ?? '').isNotEmpty) {
      final poster = block.imageUrl;
      if (onImageSettled != null) {
        if (poster == null || poster.isEmpty) {
          onImageSettled();
          return const SizedBox.shrink();
        }
        return _readerImage(poster, palette, articleUrl, onSettled: onImageSettled);
      }
      return ReaderVideo(
        videoUrl: block.videoUrl!,
        posterUrl: poster,
        palette: palette,
        articleUrl: articleUrl,
      );
    }
    final url = block.imageUrl ?? (block.kind == ReaderBlockKind.image ? readerImageUrl(block.plain) : null);
    if (url != null) return _readerImage(url, palette, articleUrl, onSettled: onImageSettled);
    if (block.kind == ReaderBlockKind.table && block.rows != null) {
      return ReaderTable(rows: block.rows!, style: style, palette: palette);
    }
    final base = block.kind == ReaderBlockKind.heading
        ? style.copyWith(
            fontSize: (style.fontSize ?? AppTokens.readerBody) + (4 - block.headingLevel).clamp(0, 3) * 1.5.toDouble(),
            fontWeight: FontWeight.w600,
            height: 1.4,
          )
        : style;
    final rich = _ReaderText(block: block, style: base, palette: palette);
    if (block.kind == ReaderBlockKind.code) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: palette.bgMuted,
          borderRadius: BorderRadius.circular(AppTokens.radius),
        ),
        child: Padding(padding: const EdgeInsets.all(AppTokens.s12), child: rich),
      );
    }
    if (block.kind == ReaderBlockKind.quote) {
      return DecoratedBox(
        decoration: BoxDecoration(border: Border(left: BorderSide(color: palette.border, width: 2))),
        child: Padding(padding: const EdgeInsets.only(left: AppTokens.s12), child: rich),
      );
    }
    if (block.kind == ReaderBlockKind.bullet) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 11, right: 8),
            child: Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(color: palette.fgMuted, shape: BoxShape.circle),
            ),
          ),
          Expanded(child: rich),
        ],
      );
    }
    return rich;
  }

  Widget _readerImage(String url, AppPalette palette, String articleUrl, {VoidCallback? onSettled}) {
    return _FetchedImage(url: url, palette: palette, articleUrl: articleUrl, onSettled: onSettled);
  }

  List<Widget> _spokenBody({
    required AppPalette palette,
    required List<ReaderBlock> paragraphs,
    required List<ReaderBlock> originalParas,
    required bool showBilingual,
    required bool spokenHere,
    required SpeechHighlight tts,
    required String articleUrl,
  }) {
    final count = showBilingual
        ? (paragraphs.length > originalParas.length ? paragraphs.length : originalParas.length)
        : paragraphs.length;
    final spoken = [
      for (var i = 0; i < count; i++) spokenHere && i < paragraphs.length && tts.speaks(paragraphs[i].plain),
    ];

    Widget unit(int i) {
      return KeyedSubtree(
        key: i < paragraphs.length && i < _paraKeys.length ? _paraKeys[i] : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (i < paragraphs.length)
              _paragraph(paragraphs[i], AppType.readerBody(palette.fg), palette, articleUrl),
            if (showBilingual &&
                i < originalParas.length &&
                (i >= paragraphs.length || originalParas[i].plain != paragraphs[i].plain)) ...[
              if (i < paragraphs.length) const SizedBox(height: AppTokens.s8),
              _paragraph(
                originalParas[i],
                i < paragraphs.length ? AppType.dek(palette.fgMuted) : AppType.readerBody(palette.fg),
                palette,
                articleUrl,
              ),
            ],
          ],
        ),
      );
    }

    final out = <Widget>[];
    var i = 0;
    while (i < count) {
      if (!spoken[i]) {
        out.add(unit(i));
        out.add(const SizedBox(height: AppTokens.s20));
        i++;
        continue;
      }
      final start = i;
      i++;
      while (i < count && spoken[i]) {
        i++;
      }
      out.add(
        _SpokenPassage(
          palette: palette,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var j = start; j < i; j++) ...[
                if (j > start) const SizedBox(height: AppTokens.s20),
                unit(j),
              ],
            ],
          ),
        ),
      );
      out.add(const SizedBox(height: AppTokens.s20));
    }
    return out;
  }
}

class ReaderTable extends StatelessWidget {
  const ReaderTable({super.key, required this.rows, required this.style, required this.palette});

  final List<List<String>> rows;
  final TextStyle style;
  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    final cols = rows.fold<int>(0, (n, row) => row.length > n ? row.length : n);
    if (cols == 0) return const SizedBox.shrink();
    final header = style.copyWith(fontWeight: FontWeight.w600);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppTokens.s8),
      child: Table(
        border: TableBorder.all(color: palette.border, width: 1),
        columnWidths: {for (var c = 0; c < cols; c++) c: FlexColumnWidth(_columnWeight(rows, c))},
        children: [
          for (var r = 0; r < rows.length; r++)
            TableRow(
              decoration: r == 0 ? BoxDecoration(color: palette.bgMuted) : null,
              children: [
                for (var c = 0; c < cols; c++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    child: Text(c < rows[r].length ? rows[r][c] : '', style: r == 0 ? header : style),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

double _columnWeight(List<List<String>> rows, int column) {
  var longest = 1;
  for (final row in rows) {
    if (column >= row.length) continue;
    final len = row[column].trim().length;
    if (len > longest) longest = len;
  }
  return 1 + longest.clamp(8, 72) / 16;
}

class _FetchedImage extends StatefulWidget {
  const _FetchedImage({
    required this.url,
    required this.palette,
    required this.articleUrl,
    this.onSettled,
  });

  final String url;
  final AppPalette palette;
  final String articleUrl;
  final VoidCallback? onSettled;

  @override
  State<_FetchedImage> createState() => _FetchedImageState();
}

class _FetchedImageState extends State<_FetchedImage> {
  late final Future<Uint8List?> _bytes = _load();
  var _reported = false;

  void _reportSettled() {
    if (_reported) return;
    _reported = true;
    widget.onSettled?.call();
  }

  void _reportAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reportSettled();
    });
  }

  Future<Uint8List?> _load() async {
    final client = FetchClient(timeout: const Duration(seconds: 20));
    try {
      try {
        return Uint8List.fromList(await client.getBytes(widget.url, headers: {
          'Referer': widget.articleUrl,
          'Accept': 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
        }));
      } catch (_) {
        return Uint8List.fromList(await client.getBytes(widget.url));
      }
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = widget.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppTokens.s8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        child: FutureBuilder<Uint8List?>(
          future: _bytes,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return SizedBox(
                height: 120,
                child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: palette.fgMuted)),
              );
            }
            final bytes = snapshot.data;
            if (bytes == null || bytes.isEmpty) {
              _reportAfterFrame();
              return Material(
                color: palette.bgMuted,
                child: InkWell(
                  onTap: () => openOriginal(widget.articleUrl),
                  child: SizedBox(
                    height: 96,
                    child: Center(child: Text(l10n.imageLoadFailed, style: AppType.meta(palette.fgMuted))),
                  ),
                ),
              );
            }
            return SelectionContainer.disabled(
              child: GestureDetector(
                onSecondaryTapDown: (details) => _copyImageMenu(context, details.globalPosition, bytes),
                child: Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                  frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                    if (frame != null || wasSynchronouslyLoaded) _reportAfterFrame();
                    return child;
                  },
                  errorBuilder: (context, error, stack) {
                    _reportAfterFrame();
                    return Material(
                      color: palette.bgMuted,
                      child: InkWell(
                        onTap: () => openOriginal(widget.articleUrl),
                        child: SizedBox(
                          height: 96,
                          child: Center(child: Text(l10n.imageLoadFailed, style: AppType.meta(palette.fgMuted))),
                        ),
                      ),
                    );
                  },
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

Future<void> _copyImageMenu(BuildContext context, Offset position, Uint8List bytes) async {
  final l10n = AppLocalizations.of(context);
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
  if (overlay == null) return;
  final selected = await showMenu<String>(
    context: context,
    position: RelativeRect.fromRect(Rect.fromLTWH(position.dx, position.dy, 0, 0), Offset.zero & overlay.size),
    items: [PopupMenuItem(value: 'copy', child: Text(l10n.copyImage))],
  );
  if (selected != 'copy' || !context.mounted) return;
  final copied = copyImageToClipboard(bytes);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(copied ? l10n.imageCopied : l10n.imageCopyFailed)),
  );
}

class _SpokenPassage extends StatelessWidget {
  const _SpokenPassage({
    super.key,
    required this.palette,
    required this.child,
  });

  final AppPalette palette;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final wash = Color.lerp(palette.bgElevated, palette.primary, 0.06)!;
    return AnimatedContainer(
      duration: AppMotion.reduce(context) ? Duration.zero : AppMotion.fast,
      curve: AppMotion.out,
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: wash,
        borderRadius: BorderRadius.circular(AppTokens.radius),
      ),
      child: child,
    );
  }
}

class _CopyArticleButton extends StatelessWidget {
  const _CopyArticleButton({
    required this.palette,
    required this.shotBusy,
    required this.onCopyShot,
    required this.hasTranslation,
    required this.titleZh,
    required this.titleOriginal,
    required this.bodyZh,
    required this.bodyOriginal,
    required this.originalLabel,
  });

  final AppPalette palette;
  final bool shotBusy;
  final Future<void> Function() onCopyShot;
  final bool hasTranslation;
  final String titleZh;
  final String titleOriginal;
  final String bodyZh;
  final String bodyOriginal;
  final String originalLabel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return MenuAnchor(
      alignmentOffset: const Offset(0, 4),
      style: _readerMenuStyle(palette),
      builder: (context, controller, child) {
        return OutlinedButton.icon(
          style: _readerActionStyle(palette),
          onPressed: () => controller.isOpen ? controller.close() : controller.open(),
          icon: const Icon(LucideIcons.copy, size: 16),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.copyArticle),
              const SizedBox(width: 4),
              const Icon(LucideIcons.chevronDown, size: 14),
            ],
          ),
        );
      },
      menuChildren: [
        MenuItemButton(
          style: _menuItemStyle(palette),
          onPressed: hasTranslation
              ? () => copyArticle(
                    context,
                    title: titleZh,
                    body: bodyZh,
                    confirmation: l10n.translationCopied,
                  )
              : null,
          child: Text(l10n.copyTranslation, style: TextStyle(color: hasTranslation ? palette.menuFg : palette.fgMuted)),
        ),
        MenuItemButton(
          style: _menuItemStyle(palette),
          onPressed: () => copyArticle(
            context,
            title: titleOriginal,
            body: bodyOriginal,
            confirmation: l10n.originalCopied,
          ),
          child: Text(l10n.copyOriginalText, style: TextStyle(color: palette.menuFg)),
        ),
        MenuItemButton(
          style: _menuItemStyle(palette),
          onPressed: hasTranslation
              ? () => copyArticle(
                    context,
                    title: titleZh,
                    body: [
                      bodyZh,
                      '',
                      originalLabel,
                      titleOriginal,
                      '',
                      bodyOriginal,
                    ].join('\n'),
                    confirmation: l10n.bilingualCopied,
                  )
              : null,
          child: Text(l10n.copyBilingual, style: TextStyle(color: hasTranslation ? palette.menuFg : palette.fgMuted)),
        ),
        MenuItemButton(
          style: _menuItemStyle(palette),
          onPressed: shotBusy ? null : () => onCopyShot(),
          child: Text(l10n.copyArticleShot, style: TextStyle(color: shotBusy ? palette.fgMuted : palette.menuFg)),
        ),
      ],
    );
  }
}

class _ExportArticleButton extends StatefulWidget {
  const _ExportArticleButton({
    required this.palette,
    required this.title,
    required this.originalTitle,
    required this.url,
    required this.kicker,
    required this.body,
    required this.bodyZh,
  });

  final AppPalette palette;
  final String title;
  final String originalTitle;
  final String url;
  final String kicker;
  final String body;
  final String bodyZh;

  @override
  State<_ExportArticleButton> createState() => _ExportArticleButtonState();
}

class _ExportArticleButtonState extends State<_ExportArticleButton> {
  var _busy = false;

  Future<void> _export(ArticleExportFormat format) async {
    final l10n = AppLocalizations.of(context);
    if (widget.body.trim().isEmpty && widget.bodyZh.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.exportEmpty)));
      return;
    }
    setState(() => _busy = true);
    try {
      final path = await saveArticleExport(
        ArticleExport(
          title: widget.title,
          originalTitle: widget.originalTitle,
          url: widget.url,
          kicker: widget.kicker,
          body: widget.body,
          bodyZh: widget.bodyZh,
        ),
        format,
      );
      if (!mounted || path == null) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.exportSaved)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.exportFailed)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = widget.palette;
    return MenuAnchor(
      alignmentOffset: const Offset(0, 4),
      style: _readerMenuStyle(palette),
      builder: (context, controller, child) {
        return OutlinedButton.icon(
          style: _readerActionStyle(palette),
          onPressed: _busy ? null : () => controller.isOpen ? controller.close() : controller.open(),
          icon: const Icon(LucideIcons.download, size: 16),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_busy ? l10n.exportingArticle : l10n.exportArticle),
              const SizedBox(width: 4),
              const Icon(LucideIcons.chevronDown, size: 14),
            ],
          ),
        );
      },
      menuChildren: [
        for (final item in [
          (ArticleExportFormat.markdown, l10n.exportMarkdown),
          (ArticleExportFormat.html, l10n.exportHtml),
          (ArticleExportFormat.docx, l10n.exportDocx),
          (ArticleExportFormat.pdf, l10n.exportPdf),
        ])
          MenuItemButton(
            style: _menuItemStyle(palette),
            onPressed: _busy ? null : () => _export(item.$1),
            child: Text(item.$2, style: TextStyle(color: palette.menuFg)),
          ),
      ],
    );
  }
}

class _ListenArticleButton extends ConsumerWidget {
  const _ListenArticleButton({
    required this.palette,
    required this.articleId,
    required this.text,
  });

  final AppPalette palette;
  final String articleId;
  final String text;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final tts = ref.watch(ttsProvider);
    final selected = voiceById(settings.ttsVoice);
    final mine = tts.articleId == articleId;
    ref.listen(ttsProvider, (prev, next) {
      if (next.articleId != articleId || next.error == prev?.error) return;
      final message = switch (next.error) {
        TtsError.empty => l10n.nothingToListen,
        TtsError.network => l10n.listenFailed,
        _ => null,
      };
      if (message == null) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 2)));
    });
    final loading = mine && tts.status == TtsStatus.loading;
    final playing = mine && (tts.status == TtsStatus.playing || tts.status == TtsStatus.paused);
    return OutlinedButton.icon(
      style: _readerActionStyle(palette),
      onPressed: loading
          ? null
          : () => ref.read(ttsProvider.notifier).toggle(
                articleId: articleId,
                text: text,
                voice: selected.id,
              ),
      icon: Icon(
        playing ? LucideIcons.square : LucideIcons.volume2,
        size: 16,
      ),
      label: Text(loading ? l10n.preparingSpeech : (playing ? l10n.stopListening : l10n.listenArticle)),
    );
  }
}

class _DownloadSpeechButton extends ConsumerWidget {
  const _DownloadSpeechButton({
    required this.palette,
    required this.articleId,
    required this.text,
    required this.title,
  });

  final AppPalette palette;
  final String articleId;
  final String text;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final tts = ref.watch(ttsProvider);
    final selected = voiceById(settings.ttsVoice);
    final mine = tts.articleId == articleId && tts.downloading;
    ref.listen(ttsProvider, (prev, next) {
      if (next.articleId != articleId || next.error == prev?.error) return;
      final message = switch (next.error) {
        TtsError.empty => l10n.nothingToListen,
        TtsError.saved => l10n.audioSaved,
        TtsError.saveFailed => l10n.audioSaveFailed,
        _ => null,
      };
      if (message == null) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 2)));
    });
    return Tooltip(
      message: mine && tts.downloadTotal > 0
          ? l10n.downloadingSpeech(tts.downloadDone, tts.downloadTotal)
          : l10n.downloadSpeech,
      child: OutlinedButton(
        style: _readerActionStyle(palette).copyWith(
          padding: const WidgetStatePropertyAll(EdgeInsets.all(8)),
          minimumSize: const WidgetStatePropertyAll(Size(32, 32)),
        ),
        onPressed: tts.downloading
            ? null
            : () => ref.read(ttsProvider.notifier).download(
                  articleId: articleId,
                  text: text,
                  voice: selected.id,
                  title: title,
                ),
        child: const Icon(LucideIcons.download, size: 16),
      ),
    );
  }
}

class _TtsVoiceButton extends ConsumerWidget {
  const _TtsVoiceButton({
    required this.palette,
    required this.chineseUi,
  });

  final AppPalette palette;
  final bool chineseUi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final selected = voiceById(settings.ttsVoice);
    final menuStyle = _readerMenuStyle(palette);
    return MenuAnchor(
      alignmentOffset: const Offset(0, 4),
      style: menuStyle,
      builder: (context, controller, child) {
        return OutlinedButton.icon(
          style: _readerActionStyle(palette),
          onPressed: () => controller.isOpen ? controller.close() : controller.open(),
          icon: const Icon(LucideIcons.userRound, size: 16),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(selected.label(chineseUi)),
              const SizedBox(width: 4),
              const Icon(LucideIcons.chevronDown, size: 14),
            ],
          ),
        );
      },
      menuChildren: [
        _voiceSubmenu(
          palette: palette,
          style: menuStyle,
          label: l10n.ttsVoicesZh,
          voices: voicesForLocale('zh-CN'),
          selectedId: selected.id,
          chineseUi: chineseUi,
          onPick: (id) => ref.read(settingsProvider.notifier).mutate((current) => current.copyWith(ttsVoice: id)),
        ),
        _voiceSubmenu(
          palette: palette,
          style: menuStyle,
          label: l10n.ttsVoicesEn,
          voices: voicesForLocale('en-US'),
          selectedId: selected.id,
          chineseUi: chineseUi,
          onPick: (id) => ref.read(settingsProvider.notifier).mutate((current) => current.copyWith(ttsVoice: id)),
        ),
      ],
    );
  }
}

SubmenuButton _voiceSubmenu({
  required AppPalette palette,
  required MenuStyle style,
  required String label,
  required List<TtsVoice> voices,
  required String selectedId,
  required bool chineseUi,
  required ValueChanged<String> onPick,
}) {
  return SubmenuButton(
    style: MenuItemButton.styleFrom(foregroundColor: palette.menuFg),
    menuStyle: style,
    submenuIcon: WidgetStatePropertyAll(Icon(LucideIcons.chevronRight, size: 14, color: palette.fgMuted)),
    menuChildren: [
      for (final voice in voices)
        MenuItemButton(
          style: _menuItemStyle(palette),
          onPressed: () => onPick(voice.id),
          child: Text(
            voice.label(chineseUi),
            style: TextStyle(
              color: palette.menuFg,
              fontWeight: voice.id == selectedId ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
    ],
    child: Text(label),
  );
}

MenuStyle _readerMenuStyle(AppPalette palette) {
  return MenuStyle(
    backgroundColor: WidgetStatePropertyAll(palette.menuBg),
    surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
    shadowColor: const WidgetStatePropertyAll(Colors.transparent),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 6)),
    side: WidgetStatePropertyAll(BorderSide(color: palette.border)),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTokens.radius)),
    ),
  );
}

ButtonStyle _menuItemStyle(AppPalette palette) {
  return ButtonStyle(
    overlayColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.hovered) || states.contains(WidgetState.focused)) {
        return palette.menuHover;
      }
      return Colors.transparent;
    }),
  );
}

ButtonStyle _readerActionStyle(AppPalette palette) {
  return ButtonStyle(
    foregroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) return palette.fgMuted.withValues(alpha: 0.5);
      if (states.contains(WidgetState.hovered) || states.contains(WidgetState.focused)) {
        return palette.fg;
      }
      return palette.fgMuted;
    }),
    overlayColor: const WidgetStatePropertyAll(Colors.transparent),
    side: WidgetStateProperty.resolveWith((states) {
      final hover = states.contains(WidgetState.hovered) || states.contains(WidgetState.focused);
      return BorderSide(color: hover ? palette.fgMuted : palette.border);
    }),
    visualDensity: VisualDensity.compact,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
    minimumSize: const WidgetStatePropertyAll(Size(0, 32)),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTokens.radius)),
    ),
  );
}

class _ReaderText extends StatefulWidget {
  const _ReaderText({required this.block, required this.style, required this.palette});

  final ReaderBlock block;
  final TextStyle style;
  final AppPalette palette;

  @override
  State<_ReaderText> createState() => _ReaderTextState();
}

class _ReaderTextState extends State<_ReaderText> {
  final _recognizers = <TapGestureRecognizer>[];

  @override
  void dispose() {
    _releaseRecognizers();
    super.dispose();
  }

  void _releaseRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  TapGestureRecognizer _link(String href) {
    final recognizer = TapGestureRecognizer()..onTap = () => openOriginal(href);
    _recognizers.add(recognizer);
    return recognizer;
  }

  @override
  Widget build(BuildContext context) {
    _releaseRecognizers();
    final base = widget.style;
    final palette = widget.palette;
    return Text.rich(
      TextSpan(
        children: [
          for (final span in widget.block.spans)
            if (span.text.isNotEmpty)
              TextSpan(
                text: span.text,
                recognizer: span.href == null ? null : _link(span.href!),
                mouseCursor: span.href == null ? null : SystemMouseCursors.click,
                style: base.copyWith(
                  color: span.href == null ? null : palette.primary,
                  decoration: span.href == null ? null : TextDecoration.underline,
                  fontWeight: span.bold ? FontWeight.w700 : base.fontWeight,
                  fontStyle: span.italic ? FontStyle.italic : FontStyle.normal,
                  backgroundColor: span.code && widget.block.kind != ReaderBlockKind.code ? palette.bgMuted : null,
                ),
              ),
        ],
      ),
      style: base,
    );
  }
}
