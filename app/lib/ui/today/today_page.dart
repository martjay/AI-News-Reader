import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:news_core/news_core.dart';

import '../../core/article_record.dart';
import '../../core/feed_filter.dart';
import '../../core/news_controller.dart';
import '../../core/settings.dart';
import '../../l10n/app_localizations.dart';
import '../shell/adaptive_shell.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../widgets/article_tile.dart';
import '../widgets/brief_story_card.dart';
import '../widgets/empty_state.dart';
import '../widgets/feed_skeleton.dart';
import '../widgets/feed_filter_bar.dart';
import '../widgets/section_header.dart';

enum _RowKind { header, brief, article }

class _FeedRow {
  const _FeedRow.header({
    required this.label,
    this.unread = 0,
    this.failed = false,
    this.tightTop = false,
    this.markAll = false,
  })  : kind = _RowKind.header,
        story = null,
        record = null,
        hideSource = false;

  const _FeedRow.brief(this.story, this.record)
      : kind = _RowKind.brief,
        label = '',
        unread = 0,
        failed = false,
        tightTop = false,
        markAll = false,
        hideSource = false;

  const _FeedRow.article(this.record, {required this.hideSource})
      : kind = _RowKind.article,
        story = null,
        label = '',
        unread = 0,
        failed = false,
        tightTop = false,
        markAll = false;

  final _RowKind kind;
  final String label;
  final int unread;
  final bool failed;
  final bool tightTop;
  final bool markAll;
  final BriefStory? story;
  final ArticleRecord? record;
  final bool hideSource;

  Iterable<String> get locateIds {
    if (story != null) return story!.memberIds;
    if (record != null) return [record!.item.id];
    return const [];
  }
}

class TodayPage extends ConsumerStatefulWidget {
  const TodayPage({super.key, required this.palette});

  final AppPalette palette;

