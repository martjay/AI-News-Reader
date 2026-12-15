import 'package:news_core/news_core.dart';

const preferredLeadSource = 'aihot';

List<String> pinPreferredSource(List<String> ids) {
  if (!ids.contains(preferredLeadSource)) return ids;
  return [preferredLeadSource, ...ids.where((id) => id != preferredLeadSource)];
}

List<String> orderedSourceIds(List<String> stored, SourceCatalog catalog) {
  if (stored.isEmpty) {
    return pinPreferredSource(catalog.sources.map((s) => s.id).toList());
  }
  final seen = <String>{};
  final ids = <String>[];
  for (final id in stored) {
    if (catalog.byId(id) != null && seen.add(id)) ids.add(id);
  }
  for (final source in catalog.sources) {
    if (seen.add(source.id)) ids.add(source.id);
  }
  return ids;
}

String resolveFeedSource(String raw, Iterable<String> sourceIds) {
  if (raw == 'all' || raw.isEmpty) return 'all';
  for (final id in sourceIds) {
    if (id == raw) return raw;
  }
  return 'all';
}

Set<String> resolveEnabledSourceIds({
  required Iterable<String> enabledSources,
  required Iterable<String> seenSourceIds,
  required Iterable<String> catalogEnabledIds,
}) {
  if (enabledSources.isNotEmpty) return {...enabledSources};
  if (seenSourceIds.isNotEmpty) return {};
  return {...catalogEnabledIds};
}

class AdoptedSources {
  const AdoptedSources({required this.enabled, required this.seen});

  final List<String> enabled;
  final List<String> seen;
}

/// Adds catalog sources the user has never seen. Sources they already saw stay as they left them.
AdoptedSources adoptUnseenSources({
  required List<String> enabledSources,
  required List<String> seenSourceIds,
  required Iterable<SourceDef> sources,
}) {
  final seen = [...seenSourceIds];
  final enabled = [...enabledSources];
  for (final source in sources) {
    if (seen.contains(source.id)) continue;
    seen.add(source.id);
    if (source.enabled && !source.board && !enabled.contains(source.id)) {
      enabled.add(source.id);
    }
  }
  return AdoptedSources(enabled: enabled, seen: seen);
}

class SourceCheckPlan {
  const SourceCheckPlan({required this.deactivate, required this.outage, this.unchecked = 0});

  final List<String> deactivate;
  final bool outage;
  final int unchecked;
}

class SourceCheckOutcome {
  const SourceCheckOutcome({
    required this.checked,
    required this.deactivated,
    required this.outage,
    this.busy = false,
    this.failed = false,
    this.unchecked = 0,
  });

  final int checked;
  final int deactivated;
  final bool outage;
  final bool busy;
  final bool failed;
  final int unchecked;
}

class DisabledSources {
  const DisabledSources({required this.enabled, required this.seen});

  final List<String> enabled;
  final List<String> seen;
}

/// Error probes turn off. An empty feed is still alive. If every decisive
/// probe errored, treat it as a network outage and turn nothing off.
/// [inconclusive] ids were not actually checked, so they stay as they are.
SourceCheckPlan planSourceCheck({
  required Set<String> enabled,
  required List<SourceFetchResult> results,
  Set<String> inconclusive = const {},
}) {
  final probed = [for (final result in results) if (enabled.contains(result.sourceId)) result];
  final unchecked = [
    for (final result in probed)
      if (inconclusive.contains(result.sourceId)) result.sourceId,
  ].length;
  final decisive = [for (final result in probed) if (!inconclusive.contains(result.sourceId)) result];
  if (decisive.isEmpty) return SourceCheckPlan(deactivate: const [], outage: false, unchecked: unchecked);
  final errors = [for (final result in decisive) if (result.status == 'error') result.sourceId];
  if (errors.length == decisive.length) {
    return const SourceCheckPlan(deactivate: [], outage: true);
  }
  return SourceCheckPlan(deactivate: errors, outage: false, unchecked: unchecked);
}

DisabledSources disableSourceIds({
  required List<String> enabledSources,
  required List<String> seenSourceIds,
  required Iterable<String> catalogEnabledIds,
  required Iterable<String> turnOff,
}) {
  final off = {...turnOff};
  var next = [...enabledSources];
  if (next.isEmpty && seenSourceIds.isEmpty) {
    next = [...catalogEnabledIds];
  }
  next = [for (final id in next) if (!off.contains(id)) id];
  final seen = [...seenSourceIds];
  for (final id in off) {
    if (!seen.contains(id)) seen.add(id);
  }
  return DisabledSources(enabled: next, seen: seen);
}

List<String> applySourceEnabled({
  required List<String> enabledSources,
  required List<String> seenSourceIds,
  required Iterable<String> catalogEnabledIds,
  required String id,
  required bool on,
}) {
  var next = [...enabledSources];
  if (next.isEmpty && seenSourceIds.isEmpty) {
    next = [...catalogEnabledIds];
  }
  if (on) {
    if (!next.contains(id)) next.add(id);
  } else {
    next.remove(id);
  }
  return next;
}