  @override
  ConsumerState<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends ConsumerState<TodayPage> {
  final _rowKeys = <String, GlobalKey>{};
  final _scroll = ScrollController();
  List<_FeedRow> _rows = const [];
  List<String> _visibleIds = const [];
  var _unreadTotal = 0;
  var _visibleEmpty = true;
  var _sourceEmpty = true;
  int? _layoutToken;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onNearEnd);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToSelected());
  }

  @override
  void dispose() {
    _scroll.removeListener(_onNearEnd);
    _scroll.dispose();
    super.dispose();
  }

  void _onNearEnd() {
    if (!mounted || !_scroll.hasClients) return;
    final position = _scroll.position;
    if (!position.hasContentDimensions || position.maxScrollExtent <= 48) return;
    if (position.extentAfter > 280) return;
    ref.read(newsProvider.notifier).loadOlder();
  }

  GlobalKey _keyForRow(_FeedRow row) {
    final ids = row.locateIds.toList();
    final lead = ids.isEmpty ? '' : ids.first;
    final key = _rowKeys.putIfAbsent(lead, GlobalKey.new);
    for (final id in ids) {
      _rowKeys[id] = key;
    }
    return key;
  }

  Future<void> _scrollToSelected() async {
    final id = ref.read(newsProvider).selectedId;
    if (id == null) return;
    final index = _rows.indexWhere((r) => r.locateIds.contains(id));
    if (index < 0) return;
    for (var attempt = 0; attempt < 8; attempt++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final ctx = _rowKeys[id]?.currentContext;
      if (ctx != null && ctx.mounted) {
        await Scrollable.ensureVisible(
          ctx,
          alignment: 0.12,
          duration: AppMotion.reduce(context) ? Duration.zero : AppMotion.fast,
          curve: AppMotion.out,
        );
        return;
      }
      if (!_scroll.hasClients) return;
      final max = _scroll.position.maxScrollExtent;
      if (max <= 0) continue;
      final estimate = ((index + 0.5) / _rows.length) * max;
      _scroll.jumpTo(estimate.clamp(0.0, max));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(newsProvider.select((s) => s.selectedId), (prev, next) {
      if (next != null && next != prev) _scrollToSelected();
    });
    final palette = widget.palette;
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final ready = ref.watch(newsProvider.select((s) => s.ready));
    final catalog = ref.watch(newsProvider.select((s) => s.catalog));
    final records = ref.watch(newsProvider.select((s) => s.records));
    final statuses = ref.watch(newsProvider.select((s) => s.statuses));
    final loadingOlder = ref.watch(newsProvider.select((s) => s.loadingOlder));
    final olderEndKey = ref.watch(newsProvider.select((s) => s.olderEndKey));
    if (!ready) {
      return FeedSkeleton(palette: palette);
    }
    if (catalog == null) {
      return RefreshIndicator(
        color: palette.primary,
        onRefresh: () => ref.read(newsProvider.notifier).retryStart(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
              height: 280,
              child: EmptyState(
                palette: palette,
                message: l10n.errorNetwork,
                icon: LucideIcons.newspaper,
                action: OutlinedButton(
                  onPressed: () => ref.read(newsProvider.notifier).retryStart(),
                  child: Text(l10n.actionRefresh),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final enabled = ref.read(newsProvider.notifier).enabledSourceIds;
    final order = orderedSourceIds(settings.sourceOrder, catalog);
    final sources = [
      for (final id in order)
        if (catalog.byId(id) != null && enabled.contains(id)) catalog.byId(id)!,
    ];
    final filter = resolveFeedSource(settings.feedFilter, sources.map((s) => s.id));
    final olderKey = filter == 'all' ? '*' : filter;
    final olderEnded = olderEndKey == olderKey;
    final map = {for (final s in catalog.sources) s.id: s};
    final newSinceMs = settings.newSinceMs == 0
        ? DateTime.now().millisecondsSinceEpoch - const Duration(hours: 24).inMilliseconds
        : settings.newSinceMs;
    final layoutToken = Object.hash(
      identityHashCode(records),
      identityHashCode(statuses),
      identityHashCode(catalog),
      filter,
      settings.isZh,
      newSinceMs ~/ 60000,
      order.join('\u0001'),
      enabled.join('\u0001'),
    );
    if (layoutToken != _layoutToken) {
      _layoutToken = layoutToken;
    final visible = [
      for (final r in records)
        if (enabled.contains(r.item.sourceId) && (filter == 'all' || r.item.sourceId == filter)) r,
    ];
    final unreadIds = {
      for (final r in visible)
        if (!r.read) r.item.id,
    };
    final byId = {for (final r in visible) r.item.id: r};
    _unreadTotal = unreadIds.length;
    _visibleEmpty = visible.isEmpty;
    _sourceEmpty = !records.any((r) => enabled.contains(r.item.sourceId));
    _visibleIds = [for (final r in visible) r.item.id];

    final feedItems = [
      for (final r in visible)
        if (!(map[r.item.sourceId]?.board ?? false)) r.item,
    ];
    final boardItems = [
      for (final r in visible)
        if (map[r.item.sourceId]?.board ?? false) r.item,
    ];
    final brief = filter == 'all' ? buildBrief(items: feedItems, unreadIds: unreadIds) : const <BriefStory>[];
    final briefIds = {for (final story in brief) ...story.memberIds};
    final boardSections = buildBySource(
      items: boardItems,
      catalog: map,
      sourceOrder: sources.map((s) => s.id).toList(),
    );
    final feedSections = buildBySource(
      items: [
        for (final item in feedItems)
          if (filter != 'all' || !briefIds.contains(item.id)) item,
      ],
      catalog: map,
      sourceOrder: sources.map((s) => s.id).toList(),
    );

    final rows = <_FeedRow>[];
    if (brief.isNotEmpty) {
      rows.add(
        _FeedRow.header(
          label: l10n.briefTitle,
          unread: brief.where((s) => unreadIds.contains(s.lead.id)).length,
          tightTop: true,
          markAll: _unreadTotal > 0,
        ),
      );
      for (final story in brief) {
        final rec = byId[story.lead.id];
        if (rec != null) rows.add(_FeedRow.brief(story, rec));
      }
    }

    void addSections(List<TimelineSection> sections, {required bool hideSource, required bool tightTop, String? wrapLabel}) {
      if (sections.isEmpty) return;
      if (wrapLabel != null) {
        rows.add(_FeedRow.header(label: wrapLabel, tightTop: tightTop));
      }
      for (final section in sections) {
        rows.add(
          _FeedRow.header(
            label: section.title(settings.isZh),
            unread: section.items.where((item) => unreadIds.contains(item.id)).length,
            failed: statuses[section.id]?.status == 'error',
          ),
        );
        for (final item in section.items) {
          final rec = byId[item.id];
          if (rec != null) rows.add(_FeedRow.article(rec, hideSource: hideSource));
        }
      }
    }

    if (filter != 'all') {
      addSections(
        buildBySource(
          items: visible.map((r) => r.item).toList(),
          catalog: map,
          sourceOrder: sources.map((s) => s.id).toList(),
        ),
        hideSource: true,
        tightTop: brief.isEmpty,
      );
    } else {
      addSections(boardSections, hideSource: false, tightTop: brief.isEmpty, wrapLabel: l10n.boardsTitle);
      addSections(
        feedSections,
        hideSource: true,
        tightTop: brief.isEmpty && boardSections.isEmpty,
        wrapLabel: l10n.bySource,
      );
    }

    _rows = rows;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FeedFilterBar(
          palette: palette,
          selectedId: filter,
          sources: sources,
          chinese: settings.isZh,
          caption: _unreadTotal > 0 ? l10n.unreadCount(_unreadTotal) : (_visibleEmpty ? null : l10n.feedCount(_visibleIds.length)),
          onSelected: (next) {
            ref.read(settingsProvider.notifier).mutate((current) => current.copyWith(feedFilter: next));
            ref.read(newsProvider.notifier).translatePending();
          },
        ),
        Expanded(
          child: RefreshIndicator(
            color: palette.primary,
            onRefresh: () => ref.read(newsProvider.notifier).refresh(),
            child: _visibleEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      SizedBox(
                        height: 280,
                        child: EmptyState(
                          palette: palette,
                          message: _sourceEmpty
                              ? l10n.emptyToday
                              : l10n.emptyFilter,
                          icon: LucideIcons.newspaper,
                          action: filter == 'all'
                              ? null
                              : OutlinedButton(
                                  onPressed: () {
                                    ref.read(settingsProvider.notifier).mutate(
                                          (current) => current.copyWith(feedFilter: 'all'),
                                        );
                                    ref.read(newsProvider.notifier).translatePending();
                                  },
                                  child: Text(l10n.feedAll),
                                ),
                        ),
                      ),
                    ],
                  )
                : ListView.builder(
                    controller: _scroll,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.only(bottom: AppTokens.s32),
                    itemCount: _rows.length + 1,
                    itemBuilder: (context, i) {
                      if (i == _rows.length) {
                        return _OlderTail(
                          palette: palette,
                          loading: loadingOlder,
                          ended: olderEnded,
                          onLoad: () => ref.read(newsProvider.notifier).loadOlder(),
                        );
                      }
                      final row = _rows[i];
                      final child = _TodayRow(
                        row: row,
                        catalog: catalog,
                        palette: palette,
                        chinese: settings.isZh,
                        newSinceMs: newSinceMs,
                        index: i,
                        onMarkAll: row.markAll
                            ? () => ref.read(newsProvider.notifier).markVisibleRead(_visibleIds)
                            : null,
                      );
                      if (row.locateIds.isEmpty) return child;
                      return KeyedSubtree(key: _keyForRow(row), child: child);
                    },
                  ),
          ),
        ),
      ],
    );
  }
}

class _TodayRow extends ConsumerWidget {
  const _TodayRow({
    required this.row,
    required this.catalog,
    required this.palette,
    required this.chinese,
    required this.newSinceMs,
    required this.index,
    this.onMarkAll,
  });

  final _FeedRow row;
  final SourceCatalog catalog;
  final AppPalette palette;
  final bool chinese;
  final int newSinceMs;
  final int index;
  final VoidCallback? onMarkAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    if (row.kind == _RowKind.header) {
      return SectionHeader(
        label: row.label,
        palette: palette,
        tightTop: row.tightTop,
        unread: row.unread,
        failed: row.failed,
        actionLabel: row.markAll ? l10n.markAllRead : null,
        onAction: onMarkAll,
      );
    }
    final id = row.record!.item.id;
    final selected = ref.watch(newsProvider.select((s) {
      final sid = s.selectedId;
      if (sid == null) return false;
      if (sid == id) return true;
      return row.story?.memberIds.contains(sid) ?? false;
    }));
    final isNew = (row.record!.item.pubDate?.millisecondsSinceEpoch ?? 0) > newSinceMs;
    final widget = row.kind == _RowKind.brief
        ? BriefStoryCard(
            record: row.record!,
            story: row.story!,
            catalog: catalog,
            palette: palette,
            chinese: chinese,
            selected: selected,
            isNew: isNew,
            onTap: () => OpenArticleScope.of(context)(id),
          )
        : ArticleTile(
            record: row.record!,
            catalog: catalog,
            palette: palette,
            chinese: chinese,
            selected: selected,
            hideSource: row.hideSource,
            isNew: isNew,
            onTap: () => OpenArticleScope.of(context)(id),
          );
    if (index < 14) return StaggerIn(index: index, child: widget);
    return widget;
  }
}

class _OlderTail extends StatelessWidget {
  const _OlderTail({
    required this.palette,
    required this.loading,
    required this.ended,
    required this.onLoad,
  });

  final AppPalette palette;
  final bool loading;
  final bool ended;
  final VoidCallback onLoad;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final label = loading ? l10n.loadingEarlier : (ended ? l10n.noEarlier : l10n.loadEarlier);
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s16),
      child: TextButton(
        onPressed: loading || ended ? null : onLoad,
        child: Text(label, style: TextStyle(color: ended ? palette.fgMuted : palette.primary)),
      ),
    );
  }
}
